-- TK ONE งานสารบรรณ phase 1 (owner, 25 Dec 2026: "ใช่ 0123 เริ่มทำงานสารบรรณได้เลย"): units + บันทึกข้อความภายใน.
-- Flow (owner): ครู → หัวหน้ากลุ่มงาน → รองผู้อำนวยการฝ่าย → ธุรการกลาง (ออกเลข "ที่ ธค. 0123/<ลำดับ>") → ผู้อำนวยการ → กลับไปที่ฝ่าย.
-- Design docs/specs/2026-12-25-tk-saraban-design.md. Number prefix in private.sb_settings (admin edits); the number restarts every พ.ศ. year (1 ม.ค.).
-- Who: clerk / director = repair_roles 'clerk' / 'director'; group head / deputy = sb_units.head_id (admin sets, no names in code).
-- Switch: private.tk_switch.saraban (off = only TK admins may write).

-- ---------- units (ฝ่าย = dept, กลุ่มงาน = group under a dept) ----------
create table if not exists public.sb_units (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('dept', 'group')),
  parent_id uuid references public.sb_units (id) on delete restrict,
  name text not null check (char_length(btrim(name)) between 2 and 200),
  head_id uuid references public.profiles (id) on delete set null,
  sort int not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now(),
  constraint sb_units_tree check ((kind = 'dept' and parent_id is null) or (kind = 'group' and parent_id is not null))
);
create index if not exists sb_units_parent on public.sb_units (parent_id);
create index if not exists sb_units_head on public.sb_units (head_id);
alter table public.sb_units enable row level security;
revoke all on public.sb_units from public, anon, authenticated;
grant select on public.sb_units to authenticated;
drop policy if exists "staff read sb units" on public.sb_units;
create policy "staff read sb units" on public.sb_units for select to authenticated using ((select private.is_staff()));
drop trigger if exists zz_readonly_guard on public.sb_units;
create trigger zz_readonly_guard before insert or update or delete on public.sb_units for each statement execute function private.readonly_guard();

-- ---------- settings + counters (private) ----------
create table if not exists private.sb_settings (
  id int primary key check (id = 1),
  prefix text not null default 'ธค. 0123' check (char_length(btrim(prefix)) between 1 and 40),
  updated_at timestamptz not null default now()
);
insert into private.sb_settings (id) values (1) on conflict (id) do nothing;
alter table private.sb_settings enable row level security;
revoke all on private.sb_settings from public, anon, authenticated;
create table if not exists private.sb_counters (kind text not null, year int not null, n int not null default 0, primary key (kind, year));
alter table private.sb_counters enable row level security;
revoke all on private.sb_counters from public, anon, authenticated;

-- ---------- documents (phase 1: kind memo; in / out / order / announce come later) ----------
create table if not exists public.sb_docs (
  id uuid primary key,
  kind text not null default 'memo' check (kind in ('memo', 'in', 'out', 'order', 'announce')),
  doc_no text, doc_year int, doc_seq int,
  subject text not null check (char_length(btrim(subject)) between 3 and 300),
  to_whom text not null default 'ผู้อำนวยการโรงเรียน' check (char_length(btrim(to_whom)) between 1 and 200),
  body text not null default '' check (char_length(body) <= 20000),
  urgency text not null default 'normal' check (urgency in ('normal', 'urgent', 'most_urgent')),
  unit_id uuid references public.sb_units (id) on delete restrict,
  dept_id uuid references public.sb_units (id) on delete restrict,
  files jsonb not null default '[]' check (jsonb_typeof(files) = 'array' and jsonb_array_length(files) <= 8),
  owner_id uuid not null references public.profiles (id) on delete restrict,
  owner_name text, owner_title text check (owner_title is null or char_length(owner_title) <= 200),
  owner_sign text,
  status text not null default 'draft' check (status in ('draft', 'head', 'deputy', 'clerk', 'director', 'done', 'cancelled')),
  head_id uuid, head_name text, head_sign text, head_note text check (head_note is null or char_length(head_note) <= 2000), head_at timestamptz,
  deputy_id uuid, deputy_name text, deputy_sign text, deputy_note text check (deputy_note is null or char_length(deputy_note) <= 2000), deputy_at timestamptz,
  clerk_id uuid, clerk_name text, clerk_note text check (clerk_note is null or char_length(clerk_note) <= 2000), clerk_at timestamptz,
  director_id uuid, director_name text, director_sign text, director_note text check (director_note is null or char_length(director_note) <= 2000),
  director_decision text check (director_decision is null or director_decision in ('approve', 'reject', 'ack')), director_at timestamptz,
  return_note text, return_by text, return_at timestamptz,
  log jsonb not null default '[]',
  submitted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists sb_docs_no on public.sb_docs (kind, doc_year, doc_seq) where doc_seq is not null;
create index if not exists sb_docs_owner on public.sb_docs (owner_id);
create index if not exists sb_docs_head on public.sb_docs (head_id);
create index if not exists sb_docs_deputy on public.sb_docs (deputy_id);
create index if not exists sb_docs_unit on public.sb_docs (unit_id);
create index if not exists sb_docs_dept on public.sb_docs (dept_id);
create index if not exists sb_docs_status on public.sb_docs (status);
alter table public.sb_docs enable row level security;
revoke all on public.sb_docs from public, anon, authenticated;
grant select on public.sb_docs to authenticated;

-- the office (clerk, director, TK admin) reads every memo; others: own, or named head / deputy
create or replace function private.sb_office() returns boolean language sql stable security definer set search_path = '' as $f$
  select coalesce(private.is_staff(), false)
     and exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role in ('clerk', 'director', 'admin')) $f$;
