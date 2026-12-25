-- TK ONE · สารบรรณ phase 2: หนังสือรับ / หนังสือส่ง (25 Dec 2026)
-- Owner's choices: หนังสือส่ง = own running number "ที่ <prefix>/<n>" (separate from memos) · หนังสือรับ = "เลขรับ <n>", new
-- series every พ.ศ. · teachers may ask for an outgoing letter, the clerk checks and numbers it · ปกติ / ลับ.
-- หนังสือรับ: ธุรการ ลงรับ (number at once) → ผอ. สั่งการ + มอบหมาย + ลงนาม → ผู้รับมอบ รับทราบ / ดำเนินการแล้ว → done.
-- หนังสือส่ง: ครู/ธุรการ ขอ → ธุรการ ออกเลข → ผอ. ลงนาม (หรือไม่อนุมัติ) → ธุรการ แนบฉบับลงนาม + วิธีส่ง → done.
-- ลับ: clerk / director roles + people on the letter only (TK admin does not read it); ปกติ: also TK admin, and the deputy of
-- an assigned group gets a copy line (cc).

-- ---------- columns ----------
alter table public.sb_docs add column if not exists secret boolean not null default false;
alter table public.sb_docs add column if not exists from_org text check (from_org is null or char_length(from_org) <= 300);
alter table public.sb_docs add column if not exists ext_no text check (ext_no is null or char_length(ext_no) <= 100);
alter table public.sb_docs add column if not exists ext_date date;
alter table public.sb_docs add column if not exists recv_at timestamptz;
alter table public.sb_docs add column if not exists send_method text check (send_method is null or send_method in ('post', 'email', 'hand', 'eoffice', 'other'));
alter table public.sb_docs add column if not exists sent_on date;
alter table public.sb_docs add column if not exists send_note text check (send_note is null or char_length(send_note) <= 500);
alter table public.sb_docs add column if not exists done_at timestamptz;
alter table public.sb_docs drop constraint if exists sb_docs_status_check;
alter table public.sb_docs add constraint sb_docs_status_check
  check (status in ('draft', 'head', 'deputy', 'clerk', 'director', 'assign', 'send', 'done', 'cancelled'));
create index if not exists sb_docs_kind_year on public.sb_docs (kind, doc_year);

