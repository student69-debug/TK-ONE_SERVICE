-- งานโภชนาการและอนามัย (owner, 27 Dec 2026; spec docs/specs/2026-12-27-nutrition-design.md).
-- Teachers on the team check every school shop each week (pass / fail per item; score and level are computed HERE, never taken from the page).
-- Students (Student Life accounts, role parent) report shop problems; an anonymous report never shows who sent it to any teacher.
-- Every table: RLS on, no policies, no grants, zz_readonly_guard → reached only through the nt_* functions below.
-- Switch private.tk_switch.nutrition stays OFF until the owner turns it on.

-- ---------- switch ----------
alter table private.tk_switch add column nutrition boolean not null default false;

do $$
declare v_old text; v_new text;
begin
  v_old := pg_get_functiondef('public.tk_status()'::regprocedure);
  v_new := replace(v_old, '''saraban'', s.saraban,', '''saraban'', s.saraban, ''nutrition'', s.nutrition,');
  if v_new = v_old then raise exception 'tk_status: anchor not found'; end if;
  execute v_new;

  v_old := pg_get_functiondef('public.tk_set_status(jsonb)'::regprocedure);
  v_new := replace(v_old, 'saraban = coalesce((p ->> ''saraban'')::boolean, saraban),',
    'saraban = coalesce((p ->> ''saraban'')::boolean, saraban), nutrition = coalesce((p ->> ''nutrition'')::boolean, nutrition),');
  if v_new = v_old then raise exception 'tk_set_status: anchor not found'; end if;
  execute v_new;

  v_old := pg_get_functiondef('public.tk_audit(date,date,text,text,integer)'::regprocedure);
  v_new := replace(v_old, '''inv'', ''sys'', ''sec'', ''fives'')', '''inv'', ''sys'', ''sec'', ''fives'', ''nutrition'')');
  if v_new = v_old then raise exception 'tk_audit: anchor not found'; end if;
  execute v_new;
end $$;

-- ---------- tables ----------
create table public.nt_shops (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 80),
  kind text not null default 'food' check (kind in ('food', 'welfare', 'cafe')),
  zone text check (zone is null or char_length(zone) <= 80),
  sort int not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now()
);

create table public.nt_items (
  id uuid primary key default gen_random_uuid(),
  grp int not null check (grp between 1 and 5),
  text text not null check (char_length(text) between 1 and 200),
  sort int not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now()
);

create table public.nt_team (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  role text not null check (role in ('head', 'inspector')),
  name text not null,
  by_user uuid,
  at timestamptz not null default now()
);

create table public.nt_checks (
  id uuid primary key,
  shop_id uuid not null references public.nt_shops (id),
  week date not null,
  at timestamptz not null default now(),
  by_user uuid not null,
  by_name text not null,
  answers jsonb not null,
  score int not null check (score between 0 and 100),
  level text not null check (level in ('excellent', 'good', 'improve')),
  note text check (note is null or char_length(note) <= 500),
  updated_at timestamptz not null default now()
);
create index nt_checks_shop_week on public.nt_checks (shop_id, week, at desc);
create index nt_checks_week on public.nt_checks (week);

create table public.nt_reports (
  id uuid primary key,
  shop_id uuid not null references public.nt_shops (id),
  kind text not null check (kind in ('foreign', 'dish', 'dress', 'spoiled', 'dirty', 'other')),
  detail text check (detail is null or char_length(detail) <= 1000),
  photo text,
  anonymous boolean not null default false,
  by_user uuid not null,                       -- kept for the daily limit and the answer; never sent to the page
  student_id text,                             -- only when the student chose to give the name
  status text not null default 'new' check (status in ('new', 'checking', 'done')),
  answer text check (answer is null or char_length(answer) <= 1000),
  answer_by uuid,
  answer_name text,
  answer_at timestamptz,
  created_at timestamptz not null default now()
);
create index nt_reports_by_user on public.nt_reports (by_user, created_at desc);
create index nt_reports_shop on public.nt_reports (shop_id, created_at desc);
create index nt_reports_status on public.nt_reports (status, created_at desc);