revoke all on function private.sb_office() from public, anon;
grant execute on function private.sb_office() to authenticated;
drop policy if exists "sb docs read" on public.sb_docs;
create policy "sb docs read" on public.sb_docs for select to authenticated using (
  (select private.is_staff()) and (
    owner_id = (select auth.uid()) or head_id = (select auth.uid()) or deputy_id = (select auth.uid()) or (select private.sb_office())));
drop trigger if exists zz_readonly_guard on public.sb_docs;
create trigger zz_readonly_guard before insert or update or delete on public.sb_docs for each statement execute function private.readonly_guard();

-- ---------- helpers ----------
-- exact office role (clerk / director): a TK admin does NOT act as ธุรการ or ผอ. (reads only)
create or replace function private.sb_role(p_role text) returns boolean language sql stable security definer set search_path = '' as $f$
  select coalesce(private.is_staff(), false) and exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = p_role) $f$;
revoke all on function private.sb_role(text) from public, anon, authenticated;

create or replace function private.sb_open() returns void language plpgsql stable security definer set search_path = '' as $f$
declare v_on boolean; v_maint boolean;
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครู / บุคลากร' using errcode = '42501'; end if;
  if private.repair_has('admin') then return; end if;
  select s.saraban, s.maintenance into v_on, v_maint from private.tk_switch s where s.id = 1;
  if not coalesce(v_on, false) then raise exception 'งานสารบรรณปิดให้บริการชั่วคราว' using errcode = 'P0001'; end if;
  if coalesce(v_maint, false) then raise exception 'ระบบปิดปรับปรุงชั่วคราว' using errcode = 'P0001'; end if;
end $f$;
revoke all on function private.sb_open() from public, anon, authenticated;

create or replace function private.sb_name(p_user uuid) returns text language sql stable security definer set search_path = '' as $f$
  select coalesce(nullif(p.name, ''), p.email) from public.profiles p where p.id = p_user $f$;
revoke all on function private.sb_name(uuid) from public, anon, authenticated;

-- a signature file of this memo, uploaded by the caller: <id>/sign-<step>-*.jpg
create or replace function private.sb_sign_ok(p_id uuid, p_step text, p_path text) returns boolean language sql stable security definer set search_path = '' as $f$
  select coalesce(p_path, '') like p_id::text || '/sign-' || p_step || '-%'
     and exists (select 1 from storage.objects o where o.bucket_id = 'sb-files' and o.name = p_path and o.owner_id = auth.uid()::text) $f$;
revoke all on function private.sb_sign_ok(uuid, text, text) from public, anon, authenticated;