-- ---------- people on a letter (assigned by ผอ., or a copy for the group's deputy) ----------
create table if not exists public.sb_doc_people (
  id uuid primary key default gen_random_uuid(),
  doc_id uuid not null references public.sb_docs (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  unit_id uuid references public.sb_units (id) on delete set null,
  role text not null default 'assign' check (role in ('assign', 'cc')),
  status text not null default 'new' check (status in ('new', 'ack', 'done')),
  result text check (result is null or char_length(result) <= 2000),
  at timestamptz,
  created_at timestamptz not null default now(),
  unique (doc_id, user_id)
);
create index if not exists sb_doc_people_user on public.sb_doc_people (user_id);
create index if not exists sb_doc_people_unit on public.sb_doc_people (unit_id);
alter table public.sb_doc_people enable row level security;
revoke all on public.sb_doc_people from public, anon, authenticated;
grant select on public.sb_doc_people to authenticated;
drop trigger if exists zz_readonly_guard on public.sb_doc_people;
create trigger zz_readonly_guard before insert or update or delete on public.sb_doc_people for each statement execute function private.readonly_guard();

-- clerk / director role holder (exact roles, NOT a TK admin) — callable by the read policies
create or replace function private.sb_desk() returns boolean language sql stable security definer set search_path = '' as $f$
  select coalesce(private.is_staff(), false)
     and exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role in ('clerk', 'director')) $f$;
revoke all on function private.sb_desk() from public, anon;
grant execute on function private.sb_desk() to authenticated;
-- the letters I am named on (set-based helper for the policy)
create or replace function private.sb_my_docs() returns setof uuid language sql stable security definer set search_path = '' as $f$
  select p.doc_id from public.sb_doc_people p where p.user_id = auth.uid() $f$;
revoke all on function private.sb_my_docs() from public, anon;
grant execute on function private.sb_my_docs() to authenticated;

drop policy if exists "sb docs read" on public.sb_docs;
create policy "sb docs read" on public.sb_docs for select to authenticated using (
  (select private.is_staff()) and (
    owner_id = (select auth.uid()) or head_id = (select auth.uid()) or deputy_id = (select auth.uid())
    or (select private.sb_desk())
    or (not secret and (select private.sb_office()))
    or id in (select private.sb_my_docs())));
drop policy if exists "sb people read" on public.sb_doc_people;
create policy "sb people read" on public.sb_doc_people for select to authenticated using (
  (select private.is_staff()) and doc_id in (select d.id from public.sb_docs d));   -- = may read the letter (sb_docs RLS)

-- ---------- memo RPCs stay memo-only ----------
do $do$
declare d text; a text; b text;
begin
  d := pg_get_functiondef('public.sb_memo_action(uuid,text,jsonb)'::regprocedure);
  a := $x$if not found then raise exception 'ไม่พบบันทึก'; end if;$x$;
  b := $x$if not found or v_d.kind <> 'memo' then raise exception 'ไม่พบบันทึก'; end if;$x$;
  if strpos(d, b) = 0 then
    if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'sb_memo_action anchor'; end if;
    execute replace(d, a, b);
  end if;
  d := pg_get_functiondef('public.sb_memo_save(jsonb)'::regprocedure);
  a := $x$if found and (v_old.owner_id <> v_uid or v_old.status <> 'draft') then$x$;
  b := $x$if found and (v_old.kind <> 'memo' or v_old.owner_id <> v_uid or v_old.status <> 'draft') then$x$;
  if strpos(d, b) = 0 then
    if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'sb_memo_save anchor'; end if;
    execute replace(d, a, b);
  end if;
end $do$;

-- ---------- uploads: + signed-* (clerk, letter waiting to be sent); memo.pdf only for memos ----------
create or replace function private.sb_upload_ok(p_name text) returns boolean language plpgsql stable security definer set search_path = '' as $f$
declare v_id uuid := private.as_uuid(split_part(p_name, '/', 1)); v_f text := split_part(p_name, '/', 2); v_d public.sb_docs; v_uid uuid := auth.uid();
begin
  if v_id is null or split_part(p_name, '/', 3) <> '' then return false; end if;
  if v_f <> 'memo.pdf' and v_f !~ '^(att|signed|sign-own|sign-head|sign-dep|sign-dir)-[A-Za-z0-9._-]{1,100}$' then return false; end if;
  if not coalesce(private.is_staff(), false) then return false; end if;
  if (select count(*) from storage.objects o where o.bucket_id = 'sb-files' and o.owner_id = v_uid::text and o.created_at > now() - interval '1 day') >= 60 then return false; end if;
  select * into v_d from public.sb_docs d where d.id = v_id;
  if not found then return false; end if;   -- the draft is saved first
  if v_f = 'memo.pdf' then
    return v_d.kind = 'memo' and v_d.status = 'done' and (v_d.owner_id = v_uid or coalesce(v_d.clerk_id = v_uid, false) or coalesce(v_d.director_id = v_uid, false)
      or private.sb_role('clerk') or private.sb_role('director') or private.sb_role('admin'));
  end if;
  if v_f ~ '^signed-' then return v_d.kind = 'out' and v_d.status = 'send' and private.sb_role('clerk'); end if;
  if v_f ~ '^(att|sign-own)-' then return v_d.owner_id = v_uid and v_d.status = 'draft'; end if;
  if v_f ~ '^sign-head-' then return v_d.status = 'head' and v_d.head_id = v_uid; end if;
  if v_f ~ '^sign-dep-' then return v_d.status = 'deputy' and v_d.deputy_id = v_uid; end if;
  return v_d.status = 'director' and private.sb_role('director');
end $f$;
revoke all on function private.sb_upload_ok(text) from public, anon;
grant execute on function private.sb_upload_ok(text) to authenticated;

-- ---------- what waits on me (memos + letters) ----------
create or replace function public.sb_me() returns jsonb language sql stable security definer set search_path = '' as $f$
  select case when not coalesce(private.is_staff(), false) then jsonb_build_object('waiting', 0) else jsonb_build_object(
    'waiting', (select count(*) from public.sb_docs d where (d.status = 'head' and d.head_id = auth.uid()) or (d.status = 'deputy' and d.deputy_id = auth.uid())
                  or (d.status in ('clerk', 'send') and private.sb_role('clerk')) or (d.status = 'director' and private.sb_role('director')))
             + (select count(*) from public.sb_doc_people p join public.sb_docs d on d.id = p.doc_id
                 where p.user_id = auth.uid() and p.role = 'assign' and p.status <> 'done' and d.status = 'assign'),
    'returned', (select count(*) from public.sb_docs d where d.owner_id = auth.uid() and d.status = 'draft' and d.return_at is not null),
    'clerk', exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'clerk'),
    'director', exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'director'),
    'admin', coalesce(private.repair_has('admin'), false),
    'prefix', (select s.prefix from private.sb_settings s where s.id = 1)) end $f$;