do $$
declare t text;
begin
  foreach t in array array['nt_shops', 'nt_items', 'nt_team', 'nt_checks', 'nt_reports'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create trigger zz_readonly_guard before insert or update or delete on public.%I for each statement execute function private.readonly_guard()', t);
  end loop;
end $$;

-- checklist draft (กรมอนามัย sanitation criteria; the head edits it)
insert into public.nt_items (grp, sort, text) values
  (1, 1, 'แต่งกายสะอาด สวมหมวกหรือผ้าคลุมผม และผ้ากันเปื้อน'),
  (1, 2, 'เล็บสั้น มือสะอาด ไม่มีบาดแผล'),
  (1, 3, 'ใช้อุปกรณ์หรือถุงมือหยิบจับอาหารปรุงสุก ไม่ใช้มือเปล่า'),
  (1, 4, 'ไม่สูบบุหรี่ ไม่ไอหรือจามรดอาหารขณะเตรียมหรือจำหน่าย'),
  (2, 1, 'วัตถุดิบสด สะอาด มีแหล่งที่มา'),
  (2, 2, 'อาหารปรุงสุกมีฝาปิดหรืออยู่ในตู้ ป้องกันแมลงได้'),
  (2, 3, 'วางอาหารและวัตถุดิบสูงจากพื้นอย่างน้อย 60 ซม.'),
  (2, 4, 'แยกเก็บของสดและของสุก เครื่องปรุงมีฝาปิด'),
  (2, 5, 'ไม่พบอาหารที่สีหรือกลิ่นผิดปกติ'),
  (3, 1, 'ภาชนะสะอาด ไม่แตกหรือบิ่น'),
  (3, 2, 'ล้างภาชนะครบ 3 ขั้นตอน'),
  (3, 3, 'แยกเขียงอาหารสุกและอาหารดิบ'),
  (3, 4, 'เก็บช้อนส้อมโดยตั้งด้ามขึ้นหรือเก็บในที่ปิด'),
  (3, 5, 'ไม่ใช้ภาชนะโฟมใส่อาหารร้อน'),
  (4, 1, 'น้ำดื่มสะอาด ภาชนะมีฝาปิด'),
  (4, 2, 'น้ำแข็งสะอาด ภาชนะมีฝา ใช้ที่ตักด้ามยาว ไม่แช่ของอื่นรวม'),
  (5, 1, 'พื้น โต๊ะ และผนังร้านสะอาด'),
  (5, 2, 'ถังขยะมีฝาปิด ไม่ล้น'),
  (5, 3, 'ไม่พบสัตว์หรือแมลงพาหะ'),
  (5, 4, 'ท่อน้ำทิ้งไม่อุดตัน ไม่มีกลิ่น');

-- ---------- helpers (private) ----------
create function private.nt_switch() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select s.nutrition from private.tk_switch s where s.id = 1), false) $$;
-- staff side open: switch on, or a TK ONE admin (who must be able to set it up before turning it on)
create function private.nt_on() returns boolean language sql stable security definer set search_path to '' as $$
  select auth.uid() is not null and (private.nt_switch() or private.repair_has('admin')) $$;
create function private.nt_role() returns text language sql stable security definer set search_path to '' as $$
  select t.role from public.nt_team t join public.profiles p on p.id = t.user_id
   where t.user_id = auth.uid() and p.staff_status = 'active' and p.role not in ('parent', 'pending', 'intern', 'security') $$;
create function private.nt_staff() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.nt_on() and (private.repair_has('admin') or private.nt_role() is not null), false) $$;
create function private.nt_head() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.nt_on() and (private.repair_has('admin') or private.nt_role() = 'head'), false) $$;
-- a student account (Student Life, role parent with a linked student) while the switch is really on
create function private.nt_student_id() returns text language sql stable security definer set search_path to '' as $$
  select pl.student_id from public.profiles p join public.parent_links pl on pl.user_id = p.id
   where p.id = auth.uid() and p.role = 'parent' and private.nt_switch() order by pl.created_at limit 1 $$;
create function private.nt_level(p_score int) returns text language sql immutable set search_path to '' as $$
  select case when p_score >= 90 then 'excellent' when p_score >= 75 then 'good' else 'improve' end $$;