create or replace function private.sb_log(p_log jsonb, p_action text, p_note text) returns jsonb language sql stable security definer set search_path = '' as $f$
  select coalesce(p_log, '[]') || jsonb_build_array(jsonb_build_object('at', now(), 'by', private.sb_name(auth.uid()), 'action', p_action, 'note', nullif(btrim(coalesce(p_note, '')), ''))) $f$;
revoke all on function private.sb_log(jsonb, text, text) from public, anon, authenticated;

create or replace function private.sb_people(p_role text) returns uuid[] language sql stable security definer set search_path = '' as $f$
  select coalesce(array_agg(distinct r.user_id), '{}') from public.repair_roles r join public.profiles p on p.id = r.user_id
   where r.role = p_role and p.role not in ('pending', 'parent', 'security', 'none') $f$;
revoke all on function private.sb_people(text) from public, anon, authenticated;

-- ---------- storage: bucket sb-files (attachments + signatures) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('sb-files', 'sb-files', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf',
  'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do nothing;

-- upload: attachments / own signature = owner while draft; step signatures = the person of the current step
create or replace function private.sb_upload_ok(p_name text) returns boolean language plpgsql stable security definer set search_path = '' as $f$
declare v_id uuid := private.as_uuid(split_part(p_name, '/', 1)); v_f text := split_part(p_name, '/', 2); v_d public.sb_docs; v_uid uuid := auth.uid();
begin
  if v_id is null or v_f !~ '^(att|sign-own|sign-head|sign-dep|sign-dir)-[A-Za-z0-9._-]{1,100}$' or split_part(p_name, '/', 3) <> '' then return false; end if;
  if not coalesce(private.is_staff(), false) then return false; end if;
  if (select count(*) from storage.objects o where o.bucket_id = 'sb-files' and o.owner_id = v_uid::text and o.created_at > now() - interval '1 day') >= 60 then return false; end if;
  select * into v_d from public.sb_docs d where d.id = v_id;
  if not found then return false; end if;   -- the draft is saved first
  if v_f ~ '^(att|sign-own)-' then return v_d.owner_id = v_uid and v_d.status = 'draft'; end if;
  if v_f ~ '^sign-head-' then return v_d.status = 'head' and v_d.head_id = v_uid; end if;
  if v_f ~ '^sign-dep-' then return v_d.status = 'deputy' and v_d.deputy_id = v_uid; end if;
  return v_d.status = 'director' and private.sb_role('director');
end $f$;
revoke all on function private.sb_upload_ok(text) from public, anon;
grant execute on function private.sb_upload_ok(text) to authenticated;
drop policy if exists "sb files read" on storage.objects;
create policy "sb files read" on storage.objects for select to authenticated using (
  bucket_id = 'sb-files' and exists (select 1 from public.sb_docs d where d.id = private.as_uuid(split_part(name, '/', 1))));
drop policy if exists "sb files upload" on storage.objects;
create policy "sb files upload" on storage.objects for insert to authenticated with check (bucket_id = 'sb-files' and private.sb_upload_ok(name));
drop policy if exists "sb files delete" on storage.objects;
create policy "sb files delete" on storage.objects for delete to authenticated using (bucket_id = 'sb-files' and owner_id = (select auth.uid())::text);

-- ---------- RPCs ----------
-- one call for the menu / bell: what waits on me + my office roles
create or replace function public.sb_me() returns jsonb language sql stable security definer set search_path = '' as $f$
  select case when not coalesce(private.is_staff(), false) then jsonb_build_object('waiting', 0) else jsonb_build_object(
    'waiting', (select count(*) from public.sb_docs d where (d.status = 'head' and d.head_id = auth.uid()) or (d.status = 'deputy' and d.deputy_id = auth.uid())
                  or (d.status = 'clerk' and private.sb_role('clerk')) or (d.status = 'director' and private.sb_role('director'))),
    'returned', (select count(*) from public.sb_docs d where d.owner_id = auth.uid() and d.status = 'draft' and d.return_at is not null),
    'clerk', exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'clerk'),
    'director', exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'director'),
    'admin', coalesce(private.repair_has('admin'), false),
    'prefix', (select s.prefix from private.sb_settings s where s.id = 1)) end $f$;