-- ---------- save a letter (in = clerk only; out = any staff) ----------
create or replace function public.sb_io_save(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $f$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_uid uuid := auth.uid(); v_old public.sb_docs; v_kind text := p ->> 'kind'; v_unit public.sb_units; v_dept public.sb_units;
  v_files jsonb := coalesce(p -> 'files', '[]'); v_submit boolean := coalesce((p ->> 'submit')::boolean, false); v_name text := private.sb_name(auth.uid());
  v_year int; v_seq int; v_status text; v_ext date;
begin
  perform private.sb_open();
  if v_id is null or v_kind not in ('in', 'out') then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  if v_kind = 'in' and not private.sb_role('clerk') then raise exception 'ลงรับหนังสือได้เฉพาะเจ้าหน้าที่ธุรการกลาง' using errcode = '42501'; end if;
  select * into v_old from public.sb_docs d where d.id = v_id for update;
  if found and (v_old.kind <> v_kind or v_old.owner_id <> v_uid or v_old.status <> 'draft') then
    raise exception 'แก้ไขได้เฉพาะเจ้าของเรื่อง ขณะยังเป็นร่างหรือถูกส่งกลับ' using errcode = '42501'; end if;
  if not found and (select count(*) from public.sb_docs d where d.owner_id = v_uid and d.created_at > now() - interval '1 day') >= 60 then
    raise exception 'สร้างหนังสือได้ไม่เกิน 60 เรื่องต่อวัน'; end if;
  if coalesce(p ->> 'urgency', 'normal') not in ('normal', 'urgent', 'most_urgent') then raise exception 'ความเร่งด่วนไม่ถูกต้อง'; end if;
  if char_length(btrim(coalesce(p ->> 'subject', ''))) not between 3 and 300 then raise exception 'ใส่เรื่อง 3–300 ตัวอักษร'; end if;
  if jsonb_typeof(v_files) is distinct from 'array' or jsonb_array_length(v_files) > 7
     or exists (select 1 from jsonb_array_elements(v_files) e where coalesce(e ->> 'path', '') not like v_id::text || '/att-%' or char_length(coalesce(e ->> 'name', '')) not between 1 and 200
                   or not exists (select 1 from storage.objects o where o.bucket_id = 'sb-files' and o.name = e ->> 'path')) then raise exception 'ไฟล์แนบไม่ถูกต้อง'; end if;
  if v_kind = 'out' and nullif(p ->> 'unit_id', '') is not null then
    select * into v_unit from public.sb_units u where u.id = private.as_uuid(p ->> 'unit_id') and u.kind = 'group' and u.active;
    if v_unit.id is null then raise exception 'กลุ่มงานไม่ถูกต้อง'; end if;
    select * into v_dept from public.sb_units u where u.id = v_unit.parent_id;
  end if;
  begin v_ext := nullif(p ->> 'ext_date', '')::date; exception when others then raise exception 'วันที่ของหนังสือไม่ถูกต้อง'; end;
  if v_ext is not null and (v_ext > current_date + 1 or v_ext < current_date - 3650) then raise exception 'วันที่ของหนังสือไม่ถูกต้อง'; end if;
  if char_length(coalesce(p ->> 'from_org', '')) > 300 or char_length(coalesce(p ->> 'ext_no', '')) > 100 or char_length(coalesce(p ->> 'to_whom', '')) > 200 then
    raise exception 'ข้อความยาวเกินกำหนด'; end if;

  if v_old.id is null then
    insert into public.sb_docs (id, kind, subject, to_whom, body, urgency, secret, unit_id, dept_id, files, owner_id, owner_name, from_org, ext_no, ext_date, log)
      values (v_id, v_kind, btrim(p ->> 'subject'), coalesce(nullif(btrim(p ->> 'to_whom'), ''), case v_kind when 'in' then 'ผู้อำนวยการโรงเรียน' else '-' end),
              coalesce(p ->> 'body', ''), coalesce(p ->> 'urgency', 'normal'), coalesce((p ->> 'secret')::boolean, false), v_unit.id, v_dept.id, v_files,
              v_uid, v_name, nullif(btrim(p ->> 'from_org'), ''), nullif(btrim(p ->> 'ext_no'), ''), v_ext, private.sb_log('[]', 'สร้างร่าง', null));
  else
    update public.sb_docs d set subject = btrim(p ->> 'subject'), to_whom = coalesce(nullif(btrim(p ->> 'to_whom'), ''), d.to_whom), body = coalesce(p ->> 'body', ''),
      urgency = coalesce(p ->> 'urgency', 'normal'), secret = coalesce((p ->> 'secret')::boolean, false), unit_id = v_unit.id, dept_id = v_dept.id, files = v_files,
      owner_name = v_name, from_org = nullif(btrim(p ->> 'from_org'), ''), ext_no = nullif(btrim(p ->> 'ext_no'), ''), ext_date = v_ext, updated_at = now()
     where d.id = v_id;
  end if;
  if not v_submit then return jsonb_build_object('id', v_id, 'status', 'draft'); end if;

  if v_kind = 'in' then
    if nullif(btrim(p ->> 'from_org'), '') is null then raise exception 'ใส่หน่วยงานที่ส่งหนังสือมา'; end if;
    if jsonb_array_length(v_files) = 0 then raise exception 'แนบไฟล์สแกนหนังสือก่อนลงรับ'; end if;
    select d.doc_seq into v_seq from public.sb_docs d where d.id = v_id;
    if v_seq is null then   -- number once; a letter sent back keeps its number
      v_year := extract(year from (now() at time zone 'Asia/Bangkok'))::int + 543;
      insert into private.sb_counters as c (kind, year, n) values ('in', v_year, 1) on conflict (kind, year) do update set n = c.n + 1 returning c.n into v_seq;
      update public.sb_docs d set doc_year = v_year, doc_seq = v_seq, doc_no = 'เลขรับ ' || v_seq, recv_at = now(), clerk_id = v_uid, clerk_name = v_name, clerk_at = now()
       where d.id = v_id;
    end if;
    v_status := 'director';
    update public.sb_docs d set status = 'director', submitted_at = coalesce(d.submitted_at, now()), return_note = null, return_by = null, return_at = null,
      log = private.sb_log(d.log, 'ลงรับ เลขรับ ' || v_seq, null), updated_at = now() where d.id = v_id;
    perform private.push_notify(private.sb_people('director'), 'สารบรรณ: หนังสือรับรอสั่งการ', 'มีหนังสือรับรอผู้อำนวยการสั่งการ', '#/repair/sb?id=' || v_id, 'saraban');
  else
    if char_length(btrim(coalesce(p ->> 'to_whom', ''))) < 2 then raise exception 'ใส่ผู้รับหนังสือ (เรียน / ถึง)'; end if;
    if char_length(btrim(coalesce(p ->> 'body', ''))) < 3 and jsonb_array_length(v_files) = 0 then raise exception 'ใส่สาระสำคัญหรือแนบร่างหนังสือ'; end if;
    v_status := 'clerk';
    update public.sb_docs d set status = 'clerk', submitted_at = coalesce(d.submitted_at, now()), log = private.sb_log(d.log, 'ขอเลขหนังสือส่ง', null), updated_at = now()
     where d.id = v_id;
    perform private.push_notify(private.sb_people('clerk'), 'สารบรรณ: ขอเลขหนังสือส่ง', 'มีคำขอเลขหนังสือส่งรอธุรการ', '#/repair/sb?id=' || v_id, 'saraban');
  end if;
  return jsonb_build_object('id', v_id, 'status', v_status);
end $f$;

-- ---------- every step of a letter ----------
create or replace function public.sb_io_action(p_id uuid, p_action text, p jsonb default '{}') returns jsonb language plpgsql security definer set search_path = '' as $f$
declare v_d public.sb_docs; v_uid uuid := auth.uid(); v_note text := nullif(btrim(coalesce(p ->> 'note', '')), ''); v_who text := private.sb_name(auth.uid());
  v_year int; v_seq int; v_prefix text; v_e jsonb; v_user uuid; v_unit public.sb_units; v_dep uuid; v_people uuid[] := '{}'; v_sent date; v_left int;
begin
  perform private.sb_open();
  select * into v_d from public.sb_docs d where d.id = p_id for update;
  if not found or v_d.kind not in ('in', 'out') then raise exception 'ไม่พบหนังสือ'; end if;
  if v_note is not null and char_length(v_note) > 2000 then raise exception 'ความเห็นยาวเกิน 2000 ตัวอักษร'; end if;

  if p_action = 'cancel' then
    if not ((v_d.owner_id = v_uid and v_d.status in ('draft', 'clerk')) or (v_d.status in ('draft', 'clerk', 'director') and private.sb_role('clerk'))) then
      raise exception 'ยกเลิกได้เฉพาะเจ้าของเรื่องหรือธุรการ ก่อนผู้อำนวยการลงนาม' using errcode = '42501'; end if;
    update public.sb_docs d set status = 'cancelled', log = private.sb_log(d.log, 'ยกเลิก', v_note), updated_at = now() where d.id = p_id;
    return jsonb_build_object('status', 'cancelled');
  end if;

  -- assignee: รับทราบ / ดำเนินการแล้ว
  if p_action in ('ack', 'done') then
    if v_d.status <> 'assign' or not exists (select 1 from public.sb_doc_people x where x.doc_id = p_id and x.user_id = v_uid and x.role = 'assign' and x.status <> 'done') then
      raise exception 'ไม่ใช่หนังสือที่มอบหมายให้คุณ' using errcode = '42501'; end if;
    if p_action = 'done' and char_length(coalesce(v_note, '')) < 3 then raise exception 'ใส่ผลการดำเนินการ'; end if;
    update public.sb_doc_people x set status = p_action, result = coalesce(v_note, x.result), at = now() where x.doc_id = p_id and x.user_id = v_uid;
    update public.sb_docs d set log = private.sb_log(d.log, case p_action when 'ack' then 'รับทราบ' else 'ดำเนินการแล้ว' end, v_note), updated_at = now() where d.id = p_id;
    select count(*) into v_left from public.sb_doc_people x where x.doc_id = p_id and x.role = 'assign' and x.status <> 'done';
    if v_left = 0 then
      update public.sb_docs d set status = 'done', done_at = now(), log = private.sb_log(d.log, 'ดำเนินการครบทุกคน', null), updated_at = now() where d.id = p_id;
      perform private.push_notify(array(select distinct x from unnest(private.sb_people('clerk') || array[v_d.director_id]) x where x is not null),
        'สารบรรณ: หนังสือรับดำเนินการครบแล้ว', 'หนังสือรับที่มอบหมายดำเนินการครบแล้ว', '#/repair/sb?id=' || p_id, 'saraban');
      return jsonb_build_object('status', 'done');
    end if;
    return jsonb_build_object('status', 'assign');
  end if;

  -- the desk of the current step
  if not ((v_d.status = 'clerk' and v_d.kind = 'out' and private.sb_role('clerk')) or (v_d.status = 'director' and private.sb_role('director'))
          or (v_d.status = 'send' and private.sb_role('clerk'))) then
    raise exception 'ไม่ใช่ขั้นของคุณ' using errcode = '42501'; end if;

  if p_action = 'return' and v_d.status in ('clerk', 'director') then
    if char_length(coalesce(v_note, '')) < 3 then raise exception 'ใส่เหตุผลที่ส่งกลับแก้ไข'; end if;
    update public.sb_docs d set status = 'draft', return_note = v_note, return_by = v_who, return_at = now(),
      log = private.sb_log(d.log, 'ส่งกลับแก้ไข', v_note), updated_at = now() where d.id = p_id;
    perform private.push_notify(array[v_d.owner_id], 'สารบรรณ: หนังสือถูกส่งกลับแก้ไข', 'หนังสือของคุณถูกส่งกลับให้แก้ไข', '#/repair/sb?id=' || p_id, 'saraban');
    return jsonb_build_object('status', 'draft');
  end if;

  if p_action = 'register' and v_d.status = 'clerk' then          -- out: number (once) and send to ผอ.
    v_seq := v_d.doc_seq;
    if v_seq is null then
      v_year := extract(year from (now() at time zone 'Asia/Bangkok'))::int + 543;
      insert into private.sb_counters as c (kind, year, n) values ('out', v_year, 1) on conflict (kind, year) do update set n = c.n + 1 returning c.n into v_seq;
      select s.prefix into v_prefix from private.sb_settings s where s.id = 1;
      update public.sb_docs d set doc_year = v_year, doc_seq = v_seq, doc_no = 'ที่ ' || v_prefix || '/' || v_seq where d.id = p_id;
    end if;
    update public.sb_docs d set clerk_id = v_uid, clerk_name = v_who, clerk_note = v_note, clerk_at = now(), status = 'director',
      log = private.sb_log(d.log, 'ธุรการออกเลข ' || d.doc_no, v_note), updated_at = now() where d.id = p_id;
    perform private.push_notify(private.sb_people('director'), 'สารบรรณ: หนังสือส่งรอลงนาม', 'มีหนังสือส่งรอผู้อำนวยการลงนาม', '#/repair/sb?id=' || p_id, 'saraban');
    return jsonb_build_object('status', 'director');
  end if;

  if p_action = 'decide' and v_d.status = 'director' then
    if not private.sb_sign_ok(p_id, 'dir', p ->> 'sign') then raise exception 'ลงลายมือชื่อก่อน'; end if;
    if v_d.kind = 'out' then
      if coalesce(p ->> 'decision', '') not in ('approve', 'reject') then raise exception 'เลือก ลงนาม หรือ ไม่อนุมัติ'; end if;
      update public.sb_docs d set director_id = v_uid, director_name = v_who, director_sign = p ->> 'sign', director_note = v_note, director_decision = p ->> 'decision',
        director_at = now(), status = case when p ->> 'decision' = 'approve' then 'send' else 'done' end,
        done_at = case when p ->> 'decision' = 'reject' then now() end,
        log = private.sb_log(d.log, case when p ->> 'decision' = 'approve' then 'ผู้อำนวยการลงนาม' else 'ผู้อำนวยการไม่อนุมัติ' end, v_note), updated_at = now() where d.id = p_id;
      perform private.push_notify(case when p ->> 'decision' = 'approve' then array(select distinct x from unnest(private.sb_people('clerk') || array[v_d.owner_id]) x) else array[v_d.owner_id] end,
        'สารบรรณ: ผู้อำนวยการพิจารณาหนังสือส่งแล้ว', 'หนังสือส่งผ่านการพิจารณาของผู้อำนวยการแล้ว', '#/repair/sb?id=' || p_id, 'saraban');
      return jsonb_build_object('status', case when p ->> 'decision' = 'approve' then 'send' else 'done' end);
    end if;
    -- in: สั่งการ + มอบหมาย (empty list = ทราบ / เก็บเข้าแฟ้ม)
    if jsonb_typeof(coalesce(p -> 'assign', '[]')) <> 'array' or jsonb_array_length(coalesce(p -> 'assign', '[]')) > 30 then raise exception 'ผู้รับมอบไม่ถูกต้อง'; end if;
    for v_e in select * from jsonb_array_elements(coalesce(p -> 'assign', '[]')) loop
      v_user := private.as_uuid(v_e ->> 'user'); v_unit := null;
      if v_user is null or not exists (select 1 from public.profiles pr where pr.id = v_user and pr.role not in ('pending', 'parent', 'security', 'none')) then
        raise exception 'ไม่พบบัญชีผู้รับมอบ'; end if;
      if nullif(v_e ->> 'unit', '') is not null then
        select * into v_unit from public.sb_units u where u.id = private.as_uuid(v_e ->> 'unit');
        if v_unit.id is null then raise exception 'หน่วยงานไม่ถูกต้อง'; end if;
      end if;
      insert into public.sb_doc_people (doc_id, user_id, unit_id, role) values (p_id, v_user, v_unit.id, 'assign')
        on conflict (doc_id, user_id) do update set role = 'assign', unit_id = coalesce(excluded.unit_id, public.sb_doc_people.unit_id), status = 'new', result = null, at = null;
      v_people := v_people || v_user;
      -- a copy for the deputy of an assigned group (normal letters only)
      if not v_d.secret and v_unit.kind = 'group' then
        select u.head_id into v_dep from public.sb_units u where u.id = v_unit.parent_id;
        if v_dep is not null and v_dep <> all (v_people) then
          insert into public.sb_doc_people (doc_id, user_id, unit_id, role, status) values (p_id, v_dep, v_unit.parent_id, 'cc', 'ack') on conflict (doc_id, user_id) do nothing;
        end if;
      end if;
    end loop;
    update public.sb_docs d set director_id = v_uid, director_name = v_who, director_sign = p ->> 'sign', director_note = v_note, director_decision = 'ack',
      director_at = now(), status = case when cardinality(v_people) > 0 then 'assign' else 'done' end, done_at = case when cardinality(v_people) = 0 then now() end,
      log = private.sb_log(d.log, case when cardinality(v_people) > 0 then 'ผู้อำนวยการสั่งการ มอบหมาย ' || cardinality(v_people) || ' คน' else 'ผู้อำนวยการทราบ' end, v_note), updated_at = now()
     where d.id = p_id;
    if cardinality(v_people) > 0 then
      perform private.push_notify(array(select distinct x.user_id from public.sb_doc_people x where x.doc_id = p_id),
        'สารบรรณ: หนังสือรับมอบหมายถึงคุณ', 'ผู้อำนวยการมอบหมายหนังสือรับให้คุณ', '#/repair/sb?id=' || p_id, 'saraban');
    end if;
    return jsonb_build_object('status', case when cardinality(v_people) > 0 then 'assign' else 'done' end);
  end if;

  if p_action = 'dispatch' and v_d.status = 'send' then            -- out: signed copy + how it went
    if coalesce(p ->> 'signed', '') not like p_id::text || '/signed-%'
       or not exists (select 1 from storage.objects o where o.bucket_id = 'sb-files' and o.name = p ->> 'signed' and o.owner_id = v_uid::text) then
      raise exception 'แนบไฟล์หนังสือฉบับลงนามก่อน'; end if;
    if coalesce(p ->> 'method', '') not in ('post', 'email', 'hand', 'eoffice', 'other') then raise exception 'เลือกวิธีส่ง'; end if;
    begin v_sent := (p ->> 'sent_on')::date; exception when others then raise exception 'วันที่ส่งไม่ถูกต้อง'; end;
    if v_sent is null or v_sent > current_date + 1 or v_sent < current_date - 60 then raise exception 'วันที่ส่งไม่ถูกต้อง'; end if;
    if jsonb_array_length(v_d.files) >= 8 then raise exception 'ไฟล์แนบเต็ม 8 ไฟล์แล้ว'; end if;
    update public.sb_docs d set files = d.files || jsonb_build_array(jsonb_build_object('path', p ->> 'signed', 'name', 'ฉบับลงนาม ' || d.doc_no || '.pdf', 'type', 'application/pdf', 'signed', true)),
      send_method = p ->> 'method', sent_on = v_sent, send_note = left(v_note, 500), status = 'done', done_at = now(),
      log = private.sb_log(d.log, 'ส่งหนังสือแล้ว', v_note), updated_at = now() where d.id = p_id;
    perform private.push_notify(array[v_d.owner_id], 'สารบรรณ: ส่งหนังสือแล้ว', 'หนังสือส่งของคุณถูกส่งออกแล้ว', '#/repair/sb?id=' || p_id, 'saraban');
    return jsonb_build_object('status', 'done');
  end if;
  raise exception 'การกระทำไม่ถูกต้อง';
end $f$;

revoke all on function public.sb_io_save(jsonb), public.sb_io_action(uuid, text, jsonb) from public, anon;
grant execute on function public.sb_io_save(jsonb), public.sb_io_action(uuid, text, jsonb) to authenticated;

-- ---------- Drive: memo PDF (as before) + the scan of a numbered หนังสือรับ + the signed copy of a หนังสือส่ง ----------
do $do$
declare d text; i int; j int; v_new text;
begin
  d := pg_get_functiondef('public.drive_sync_target(text,text)'::regprocedure);
  i := strpos(d, E'  elsif p_bucket = ''sb-files'' then');
  if i = 0 then raise exception 'sb-files branch missing (run sb_drive_copy first)'; end if;
  j := strpos(substr(d, i), E'  end if;\nend $function$');
  if j = 0 then raise exception 'end anchor'; end if;
  v_new := $b$  elsif p_bucket = 'sb-files' then
    select x.kind, x.doc_year, x.doc_seq, x.subject, x.status into c from public.sb_docs x where x.id::text = split_part(p_path, '/', 1);
    if not found or c.doc_seq is null then return; end if;
    if c.kind = 'memo' and split_part(p_path, '/', 2) = 'memo.pdf' and c.status = 'done' then
      return query select 'งานสารบรรณ', c.doc_year::text, 'บันทึกข้อความ',
        lpad(c.doc_seq::text, 4, '0') || '_' || left(btrim(regexp_replace(c.subject, '[\\/:*?"<>|\r\n]+', ' ', 'g')), 80) || '.pdf', false;
    elsif (c.kind = 'in' and split_part(p_path, '/', 2) like 'att-%') or (c.kind = 'out' and split_part(p_path, '/', 2) like 'signed-%') then
      return query select 'งานสารบรรณ', c.doc_year::text, case c.kind when 'in' then 'หนังสือรับ' else 'หนังสือส่ง' end,
        lpad(c.doc_seq::text, 4, '0') || '_' || left(btrim(regexp_replace(c.subject, '[\\/:*?"<>|\r\n]+', ' ', 'g')), 60) || '_' || split_part(p_path, '/', 2), false;
    end if;
$b$;
  execute substr(d, 1, i - 1) || v_new || substr(d, i + j - 1);
end $do$;