create function private.nt_week(p_day date default null) returns date language sql stable set search_path to '' as $$
  select date_trunc('week', coalesce(p_day, (now() at time zone 'Asia/Bangkok')::date))::date $$;
create function private.nt_log(p_action text, p_detail text) returns void language sql security definer set search_path to '' as $$
  insert into private.tk_admin_log (by_user, by_name, service, action, detail)
  select auth.uid(), (select coalesce(nullif(p.name, ''), p.email) from public.profiles p where p.id = auth.uid()), 'nutrition', p_action, left(p_detail, 300) $$;
-- who gets team notices: the whole team, or the TK ONE admins while nobody is on it
create function private.nt_team_users(p_heads boolean) returns uuid[] language sql stable security definer set search_path to '' as $$
  select coalesce(nullif(array(select t.user_id from public.nt_team t where not p_heads or t.role = 'head'), '{}'),
                  array(select r.user_id from public.repair_roles r where r.role = 'admin')) $$;
-- the reporter as teachers may see it: nothing when anonymous; never the account id
create function private.nt_reporter(p_anonymous boolean, p_student text) returns jsonb language sql stable security definer set search_path to '' as $$
  select case when p_anonymous or p_student is null then null else
    (select jsonb_build_object('name', s.prefix || s.first_name || ' ' || s.last_name, 'grade', s.grade, 'room', s.room)
       from public.students s where s.id = p_student) end $$;
create function private.nt_report_row(r public.nt_reports) returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', r.id, 'shop_id', r.shop_id, 'shop', (select s.name from public.nt_shops s where s.id = r.shop_id),
    'kind', r.kind, 'detail', r.detail, 'photo', r.photo, 'anonymous', r.anonymous, 'status', r.status, 'answer', r.answer,
    'answer_name', r.answer_name, 'answer_at', r.answer_at, 'created_at', r.created_at,
    'reporter', private.nt_reporter(r.anonymous, r.student_id)) $$;
-- storage: one indexed lookup per file
create function private.nt_upload_ok(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(p_name ~ '^[0-9a-f-]{36}/[a-z0-9-]{1,40}\.jpg$'
    and private.as_uuid(split_part(p_name, '/', 1)) is not null
    and not exists (select 1 from public.nt_reports r where r.id = private.as_uuid(split_part(p_name, '/', 1)))
    and not exists (select 1 from public.nt_checks c where c.id = private.as_uuid(split_part(p_name, '/', 1)) and c.by_user <> auth.uid())
    and (private.nt_staff() or private.nt_student_id() is not null)
    and (select count(*) from storage.objects o where o.bucket_id = 'nt-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day')
        < case when private.nt_staff() then 200 else 10 end, false) $$;
create function private.nt_report_file_ok(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.nt_reports r where r.id = private.as_uuid(split_part(p_name, '/', 1)) and r.by_user = auth.uid() and r.photo = p_name) $$;
-- a file of this folder, uploaded by the caller
create function private.nt_file_mine(p_folder uuid, p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select p_name is not null and split_part(p_name, '/', 1) = p_folder::text
    and exists (select 1 from storage.objects o where o.bucket_id = 'nt-files' and o.name = p_name and o.owner = auth.uid()) $$;

-- ---------- staff functions ----------
create function public.nt_me() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_staff boolean := private.nt_staff(); v_week date := private.nt_week();
begin
  if auth.uid() is null then raise exception 'กรุณาเข้าสู่ระบบ' using errcode = '42501'; end if;
  return jsonb_build_object('on', private.nt_switch(), 'admin', private.repair_has('admin'), 'role', private.nt_role(),
    'staff', v_staff, 'head', private.nt_head(), 'student', private.nt_student_id() is not null, 'week', v_week,
    'open_reports', case when v_staff then (select count(*) from public.nt_reports r where r.status <> 'done') end,
    'unchecked', case when v_staff then (select count(*) from public.nt_shops s where s.active
       and not exists (select 1 from public.nt_checks c where c.shop_id = s.id and c.week = v_week)) end);
end $$;

create function public.nt_board(p_week date default null) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_week date := private.nt_week(p_week);
begin
  if not private.nt_staff() then raise exception 'เฉพาะทีมงานโภชนาการและอนามัย' using errcode = '42501'; end if;
  return jsonb_build_object('week', v_week,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'grp', i.grp, 'text', i.text) order by i.grp, i.sort, i.text)
       from public.nt_items i where i.active), '[]'),
    'shops', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind, 'zone', s.zone,
        'open_reports', (select count(*) from public.nt_reports r where r.shop_id = s.id and r.status <> 'done'),
        'last', (select jsonb_build_object('id', c.id, 'at', c.at, 'score', c.score, 'level', c.level, 'by_name', c.by_name,
                   'mine', c.by_user = auth.uid() and c.at > now() - interval '24 hours',
                   'fails', coalesce((select jsonb_agg(i.text order by i.grp, i.sort) from jsonb_array_elements(c.answers) a
                      join public.nt_items i on i.id = (a ->> 'item')::uuid where not (a ->> 'ok')::boolean), '[]'))
                 from public.nt_checks c where c.shop_id = s.id and c.week = v_week order by c.at desc limit 1))
      order by s.sort, s.name) from public.nt_shops s where s.active), '[]'));