-- admin: units
create or replace function public.sb_unit_save(p jsonb) returns uuid language plpgsql security definer set search_path = '' as $f$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_kind text := p ->> 'kind'; v_parent uuid := private.as_uuid(p ->> 'parent_id'); v_head uuid := private.as_uuid(p ->> 'head_id');
begin
  if not coalesce(private.repair_has('admin'), false) or not exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'admin') then
    raise exception 'เฉพาะผู้ดูแลระบบ TK ONE' using errcode = '42501'; end if;
  if v_kind not in ('dept', 'group') then raise exception 'ประเภทไม่ถูกต้อง'; end if;
  if v_kind = 'group' and not exists (select 1 from public.sb_units u where u.id = v_parent and u.kind = 'dept') then raise exception 'เลือกฝ่ายของกลุ่มงาน'; end if;
  if v_head is not null and not exists (select 1 from public.profiles pr where pr.id = v_head and pr.role not in ('pending', 'parent', 'security', 'none')) then raise exception 'ไม่พบบัญชีครู / บุคลากรนี้'; end if;
  if v_id is null then
    insert into public.sb_units (kind, parent_id, name, head_id, sort)
      values (v_kind, case when v_kind = 'group' then v_parent end, btrim(p ->> 'name'), v_head, coalesce((p ->> 'sort')::int, 0)) returning id into v_id;
  else
    update public.sb_units u set name = btrim(p ->> 'name'), head_id = v_head, sort = coalesce((p ->> 'sort')::int, u.sort),
      parent_id = case when u.kind = 'group' then v_parent else null end, active = coalesce((p ->> 'active')::boolean, u.active), updated_at = now()
     where u.id = v_id and u.kind = v_kind;
    if not found then raise exception 'ไม่พบหน่วยงาน'; end if;
  end if;
  insert into public.registry_history (student_id, action, detail, by_name)
    values (null, 'โครงสร้างสารบรรณ', (case when v_kind = 'dept' then 'ฝ่าย' else 'กลุ่มงาน' end) || ' · ' || btrim(p ->> 'name'), private.sb_name(auth.uid()));
  return v_id;
end $f$;

create or replace function public.sb_unit_delete(p_id uuid) returns text language plpgsql security definer set search_path = '' as $f$
begin
  if not exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'admin') or not coalesce(private.is_staff(), false) then
    raise exception 'เฉพาะผู้ดูแลระบบ TK ONE' using errcode = '42501'; end if;
  if exists (select 1 from public.sb_docs d where d.unit_id = p_id or d.dept_id = p_id) or exists (select 1 from public.sb_units u where u.parent_id = p_id) then
    update public.sb_units u set active = false, updated_at = now() where u.id = p_id;
    return 'hidden';
  end if;
  delete from public.sb_units u where u.id = p_id;
  return 'deleted';
end $f$;

create or replace function public.sb_settings_set(p_prefix text) returns text language plpgsql security definer set search_path = '' as $f$
begin
  if not exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'admin') or not coalesce(private.is_staff(), false) then
    raise exception 'เฉพาะผู้ดูแลระบบ TK ONE' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_prefix, ''))) not between 1 and 40 then raise exception 'รหัสหนังสือ 1–40 ตัวอักษร'; end if;
  update private.sb_settings s set prefix = btrim(p_prefix), updated_at = now() where s.id = 1;
  insert into public.registry_history (student_id, action, detail, by_name) values (null, 'รหัสเลขหนังสือสารบรรณ', btrim(p_prefix), private.sb_name(auth.uid()));
  return btrim(p_prefix);
end $f$;

-- owner: save a draft / submit (submit needs the owner's signature file)
create or replace function public.sb_memo_save(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $f$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_uid uuid := auth.uid(); v_old public.sb_docs; v_unit public.sb_units; v_dept public.sb_units;
  v_files jsonb := coalesce(p -> 'files', '[]'); v_submit boolean := coalesce((p ->> 'submit')::boolean, false); v_status text; v_name text := private.sb_name(auth.uid());
  v_head uuid; v_dep uuid;
begin
  perform private.sb_open();
  if v_id is null then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  select * into v_old from public.sb_docs d where d.id = v_id for update;
  if found and (v_old.owner_id <> v_uid or v_old.status <> 'draft') then raise exception 'แก้ไขได้เฉพาะเจ้าของเรื่อง ขณะยังเป็นร่างหรือถูกส่งกลับ' using errcode = '42501'; end if;
  if not found and (select count(*) from public.sb_docs d where d.owner_id = v_uid and d.created_at > now() - interval '1 day') >= 30 then raise exception 'สร้างบันทึกได้ไม่เกิน 30 เรื่องต่อวัน'; end if;
  if coalesce(p ->> 'urgency', 'normal') not in ('normal', 'urgent', 'most_urgent') then raise exception 'ความเร่งด่วนไม่ถูกต้อง'; end if;
  if jsonb_typeof(v_files) is distinct from 'array' or jsonb_array_length(v_files) > 8
     or exists (select 1 from jsonb_array_elements(v_files) e where coalesce(e ->> 'path', '') not like v_id::text || '/att-%' or char_length(coalesce(e ->> 'name', '')) not between 1 and 200
                   or not exists (select 1 from storage.objects o where o.bucket_id = 'sb-files' and o.name = e ->> 'path')) then raise exception 'ไฟล์แนบไม่ถูกต้อง'; end if;
  select * into v_unit from public.sb_units u where u.id = private.as_uuid(p ->> 'unit_id') and u.kind = 'group' and u.active;
  if v_submit and v_unit.id is null then raise exception 'เลือกกลุ่มงานก่อนส่ง'; end if;
  if v_unit.id is not null then select * into v_dept from public.sb_units u where u.id = v_unit.parent_id; end if;
  v_status := 'draft';
  if v_submit then
    if char_length(btrim(coalesce(p ->> 'body', ''))) < 3 and jsonb_array_length(v_files) = 0 then raise exception 'ใส่เนื้อความหรือแนบไฟล์ก่อนส่ง'; end if;
    if not private.sb_sign_ok(v_id, 'own', p ->> 'sign') then raise exception 'เจ้าของเรื่องต้องลงลายมือชื่อก่อนส่ง'; end if;
    v_head := v_unit.head_id; v_dep := v_dept.head_id;
    if v_dep is null then raise exception 'ฝ่ายนี้ยังไม่มีรองผู้อำนวยการในระบบ (ผู้ดูแลตั้งที่ โครงสร้างหน่วยงาน)'; end if;
    if v_head is null and v_dep <> v_uid then raise exception 'กลุ่มงานนี้ยังไม่มีหัวหน้ากลุ่มงานในระบบ (ผู้ดูแลตั้งที่ โครงสร้างหน่วยงาน)'; end if;
    -- skip a step whose person is the writer (or the same person as the step before)
    v_status := case when v_head is not null and v_head <> v_uid then 'head' when v_dep <> v_uid then 'deputy' else 'clerk' end;
  end if;
  if v_old.id is null then
    insert into public.sb_docs (id, kind, subject, to_whom, body, urgency, unit_id, dept_id, files, owner_id, owner_name, owner_title, log)
      values (v_id, 'memo', btrim(coalesce(p ->> 'subject', '')), coalesce(nullif(btrim(p ->> 'to_whom'), ''), 'ผู้อำนวยการโรงเรียน'), coalesce(p ->> 'body', ''),
              coalesce(p ->> 'urgency', 'normal'), v_unit.id, v_dept.id, v_files, v_uid, v_name, nullif(btrim(p ->> 'owner_title'), ''), private.sb_log('[]', 'สร้างร่าง', null));
  else
    update public.sb_docs d set subject = btrim(coalesce(p ->> 'subject', '')), to_whom = coalesce(nullif(btrim(p ->> 'to_whom'), ''), 'ผู้อำนวยการโรงเรียน'),
      body = coalesce(p ->> 'body', ''), urgency = coalesce(p ->> 'urgency', 'normal'), unit_id = v_unit.id, dept_id = v_dept.id, files = v_files,
      owner_name = v_name, owner_title = nullif(btrim(p ->> 'owner_title'), ''), updated_at = now()
     where d.id = v_id;
  end if;
  if v_submit then
    update public.sb_docs d set status = v_status, owner_sign = p ->> 'sign', submitted_at = now(),
      head_id = case when v_status = 'head' then v_head end, head_name = case when v_status = 'head' then private.sb_name(v_head) end,
      head_sign = null, head_note = null, head_at = null,
      deputy_id = v_dep, deputy_name = private.sb_name(v_dep),
      deputy_sign = case when v_dep = v_uid then p ->> 'sign' end, deputy_note = null, deputy_at = case when v_dep = v_uid then now() end,
      log = private.sb_log(d.log, 'ส่งเรื่อง', null), updated_at = now()
     where d.id = v_id;
    perform private.push_notify(case v_status when 'head' then array[v_head] when 'deputy' then array[v_dep] else private.sb_people('clerk') end,
      'สารบรรณ: บันทึกข้อความรอคุณ', 'มีบันทึกข้อความรอคุณดำเนินการ', '#/repair/sb?id=' || v_id, 'saraban');
  end if;
  return jsonb_build_object('id', v_id, 'status', v_status);
end $f$;

-- every step after the owner
create or replace function public.sb_memo_action(p_id uuid, p_action text, p jsonb default '{}') returns jsonb language plpgsql security definer set search_path = '' as $f$
declare v_d public.sb_docs; v_uid uuid := auth.uid(); v_note text := nullif(btrim(coalesce(p ->> 'note', '')), ''); v_year int; v_seq int; v_prefix text; v_next text;
  v_who text := private.sb_name(auth.uid());
begin
  perform private.sb_open();
  select * into v_d from public.sb_docs d where d.id = p_id for update;
  if not found then raise exception 'ไม่พบบันทึก'; end if;
  if v_note is not null and char_length(v_note) > 2000 then raise exception 'ความเห็นยาวเกิน 2000 ตัวอักษร'; end if;

  if p_action = 'cancel' then
    if v_d.owner_id <> v_uid or v_d.status not in ('draft', 'head', 'deputy') then raise exception 'ยกเลิกได้เฉพาะเจ้าของเรื่อง ก่อนธุรการออกเลข' using errcode = '42501'; end if;
    update public.sb_docs d set status = 'cancelled', log = private.sb_log(d.log, 'ยกเลิก', v_note), updated_at = now() where d.id = p_id;
    return jsonb_build_object('status', 'cancelled');
  end if;

  -- the person of the current step
  if not ((v_d.status = 'head' and v_d.head_id = v_uid) or (v_d.status = 'deputy' and v_d.deputy_id = v_uid)
          or (v_d.status = 'clerk' and private.sb_role('clerk')) or (v_d.status = 'director' and private.sb_role('director'))) then
    raise exception 'ไม่ใช่ขั้นของคุณ' using errcode = '42501'; end if;

  if p_action = 'return' then
    if char_length(coalesce(v_note, '')) < 3 then raise exception 'ใส่เหตุผลที่ส่งกลับแก้ไข'; end if;
    update public.sb_docs d set status = 'draft', return_note = v_note, return_by = v_who, return_at = now(), owner_sign = null,
      log = private.sb_log(d.log, 'ส่งกลับแก้ไข', v_note), updated_at = now() where d.id = p_id;
    perform private.push_notify(array[v_d.owner_id], 'สารบรรณ: บันทึกถูกส่งกลับแก้ไข', 'บันทึกข้อความของคุณถูกส่งกลับให้แก้ไข', '#/repair/sb?id=' || p_id, 'saraban');
    return jsonb_build_object('status', 'draft');
  end if;

  if p_action = 'sign' and v_d.status = 'head' then
    if not private.sb_sign_ok(p_id, 'head', p ->> 'sign') then raise exception 'ลงลายมือชื่อก่อน'; end if;
    v_next := case when v_d.deputy_id = v_uid then 'clerk' else 'deputy' end;
    update public.sb_docs d set head_sign = p ->> 'sign', head_note = v_note, head_name = v_who, head_at = now(), status = v_next,
      deputy_sign = case when v_next = 'clerk' then p ->> 'sign' end, deputy_note = case when v_next = 'clerk' then v_note end, deputy_at = case when v_next = 'clerk' then now() end,
      log = private.sb_log(d.log, 'หัวหน้ากลุ่มงานลงนาม', v_note), updated_at = now() where d.id = p_id;
  elsif p_action = 'sign' and v_d.status = 'deputy' then
    if not private.sb_sign_ok(p_id, 'dep', p ->> 'sign') then raise exception 'ลงลายมือชื่อก่อน'; end if;
    v_next := 'clerk';
    update public.sb_docs d set deputy_sign = p ->> 'sign', deputy_note = v_note, deputy_name = v_who, deputy_at = now(), status = 'clerk',
      log = private.sb_log(d.log, 'รองผู้อำนวยการลงนาม', v_note), updated_at = now() where d.id = p_id;
  elsif p_action = 'register' and v_d.status = 'clerk' then
    v_year := extract(year from (now() at time zone 'Asia/Bangkok'))::int + 543;
    insert into private.sb_counters as c (kind, year, n) values ('memo', v_year, 1)
      on conflict (kind, year) do update set n = c.n + 1 returning c.n into v_seq;
    select s.prefix into v_prefix from private.sb_settings s where s.id = 1;
    v_next := 'director';
    update public.sb_docs d set doc_year = v_year, doc_seq = v_seq, doc_no = 'ที่ ' || v_prefix || '/' || v_seq,
      clerk_id = v_uid, clerk_name = v_who, clerk_note = v_note, clerk_at = now(), status = 'director',
      log = private.sb_log(d.log, 'ธุรการออกเลข ที่ ' || v_prefix || '/' || v_seq, v_note), updated_at = now() where d.id = p_id;
  elsif p_action = 'decide' and v_d.status = 'director' then
    if coalesce(p ->> 'decision', '') not in ('approve', 'reject', 'ack') then raise exception 'เลือกคำสั่งการ'; end if;
    if not private.sb_sign_ok(p_id, 'dir', p ->> 'sign') then raise exception 'ลงลายมือชื่อก่อน'; end if;
    v_next := 'done';
    update public.sb_docs d set director_id = v_uid, director_name = v_who, director_sign = p ->> 'sign', director_note = v_note,
      director_decision = p ->> 'decision', director_at = now(), status = 'done',
      log = private.sb_log(d.log, 'ผู้อำนวยการ' || case p ->> 'decision' when 'approve' then 'อนุมัติ' when 'reject' then 'ไม่อนุมัติ' else 'ทราบ' end, v_note), updated_at = now() where d.id = p_id;
    perform private.push_notify(array(select distinct x from unnest(array[v_d.owner_id, v_d.deputy_id]) x where x is not null),
      'สารบรรณ: ผู้อำนวยการสั่งการแล้ว', 'บันทึกข้อความผ่านการพิจารณาของผู้อำนวยการแล้ว', '#/repair/sb?id=' || p_id, 'saraban');
    return jsonb_build_object('status', 'done');
  else
    raise exception 'การกระทำไม่ถูกต้อง';
  end if;

  perform private.push_notify(case v_next when 'deputy' then array[v_d.deputy_id] when 'clerk' then private.sb_people('clerk') else private.sb_people('director') end,
    'สารบรรณ: บันทึกข้อความรอคุณ', 'มีบันทึกข้อความรอคุณดำเนินการ', '#/repair/sb?id=' || p_id, 'saraban');
  return jsonb_build_object('status', v_next);
end $f$;

-- owner deletes an unsent draft that was never submitted
create or replace function public.sb_memo_delete(p_id uuid) returns text language plpgsql security definer set search_path = '' as $f$
begin
  perform private.sb_open();
  delete from public.sb_docs d where d.id = p_id and d.owner_id = auth.uid() and d.status = 'draft' and d.submitted_at is null;
  if not found then raise exception 'ลบได้เฉพาะร่างของคุณที่ยังไม่เคยส่ง' using errcode = '42501'; end if;
  return 'deleted';
end $f$;

revoke all on function public.sb_me(), public.sb_unit_save(jsonb), public.sb_unit_delete(uuid), public.sb_settings_set(text),
  public.sb_memo_save(jsonb), public.sb_memo_action(uuid, text, jsonb), public.sb_memo_delete(uuid) from public, anon;
grant execute on function public.sb_me(), public.sb_unit_save(jsonb), public.sb_unit_delete(uuid), public.sb_settings_set(text),
  public.sb_memo_save(jsonb), public.sb_memo_action(uuid, text, jsonb), public.sb_memo_delete(uuid) to authenticated;