end $$;

create function public.nt_check_save(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_id uuid; v_shop uuid; v_old public.nt_checks; v_ans jsonb := '[]'; v_a jsonb; v_item uuid; v_ok boolean; v_photo text; v_note text;
  v_total int; v_pass int := 0; v_n int := 0; v_score int; v_level text; v_name text;
begin
  if not private.nt_staff() then raise exception 'เฉพาะทีมงานโภชนาการและอนามัย' using errcode = '42501'; end if;
  begin v_id := (p ->> 'id')::uuid; v_shop := (p ->> 'shop_id')::uuid;
  exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_id is null or v_shop is null then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  if not exists (select 1 from public.nt_shops s where s.id = v_shop and s.active) then raise exception 'ไม่พบร้านนี้'; end if;
  select * into v_old from public.nt_checks c where c.id = v_id for update;
  if found then
    if v_old.by_user <> auth.uid() then raise exception 'แก้ได้เฉพาะผู้ตรวจที่บันทึก' using errcode = '42501'; end if;
    if v_old.at < now() - interval '24 hours' then raise exception 'แก้ผลตรวจได้ภายใน 24 ชั่วโมงหลังบันทึก'; end if;
    if v_old.shop_id <> v_shop then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  end if;
  if jsonb_typeof(p -> 'answers') <> 'array' then raise exception 'ไม่มีผลตรวจ'; end if;
  select count(*) into v_total from public.nt_items i where i.active;
  if v_total = 0 then raise exception 'ยังไม่มีเกณฑ์ตรวจ'; end if;
  for v_a in select * from jsonb_array_elements(p -> 'answers') loop
    begin v_item := (v_a ->> 'item')::uuid; v_ok := (v_a ->> 'ok')::boolean;
    exception when others then raise exception 'ผลตรวจไม่ถูกต้อง'; end;
    if v_item is null or v_ok is null or not exists (select 1 from public.nt_items i where i.id = v_item and i.active) then raise exception 'เกณฑ์ตรวจไม่ถูกต้อง'; end if;
    if v_ans @> jsonb_build_array(jsonb_build_object('item', v_item)) then raise exception 'เกณฑ์ตรวจซ้ำ'; end if;
    v_note := nullif(left(trim(coalesce(v_a ->> 'note', '')), 300), '');
    v_photo := nullif(v_a ->> 'photo', '');
    if v_photo is not null and not private.nt_file_mine(v_id, v_photo) then raise exception 'รูปไม่ถูกต้อง'; end if;
    if not v_ok and v_photo is null then raise exception 'ข้อที่ไม่ผ่านต้องมีรูป'; end if;
    v_n := v_n + 1; v_pass := v_pass + v_ok::int;
    v_ans := v_ans || jsonb_build_array(jsonb_build_object('item', v_item, 'ok', v_ok, 'note', v_note, 'photo', v_photo));
  end loop;
  if v_n <> v_total then raise exception 'กรุณาตรวจให้ครบทุกข้อ (% จาก %)', v_n, v_total; end if;
  v_score := round(100.0 * v_pass / v_n); v_level := private.nt_level(v_score);
  v_note := nullif(left(trim(coalesce(p ->> 'note', '')), 500), '');
  v_name := (select coalesce(nullif(pr.name, ''), pr.email) from public.profiles pr where pr.id = auth.uid());
  if v_old.id is null then
    insert into public.nt_checks (id, shop_id, week, by_user, by_name, answers, score, level, note)
    values (v_id, v_shop, private.nt_week(), auth.uid(), v_name, v_ans, v_score, v_level, v_note);
  else
    update public.nt_checks set answers = v_ans, score = v_score, level = v_level, note = v_note, updated_at = now() where id = v_id;
  end if;
  if v_level = 'improve' and coalesce(v_old.level, '') <> 'improve' then
    perform private.push_notify(private.nt_team_users(true), 'ร้านอาหารต้องปรับปรุง',
      (select s.name from public.nt_shops s where s.id = v_shop) || ' ได้ ' || v_score || '%', '#/nt/shop/' || v_shop, 'nt-improve');
  end if;
  return jsonb_build_object('id', v_id, 'score', v_score, 'level', v_level);
end $$;

create function public.nt_shop(p_id uuid) returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.nt_staff() then raise exception 'เฉพาะทีมงานโภชนาการและอนามัย' using errcode = '42501'; end if;
  if not exists (select 1 from public.nt_shops s where s.id = p_id) then raise exception 'ไม่พบร้านนี้'; end if;
  return jsonb_build_object(
    'shop', (select jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind, 'zone', s.zone, 'active', s.active) from public.nt_shops s where s.id = p_id),
    'checks', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'week', c.week, 'at', c.at, 'score', c.score, 'level', c.level,
        'by_name', c.by_name, 'note', c.note, 'answers', c.answers, 'mine', c.by_user = auth.uid() and c.at > now() - interval '24 hours') order by c.at desc)
      from (select * from public.nt_checks c where c.shop_id = p_id order by c.at desc limit 26) c), '[]'),
    'reports', coalesce((select jsonb_agg(private.nt_report_row(r) order by r.created_at desc)
      from (select * from public.nt_reports r where r.shop_id = p_id order by r.created_at desc limit 50) r), '[]'));
end $$;

create function public.nt_reports_list(p_status text default null) returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.nt_staff() then raise exception 'เฉพาะทีมงานโภชนาการและอนามัย' using errcode = '42501'; end if;
  if p_status is not null and p_status not in ('new', 'checking', 'done') then raise exception 'สถานะไม่ถูกต้อง'; end if;
  return coalesce((select jsonb_agg(private.nt_report_row(r) order by r.created_at desc)
    from (select * from public.nt_reports r where p_status is null or r.status = p_status order by r.created_at desc limit 300) r), '[]');
end $$;

create function public.nt_report_answer(p_id uuid, p_status text, p_answer text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_r public.nt_reports; v_answer text := nullif(left(trim(coalesce(p_answer, '')), 1000), '');
begin
  if not private.nt_staff() then raise exception 'เฉพาะทีมงานโภชนาการและอนามัย' using errcode = '42501'; end if;
  if p_status not in ('checking', 'done') then raise exception 'สถานะไม่ถูกต้อง'; end if;
  if char_length(coalesce(p_answer, '')) > 1000 then raise exception 'คำตอบยาวเกินไป'; end if;
  select * into v_r from public.nt_reports r where r.id = p_id for update;
  if not found then raise exception 'ไม่พบเรื่องนี้'; end if;
  update public.nt_reports set status = p_status, answer = coalesce(v_answer, answer),
    answer_by = auth.uid(), answer_name = (select coalesce(nullif(pr.name, ''), pr.email) from public.profiles pr where pr.id = auth.uid()), answer_at = now()
   where id = p_id;
  if v_answer is not null or p_status = 'done' then
    perform private.push_notify(array[v_r.by_user], 'งานโภชนาการตอบเรื่องที่คุณแจ้ง',
      'เรื่องร้าน ' || (select s.name from public.nt_shops s where s.id = v_r.shop_id) || case when p_status = 'done' then ' · ดำเนินการเสร็จแล้ว' else ' · กำลังตรวจสอบ' end,
      '#/nt/send', 'nt-answer');
  end if;
  return private.nt_report_row((select r from public.nt_reports r where r.id = p_id));
end $$;

create function public.nt_summary(p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_from timestamptz; v_to timestamptz;
begin
  if not private.nt_staff() then raise exception 'เฉพาะทีมงานโภชนาการและอนามัย' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'ช่วงวันที่ไม่ถูกต้อง (ไม่เกิน 400 วัน)'; end if;
  v_from := p_from::timestamp at time zone 'Asia/Bangkok'; v_to := (p_to + 1)::timestamp at time zone 'Asia/Bangkok';
  return (with lc as (   -- the result of a week = its newest check
      select distinct on (c.shop_id, c.week) c.* from public.nt_checks c where c.at >= v_from and c.at < v_to order by c.shop_id, c.week, c.at desc)
    select jsonb_build_object('from', p_from, 'to', p_to,
      'shops', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind,
          'checks', (select count(*) from lc where lc.shop_id = s.id),
          'avg', (select round(avg(lc.score)) from lc where lc.shop_id = s.id),
          'improve', (select count(*) from lc where lc.shop_id = s.id and lc.level = 'improve'),
          'reports', (select count(*) from public.nt_reports r where r.shop_id = s.id and r.created_at >= v_from and r.created_at < v_to)) order by s.sort, s.name)
        from public.nt_shops s where s.active or exists (select 1 from lc where lc.shop_id = s.id)), '[]'),
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', x.item, 'text', i.text, 'grp', i.grp, 'fails', x.n) order by x.n desc, i.grp, i.sort)
        from (select (a ->> 'item')::uuid item, count(*) n from lc, jsonb_array_elements(lc.answers) a where not (a ->> 'ok')::boolean group by 1) x
        join public.nt_items i on i.id = x.item), '[]'),
      'reports', jsonb_build_object(
        'by_kind', coalesce((select jsonb_object_agg(k, n) from (select r.kind k, count(*) n from public.nt_reports r where r.created_at >= v_from and r.created_at < v_to group by 1) q), '{}'),
        'by_status', coalesce((select jsonb_object_agg(k, n) from (select r.status k, count(*) n from public.nt_reports r where r.created_at >= v_from and r.created_at < v_to group by 1) q), '{}'))));
end $$;

-- ---------- head / admin ----------
create function public.nt_settings() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.nt_head() then raise exception 'เฉพาะหัวหน้างานโภชนาการและอนามัย' using errcode = '42501'; end if;
  return jsonb_build_object(
    'shops', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind, 'zone', s.zone, 'sort', s.sort, 'active', s.active) order by s.active desc, s.sort, s.name) from public.nt_shops s), '[]'),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'grp', i.grp, 'text', i.text, 'sort', i.sort, 'active', i.active) order by i.active desc, i.grp, i.sort) from public.nt_items i), '[]'),
    'team', coalesce((select jsonb_agg(jsonb_build_object('user_id', t.user_id, 'role', t.role, 'name', t.name) order by t.role, t.name) from public.nt_team t), '[]'));
end $$;

create function public.nt_shop_save(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_id uuid; v_name text := trim(coalesce(p ->> 'name', '')); v_kind text := coalesce(p ->> 'kind', 'food'); v_zone text := nullif(trim(coalesce(p ->> 'zone', '')), '');
begin
  if not private.nt_head() then raise exception 'เฉพาะหัวหน้างานโภชนาการและอนามัย' using errcode = '42501'; end if;
  if char_length(v_name) not between 1 and 80 then raise exception 'ชื่อร้าน 1–80 ตัวอักษร'; end if;
  if v_kind not in ('food', 'welfare', 'cafe') then raise exception 'ประเภทร้านไม่ถูกต้อง'; end if;
  if char_length(coalesce(v_zone, '')) > 80 then raise exception 'ที่ตั้งยาวเกินไป'; end if;
  begin v_id := nullif(p ->> 'id', '')::uuid; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_id is null then
    insert into public.nt_shops (name, kind, zone, sort) values (v_name, v_kind, v_zone, coalesce((p ->> 'sort')::int, 0)) returning id into v_id;
    perform private.nt_log('เพิ่มร้าน', v_name);
  else
    update public.nt_shops set name = v_name, kind = v_kind, zone = v_zone, sort = coalesce((p ->> 'sort')::int, sort),
      active = coalesce((p ->> 'active')::boolean, active), updated_at = now() where id = v_id;
    if not found then raise exception 'ไม่พบร้านนี้'; end if;
    perform private.nt_log('แก้ไขร้าน', v_name || case when (p ->> 'active')::boolean is false then ' (ปิดใช้)' else '' end);
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create function public.nt_item_save(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_id uuid; v_text text := trim(coalesce(p ->> 'text', '')); v_grp int;
begin
  if not private.nt_head() then raise exception 'เฉพาะหัวหน้างานโภชนาการและอนามัย' using errcode = '42501'; end if;
  begin v_id := nullif(p ->> 'id', '')::uuid; v_grp := (p ->> 'grp')::int; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_grp is null or v_grp not between 1 and 5 then raise exception 'หมวดไม่ถูกต้อง'; end if;
  if char_length(v_text) not between 1 and 200 then raise exception 'ข้อความเกณฑ์ 1–200 ตัวอักษร'; end if;
  if v_id is null then
    insert into public.nt_items (grp, text, sort) values (v_grp, v_text, coalesce((p ->> 'sort')::int, 99)) returning id into v_id;
    perform private.nt_log('เพิ่มเกณฑ์', v_text);
  else
    update public.nt_items set grp = v_grp, text = v_text, sort = coalesce((p ->> 'sort')::int, sort),
      active = coalesce((p ->> 'active')::boolean, active), updated_at = now() where id = v_id;
    if not found then raise exception 'ไม่พบเกณฑ์นี้'; end if;
    perform private.nt_log('แก้ไขเกณฑ์', v_text || case when (p ->> 'active')::boolean is false then ' (ปิดใช้)' else '' end);
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- admin: head or inspector; head: inspectors only. p_role null = remove from the team
create function public.nt_team_set(p_user uuid, p_role text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_admin boolean := private.repair_has('admin'); v_cur text; v_name text;
begin
  if not private.nt_head() then raise exception 'เฉพาะหัวหน้างานโภชนาการและอนามัย' using errcode = '42501'; end if;
  if p_role is not null and p_role not in ('head', 'inspector') then raise exception 'บทบาทไม่ถูกต้อง'; end if;
  select t.role into v_cur from public.nt_team t where t.user_id = p_user;
  if not v_admin and (p_role = 'head' or v_cur = 'head') then raise exception 'ตั้งหรือเปลี่ยนหัวหน้างานได้เฉพาะผู้ดูแลระบบ' using errcode = '42501'; end if;
  select coalesce(nullif(p.name, ''), p.email) into v_name from public.profiles p
   where p.id = p_user and p.staff_status = 'active' and p.role not in ('parent', 'pending', 'intern', 'security');
  if v_name is null then raise exception 'ต้องเป็นบัญชีครู / บุคลากร'; end if;
  if p_role is null then
    delete from public.nt_team where user_id = p_user;
    perform private.nt_log('ลบออกจากทีม', v_name);
  else
    insert into public.nt_team (user_id, role, name, by_user) values (p_user, p_role, v_name, auth.uid())
      on conflict (user_id) do update set role = excluded.role, name = excluded.name, by_user = excluded.by_user, at = now();
    perform private.nt_log('ตั้งทีมงาน', v_name || ' = ' || case p_role when 'head' then 'หัวหน้างาน' else 'ผู้ตรวจ' end);
    if v_cur is distinct from p_role then
      perform private.push_notify(array[p_user], 'งานโภชนาการและอนามัย',
        'คุณได้รับสิทธิ์' || case p_role when 'head' then 'หัวหน้างาน' else 'ผู้ตรวจร้านอาหาร' end, '#/nt', 'nt-team');
    end if;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- student functions ----------
create function public.nt_shops_public() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if private.nt_student_id() is null and not private.nt_staff() then raise exception 'ยังไม่เปิดให้ใช้งาน' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind) order by s.sort, s.name) from public.nt_shops s where s.active), '[]');
end $$;

create function public.nt_report_send(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_sid text := private.nt_student_id(); v_id uuid; v_shop uuid; v_kind text := p ->> 'kind';
  v_detail text := nullif(trim(coalesce(p ->> 'detail', '')), ''); v_photo text := nullif(p ->> 'photo', '');
  v_anon boolean := coalesce((p ->> 'anonymous')::boolean, false); v_shop_name text;
begin
  if v_sid is null then raise exception 'เฉพาะนักเรียน และต้องเปิดใช้งานแล้ว' using errcode = '42501'; end if;
  begin v_id := (p ->> 'id')::uuid; v_shop := (p ->> 'shop_id')::uuid; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_id is null or v_shop is null then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  select s.name into v_shop_name from public.nt_shops s where s.id = v_shop and s.active;
  if v_shop_name is null then raise exception 'ไม่พบร้านนี้'; end if;
  if v_kind is null or v_kind not in ('foreign', 'dish', 'dress', 'spoiled', 'dirty', 'other') then raise exception 'ประเภทปัญหาไม่ถูกต้อง'; end if;
  if char_length(coalesce(v_detail, '')) > 1000 then raise exception 'รายละเอียดยาวเกินไป (ไม่เกิน 1,000 ตัวอักษร)'; end if;
  if v_kind = 'other' and v_detail is null then raise exception 'กรุณาเขียนรายละเอียด'; end if;
  if v_photo is not null and not private.nt_file_mine(v_id, v_photo) then raise exception 'รูปไม่ถูกต้อง'; end if;
  if exists (select 1 from public.nt_reports r where r.id = v_id) then raise exception 'ส่งเรื่องนี้แล้ว'; end if;
  if (select count(*) from public.nt_reports r where r.by_user = auth.uid()
        and r.created_at >= ((now() at time zone 'Asia/Bangkok')::date)::timestamp at time zone 'Asia/Bangkok') >= 5 then
    raise exception 'แจ้งได้วันละไม่เกิน 5 เรื่อง';
  end if;
  insert into public.nt_reports (id, shop_id, kind, detail, photo, anonymous, by_user, student_id)
  values (v_id, v_shop, v_kind, v_detail, v_photo, v_anon, auth.uid(), case when v_anon then null else v_sid end);
  perform private.push_notify(private.nt_team_users(false), 'นักเรียนแจ้งปัญหาร้านอาหาร',
    v_shop_name || ' · ' || case v_kind when 'foreign' then 'พบสิ่งแปลกปลอม' when 'dish' then 'ภาชนะไม่สะอาด' when 'dress' then 'ผู้ขายแต่งกายไม่ถูกสุขลักษณะ'
      when 'spoiled' then 'อาหารเสียหรือมีกลิ่น' when 'dirty' then 'ร้านหรือพื้นที่สกปรก' else 'อื่น ๆ' end, '#/nt/reports', 'nt-report');
  return jsonb_build_object('id', v_id);
end $$;

create function public.nt_my_reports() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if private.nt_student_id() is null then raise exception 'เฉพาะนักเรียน' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'shop', s.name, 'kind', r.kind, 'detail', r.detail, 'photo', r.photo,
      'anonymous', r.anonymous, 'status', r.status, 'answer', r.answer, 'answer_at', r.answer_at, 'created_at', r.created_at) order by r.created_at desc)
    from public.nt_reports r join public.nt_shops s on s.id = r.shop_id
    where r.by_user = auth.uid() and r.created_at > now() - interval '120 days'), '[]');
end $$;

-- ---------- files ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('nt-files', 'nt-files', false, 5242880, array['image/jpeg']) on conflict (id) do nothing;
create policy "nt files upload" on storage.objects for insert to authenticated with check (bucket_id = 'nt-files' and private.nt_upload_ok(name));
create policy "nt files read" on storage.objects for select to authenticated
  using (bucket_id = 'nt-files' and (owner = (select auth.uid()) or (select private.nt_staff()) or private.nt_report_file_ok(name)));

-- ---------- rights of every function ----------
do $r$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.pronamespace = 'public'::regnamespace pub, p.proname nm
             from pg_proc p where p.proname like 'nt\_%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.pub or f.nm in ('nt_upload_ok', 'nt_report_file_ok', 'nt_staff') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $r$;
