-- ปฏิทินโรงเรียน + พัสดุถึงโรงเรียน (owner, 29 Dec 2026: "ตกลงทั้งสองแบบ ใช้ทาง ก เขียน SQL ได้เลย").
-- Calendar: school events entered by the people the annual-calendar meeting names (repair role 'calendar', set by a TK admin);
--   a big event only WARNS a room / vehicle booking (owner: "ให้แค่ระบบเตือน แต่ยังจองได้").
-- Mailroom: guards / security heads / central clerk / TK admins log a parcel (photo, recipient), the teacher presses "รับของแล้ว";
--   parcels with no known recipient are shown to every staff member (way ก) who can say "นี่ของฉัน"; a logger confirms.
-- Every table: RLS on, no policies, no grants, zz_readonly_guard → reached only through the functions below.

-- ---------- switches (on: both were approved for use) ----------
alter table private.tk_switch add column cal boolean not null default true, add column mail boolean not null default true;

do $$
declare v_old text; v_new text;
begin
  v_old := pg_get_functiondef('public.tk_status()'::regprocedure);
  v_new := replace(v_old, '''nutrition'', s.nutrition,', '''nutrition'', s.nutrition, ''cal'', s.cal, ''mail'', s.mail,');
  if v_new = v_old then raise exception 'tk_status: anchor not found'; end if;
  execute v_new;

  v_old := pg_get_functiondef('public.tk_set_status(jsonb)'::regprocedure);
  v_new := replace(v_old, 'nutrition = coalesce((p ->> ''nutrition'')::boolean, nutrition),',
    'nutrition = coalesce((p ->> ''nutrition'')::boolean, nutrition), cal = coalesce((p ->> ''cal'')::boolean, cal), mail = coalesce((p ->> ''mail'')::boolean, mail),');
  if v_new = v_old then raise exception 'tk_set_status: anchor not found'; end if;
  execute v_new;

  v_old := pg_get_functiondef('public.tk_audit(date,date,text,text,integer)'::regprocedure);
  v_new := replace(v_old, '''fives'', ''nutrition'')', '''fives'', ''nutrition'', ''cal'', ''mail'')');
  if v_new = v_old then raise exception 'tk_audit: anchor not found'; end if;
  execute v_new;

  -- the new role "ผู้จัดทำปฏิทินโรงเรียน" (additive: the old roles are untouched)
  v_old := pg_get_functiondef('public.repair_set_roles(uuid,text[])'::regprocedure);
  v_new := replace(v_old, '''clerk'', ''director'')) then', '''clerk'', ''director'', ''calendar'')) then');
  if v_new = v_old then raise exception 'repair_set_roles: role list anchor not found'; end if;
  v_old := v_new;
  v_new := replace(v_old, 'when ''director'' then ''ผู้อำนวยการ''', 'when ''director'' then ''ผู้อำนวยการ'' when ''calendar'' then ''ผู้จัดทำปฏิทินโรงเรียน''');
  if v_new = v_old then raise exception 'repair_set_roles: label anchor not found'; end if;
  execute v_new;
end $$;

alter table public.repair_roles drop constraint repair_roles_role_check;
alter table public.repair_roles add constraint repair_roles_role_check
  check (role = any (array['approver', 'technician', 'admin', 'storekeeper', 'bhead', 'news', 'clerk', 'director', 'calendar']));

-- ---------- tables ----------
create table public.tk_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 200),
  starts_on date not null,
  ends_on date not null,
  start_time time,
  end_time time,
  place text check (place is null or char_length(place) <= 200),
  big boolean not null default false,
  note text check (note is null or char_length(note) <= 1000),
  by_user uuid,
  by_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_on >= starts_on and ends_on <= starts_on + 60),
  check ((start_time is null) = (end_time is null)),
  check (start_time is null or ends_on > starts_on or end_time > start_time)
);
create index tk_events_starts on public.tk_events (starts_on);
create index tk_events_ends on public.tk_events (ends_on);

create table public.tk_mail (
  id uuid primary key,
  to_user uuid references public.profiles (id) on delete set null,
  to_name text not null check (char_length(to_name) between 1 and 120),
  carrier text not null check (carrier in ('thaipost', 'kerry', 'flash', 'jt', 'shopee', 'lazada', 'other')),
  kind text not null check (kind in ('box', 'envelope', 'official', 'other')),
  place text not null check (place in ('guard', 'office')),
  photo text,
  note text check (note is null or char_length(note) <= 300),
  status text not null default 'waiting' check (status in ('waiting', 'received', 'handed', 'returned')),
  by_user uuid not null,
  by_name text not null,
  created_at timestamptz not null default now(),
  claim_user uuid references public.profiles (id) on delete set null,
  claim_name text,
  claim_at timestamptz,
  done_at timestamptz,
  done_by uuid,
  done_name text,
  receiver text check (receiver is null or char_length(receiver) <= 120),
  done_note text check (done_note is null or char_length(done_note) <= 300),
  reminded_at timestamptz,
  updated_at timestamptz not null default now()
);
create index tk_mail_to on public.tk_mail (to_user, status);
create index tk_mail_status on public.tk_mail (status, created_at desc);
create index tk_mail_claim on public.tk_mail (claim_user) where claim_user is not null;
create index tk_mail_by on public.tk_mail (by_user, created_at desc);

do $$
declare t text;
begin
  foreach t in array array['tk_events', 'tk_mail'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create trigger zz_readonly_guard before insert or update or delete on public.%I for each statement execute function private.readonly_guard()', t);
  end loop;
end $$;

-- ---------- helpers ----------
create function private.cal_on() returns boolean language sql stable security definer set search_path to '' as $$
  select auth.uid() is not null and private.is_staff()
     and (coalesce((select s.cal from private.tk_switch s where s.id = 1), false) or private.repair_has('admin')) $$;
create function private.cal_editor() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.cal_on() and private.repair_has('calendar'), false) $$;     -- repair_has also says yes for a TK admin
create function private.mail_on() returns boolean language sql stable security definer set search_path to '' as $$
  select auth.uid() is not null and (coalesce((select s.mail from private.tk_switch s where s.id = 1), false) or private.repair_has('admin')) $$;
-- who logs parcels: security guards / heads, the central clerk, TK admins
create function private.mail_logger() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.mail_on() and (private.repair_has('clerk') or private.sec_has('guard') or private.sec_has('head') or private.sec_has('admin')), false) $$;
create function private.mail_staff() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.mail_on() and private.is_staff(), false) $$;
create function private.tk_name() returns text language sql stable security definer set search_path to '' as $$
  select coalesce(nullif(p.name, ''), p.email) from public.profiles p where p.id = auth.uid() $$;
create function private.tk_svc_log(p_service text, p_action text, p_detail text) returns void language sql security definer set search_path to '' as $$
  insert into private.tk_admin_log (by_user, by_name, service, action, detail) select auth.uid(), private.tk_name(), p_service, p_action, left(p_detail, 300) $$;
create function private.mail_loggers() returns uuid[] language sql stable security definer set search_path to '' as $$
  select coalesce(array(select distinct x.u from (
      select r.user_id u from public.repair_roles r where r.role in ('clerk', 'admin')
      union select s.user_id from public.sec_roles s) x), '{}') $$;
create function private.mail_active_staff(p_user uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.profiles p where p.id = p_user and p.staff_status = 'active'
     and p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')) $$;
create function private.mail_row(m public.tk_mail) returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', m.id, 'to_user', m.to_user, 'to_name', m.to_name, 'carrier', m.carrier, 'kind', m.kind, 'place', m.place,
    'photo', m.photo, 'note', m.note, 'status', m.status, 'by_name', m.by_name, 'created_at', m.created_at,
    'claim_name', m.claim_name, 'claim_at', m.claim_at, 'mine', m.to_user = auth.uid(), 'claim_mine', m.claim_user = auth.uid(),
    'done_at', m.done_at, 'done_name', m.done_name, 'receiver', m.receiver, 'done_note', m.done_note) $$;
-- storage: one indexed lookup per file
create function private.mail_upload_ok(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(p_name ~ '^[0-9a-f-]{36}/[a-z0-9-]{1,40}\.jpg$'
    and private.as_uuid(split_part(p_name, '/', 1)) is not null
    and not exists (select 1 from public.tk_mail m where m.id = private.as_uuid(split_part(p_name, '/', 1)))
    and private.mail_logger()
    and (select count(*) from storage.objects o where o.bucket_id = 'tk-mail' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 300, false) $$;
create function private.mail_file_ok(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.mail_logger() or exists (select 1 from public.tk_mail m where m.id = private.as_uuid(split_part(p_name, '/', 1)) and m.photo = p_name
     and (m.to_user = auth.uid() or m.claim_user = auth.uid() or (m.to_user is null and m.status = 'waiting' and private.mail_staff()))), false) $$;

-- ---------- calendar ----------
create function public.tk_cal(p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.cal_on() then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 100 then raise exception 'ช่วงวันที่ไม่ถูกต้อง (ไม่เกิน 100 วัน)'; end if;
  return jsonb_build_object('editor', private.cal_editor(),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'starts_on', e.starts_on, 'ends_on', e.ends_on,
        'start_time', to_char(e.start_time, 'HH24:MI'), 'end_time', to_char(e.end_time, 'HH24:MI'), 'place', e.place, 'big', e.big, 'note', e.note,
        'by_name', e.by_name, 'updated_at', e.updated_at) order by e.starts_on, e.start_time nulls first, e.title)
      from public.tk_events e where e.starts_on <= p_to and e.ends_on >= p_from), '[]'),
    'holidays', coalesce((select jsonb_agg(jsonb_build_object('day', h.day, 'name', h.name) order by h.day)
      from private.tk_holidays h where h.day between p_from and p_to), '[]'));
end $$;

create function private.cal_check(p jsonb) returns public.tk_events language plpgsql stable set search_path to '' as $$
declare e public.tk_events;
begin
  begin
    e.title := nullif(trim(coalesce(p ->> 'title', '')), '');
    e.starts_on := (p ->> 'starts_on')::date; e.ends_on := coalesce(nullif(p ->> 'ends_on', '')::date, (p ->> 'starts_on')::date);
    e.start_time := nullif(p ->> 'start_time', '')::time; e.end_time := nullif(p ->> 'end_time', '')::time;
  exception when others then raise exception 'วันที่หรือเวลาไม่ถูกต้อง'; end;
  e.place := nullif(trim(coalesce(p ->> 'place', '')), ''); e.note := nullif(trim(coalesce(p ->> 'note', '')), '');
  e.big := coalesce((p ->> 'big')::boolean, false);
  if e.title is null or char_length(e.title) > 200 then raise exception 'ชื่องานต้องมี 1–200 ตัวอักษร'; end if;
  if e.starts_on is null then raise exception 'กรุณาเลือกวันเริ่มงาน'; end if;
  if e.ends_on < e.starts_on or e.ends_on > e.starts_on + 60 then raise exception 'วันสิ้นสุดต้องไม่ก่อนวันเริ่ม และงานยาวไม่เกิน 60 วัน'; end if;
  if e.starts_on < date '2020-01-01' or e.starts_on > (now() at time zone 'Asia/Bangkok')::date + 800 then raise exception 'วันที่ไม่ถูกต้อง'; end if;
  if (e.start_time is null) <> (e.end_time is null) then raise exception 'ใส่เวลาเริ่มและเวลาสิ้นสุดให้ครบ หรือเว้นว่างทั้งคู่ (ทั้งวัน)'; end if;
  if e.start_time is not null and e.ends_on = e.starts_on and e.end_time <= e.start_time then raise exception 'เวลาสิ้นสุดต้องหลังเวลาเริ่ม'; end if;
  if char_length(coalesce(e.place, '')) > 200 or char_length(coalesce(e.note, '')) > 1000 then raise exception 'สถานที่หรือหมายเหตุยาวเกินไป'; end if;
  return e;
end $$;

create function public.tk_event_save(p jsonb) returns uuid language plpgsql security definer set search_path to '' as $$
declare e public.tk_events; v_id uuid;
begin
  if not private.cal_editor() then raise exception 'เฉพาะผู้จัดทำปฏิทินโรงเรียน' using errcode = '42501'; end if;
  e := private.cal_check(p);
  begin v_id := nullif(p ->> 'id', '')::uuid; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_id is null then
    insert into public.tk_events (title, starts_on, ends_on, start_time, end_time, place, big, note, by_user, by_name)
    values (e.title, e.starts_on, e.ends_on, e.start_time, e.end_time, e.place, e.big, e.note, auth.uid(), private.tk_name()) returning id into v_id;
    perform private.tk_svc_log('cal', 'เพิ่มงานในปฏิทิน', e.title || ' · ' || e.starts_on);
  else
    update public.tk_events set title = e.title, starts_on = e.starts_on, ends_on = e.ends_on, start_time = e.start_time, end_time = e.end_time,
      place = e.place, big = e.big, note = e.note, by_user = auth.uid(), by_name = private.tk_name(), updated_at = now() where id = v_id;
    if not found then raise exception 'ไม่พบงานนี้'; end if;
    perform private.tk_svc_log('cal', 'แก้ไขงานในปฏิทิน', e.title || ' · ' || e.starts_on);
  end if;
  return v_id;
end $$;

create function public.tk_event_delete(p_id uuid) returns text language plpgsql security definer set search_path to '' as $$
declare v_t text;
begin
  if not private.cal_editor() then raise exception 'เฉพาะผู้จัดทำปฏิทินโรงเรียน' using errcode = '42501'; end if;
  delete from public.tk_events where id = p_id returning title || ' · ' || starts_on into v_t;
  if v_t is null then raise exception 'ไม่พบงานนี้'; end if;
  perform private.tk_svc_log('cal', 'ลบงานในปฏิทิน', v_t);
  return 'ok';
end $$;

-- the annual calendar from Excel: every row is checked first; one bad row = nothing saved. Same title + start day already there = skipped.
create function public.tk_event_import(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_a jsonb; e public.tk_events; v_i int := 0; v_add int := 0; v_skip int := 0;
begin
  if not private.cal_editor() then raise exception 'เฉพาะผู้จัดทำปฏิทินโรงเรียน' using errcode = '42501'; end if;
  if jsonb_typeof(p) <> 'array' or jsonb_array_length(p) = 0 or jsonb_array_length(p) > 500 then raise exception 'นำเข้าได้ครั้งละ 1–500 งาน'; end if;
  for v_a in select * from jsonb_array_elements(p) loop
    v_i := v_i + 1;
    begin e := private.cal_check(v_a);
    exception when others then raise exception 'แถวที่ %: %', v_i, sqlerrm; end;
  end loop;
  for v_a in select * from jsonb_array_elements(p) loop
    e := private.cal_check(v_a);
    if exists (select 1 from public.tk_events x where x.starts_on = e.starts_on and lower(x.title) = lower(e.title)) then v_skip := v_skip + 1; continue; end if;
    insert into public.tk_events (title, starts_on, ends_on, start_time, end_time, place, big, note, by_user, by_name)
    values (e.title, e.starts_on, e.ends_on, e.start_time, e.end_time, e.place, e.big, e.note, auth.uid(), private.tk_name());
    v_add := v_add + 1;
  end loop;
  perform private.tk_svc_log('cal', 'นำเข้าปฏิทินจาก Excel', 'เพิ่ม ' || v_add || ' งาน · ซ้ำ ' || v_skip);
  return jsonb_build_object('added', v_add, 'skipped', v_skip);
end $$;

-- ---------- mailroom ----------
create function public.tk_mail_me() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not (private.mail_staff() or private.mail_logger()) then return jsonb_build_object('on', false); end if;
  return jsonb_build_object('on', true, 'logger', private.mail_logger(), 'staff', private.mail_staff(),
    'mine', (select count(*) from public.tk_mail m where m.to_user = auth.uid() and m.status = 'waiting'),
    'unknown', (select count(*) from public.tk_mail m where m.to_user is null and m.status = 'waiting'),
    'claims', case when private.mail_logger() then (select count(*) from public.tk_mail m where m.to_user is null and m.claim_user is not null and m.status = 'waiting') end,
    'waiting', case when private.mail_logger() then (select count(*) from public.tk_mail m where m.status = 'waiting') end);
end $$;

-- p_box: mine (to me / claimed by me, 120 days) · unknown (no recipient, waiting: every staff member, way ก) · all (loggers: waiting + 60 days)
create function public.tk_mail_list(p_box text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if p_box = 'mine' and private.mail_staff() then
    return coalesce((select jsonb_agg(private.mail_row(m) order by m.status <> 'waiting', m.created_at desc) from public.tk_mail m
      where (m.to_user = auth.uid() or m.claim_user = auth.uid()) and m.created_at > now() - interval '120 days'), '[]');
  elsif p_box = 'unknown' and (private.mail_staff() or private.mail_logger()) then
    return coalesce((select jsonb_agg(private.mail_row(m) order by m.created_at desc) from public.tk_mail m
      where m.to_user is null and m.status = 'waiting'), '[]');
  elsif p_box = 'all' and private.mail_logger() then
    return coalesce((select jsonb_agg(private.mail_row(m) order by m.status <> 'waiting', m.created_at desc) from public.tk_mail m
      where m.status = 'waiting' or m.created_at > now() - interval '60 days'), '[]');
  end if;
  raise exception 'ไม่มีสิทธิ์ดูรายการนี้' using errcode = '42501';
end $$;

-- the recipient picker of the logging form: names only, loggers only, 20 at a time
create function public.tk_mail_people(p_q text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_q text := replace(replace(trim(coalesce(p_q, '')), '%', ''), '_', '');
begin
  if not private.mail_logger() then raise exception 'เฉพาะผู้ลงรายการพัสดุ' using errcode = '42501'; end if;
  if char_length(v_q) < 2 or char_length(v_q) > 60 then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name) order by x.name) from (
      select p.id, coalesce(nullif(p.name, ''), p.email) as name from public.profiles p
       where p.staff_status = 'active' and p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')
         and (p.name ilike '%' || v_q || '%' or coalesce(array_to_string(p.aka, ' '), '') ilike '%' || v_q || '%')
       order by p.name limit 20) x), '[]');
end $$;

create function public.tk_mail_save(p jsonb) returns uuid language plpgsql security definer set search_path to '' as $$
declare v_id uuid; v_to uuid; v_name text; v_photo text := nullif(p ->> 'photo', ''); v_carrier text := p ->> 'carrier'; v_kind text := p ->> 'kind';
  v_place text := p ->> 'place'; v_note text := nullif(trim(coalesce(p ->> 'note', '')), '');
begin
  if not private.mail_logger() then raise exception 'เฉพาะผู้ลงรายการพัสดุ (ป้อมยาม / ธุรการ)' using errcode = '42501'; end if;
  begin v_id := (p ->> 'id')::uuid; v_to := nullif(p ->> 'to_user', '')::uuid; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_id is null then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  if exists (select 1 from public.tk_mail m where m.id = v_id) then raise exception 'บันทึกรายการนี้แล้ว'; end if;
  if v_to is not null then
    if not private.mail_active_staff(v_to) then raise exception 'ไม่พบครู / บุคลากรคนนี้'; end if;
    select coalesce(nullif(pr.name, ''), pr.email) into v_name from public.profiles pr where pr.id = v_to;
  else
    v_name := nullif(trim(coalesce(p ->> 'to_name', '')), '');
    if v_name is null then raise exception 'เลือกผู้รับ หรือพิมพ์ชื่อตามที่เขียนบนกล่อง'; end if;
  end if;
  if char_length(v_name) > 120 then raise exception 'ชื่อผู้รับยาวเกินไป'; end if;
  if v_carrier is null or v_carrier not in ('thaipost', 'kerry', 'flash', 'jt', 'shopee', 'lazada', 'other') then raise exception 'เลือกบริษัทขนส่ง'; end if;
  if v_kind is null or v_kind not in ('box', 'envelope', 'official', 'other') then raise exception 'เลือกชนิดพัสดุ'; end if;
  if v_place is null or v_place not in ('guard', 'office') then raise exception 'เลือกที่เก็บ'; end if;
  if char_length(coalesce(v_note, '')) > 300 then raise exception 'หมายเหตุยาวเกินไป (ไม่เกิน 300 ตัวอักษร)'; end if;
  if v_photo is not null and not (split_part(v_photo, '/', 1) = v_id::text
      and exists (select 1 from storage.objects o where o.bucket_id = 'tk-mail' and o.name = v_photo and o.owner = auth.uid())) then raise exception 'รูปไม่ถูกต้อง'; end if;
  if (select count(*) from public.tk_mail m where m.by_user = auth.uid() and m.created_at > now() - interval '1 day') >= 300 then raise exception 'ลงรายการได้วันละไม่เกิน 300 ชิ้น'; end if;
  insert into public.tk_mail (id, to_user, to_name, carrier, kind, place, photo, note, by_user, by_name)
  values (v_id, v_to, v_name, v_carrier, v_kind, v_place, v_photo, v_note, auth.uid(), private.tk_name());
  if v_to is not null then
    perform private.push_notify(array[v_to], 'มีพัสดุถึงคุณ', 'รับได้ที่' || case v_place when 'guard' then 'ป้อมยาม' else 'ห้องธุรการ' end || ' · กดรับของแล้วเมื่อได้รับ', '#/mail', 'mail-new');
  end if;
  return v_id;
end $$;

-- receive / claim / unclaim: the teacher · assign (confirm a claim or name the recipient) / hand (given to someone) / return (sent back): loggers
create function public.tk_mail_action(p_id uuid, p_action text, p jsonb default '{}') returns text language plpgsql security definer set search_path to '' as $$
declare m public.tk_mail; v_to uuid; v_txt text := nullif(trim(coalesce(p ->> 'text', '')), '');
begin
  if auth.uid() is null then raise exception 'กรุณาเข้าสู่ระบบ' using errcode = '42501'; end if;
  select * into m from public.tk_mail x where x.id = p_id for update;
  if m.id is null then raise exception 'ไม่พบพัสดุนี้'; end if;
  if m.status <> 'waiting' then raise exception 'พัสดุนี้ปิดรายการแล้ว'; end if;
  if char_length(coalesce(v_txt, '')) > 120 then raise exception 'ข้อความยาวเกินไป'; end if;
  if p_action = 'receive' then
    if m.to_user is distinct from auth.uid() or not private.mail_staff() then raise exception 'เฉพาะผู้รับพัสดุชิ้นนี้' using errcode = '42501'; end if;
    update public.tk_mail set status = 'received', done_at = now(), done_by = auth.uid(), done_name = private.tk_name(), updated_at = now() where id = p_id;
  elsif p_action = 'claim' then
    if not private.mail_staff() then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
    if m.to_user is not null then raise exception 'พัสดุนี้มีผู้รับแล้ว'; end if;
    if m.claim_user is not null and m.claim_user <> auth.uid() then raise exception 'มีคนแจ้งว่าเป็นเจ้าของแล้ว รอเจ้าหน้าที่ตรวจสอบ'; end if;
    update public.tk_mail set claim_user = auth.uid(), claim_name = private.tk_name(), claim_at = now(), updated_at = now() where id = p_id;
    perform private.push_notify(private.mail_loggers(), 'มีครูแจ้งว่าเป็นเจ้าของพัสดุ', 'พัสดุไม่ทราบผู้รับ · ตรวจสอบแล้วกดยืนยัน', '#/mail?box=unknown', 'mail-claim');
  elsif p_action = 'unclaim' then
    if m.claim_user is distinct from auth.uid() then raise exception 'ไม่ได้เป็นผู้แจ้ง' using errcode = '42501'; end if;
    update public.tk_mail set claim_user = null, claim_name = null, claim_at = null, updated_at = now() where id = p_id;
  elsif p_action in ('assign', 'hand', 'return') then
    if not private.mail_logger() then raise exception 'เฉพาะผู้ลงรายการพัสดุ' using errcode = '42501'; end if;
    if p_action = 'assign' then
      begin v_to := coalesce(nullif(p ->> 'user', '')::uuid, m.claim_user); exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
      if v_to is null or not private.mail_active_staff(v_to) then raise exception 'เลือกครู / บุคลากรที่เป็นผู้รับ'; end if;
      update public.tk_mail set to_user = v_to, to_name = (select coalesce(nullif(pr.name, ''), pr.email) from public.profiles pr where pr.id = v_to),
        claim_user = null, claim_name = null, claim_at = null, updated_at = now() where id = p_id;
      perform private.push_notify(array[v_to], 'มีพัสดุถึงคุณ', 'รับได้ที่' || case m.place when 'guard' then 'ป้อมยาม' else 'ห้องธุรการ' end || ' · กดรับของแล้วเมื่อได้รับ', '#/mail', 'mail-new');
      perform private.tk_svc_log('mail', 'ระบุผู้รับพัสดุ', m.to_name);
    elsif p_action = 'hand' then
      if v_txt is null then raise exception 'พิมพ์ชื่อผู้มารับ'; end if;
      update public.tk_mail set status = 'handed', receiver = v_txt, done_at = now(), done_by = auth.uid(), done_name = private.tk_name(), updated_at = now() where id = p_id;
      perform private.tk_svc_log('mail', 'ส่งมอบพัสดุ', m.to_name || ' → ' || v_txt);
    else
      if v_txt is null then raise exception 'พิมพ์เหตุผลที่ส่งคืน'; end if;
      update public.tk_mail set status = 'returned', done_note = v_txt, done_at = now(), done_by = auth.uid(), done_name = private.tk_name(), updated_at = now() where id = p_id;
      perform private.tk_svc_log('mail', 'ส่งคืนพัสดุ', m.to_name || ' · ' || v_txt);
    end if;
  else
    raise exception 'คำสั่งไม่ถูกต้อง';
  end if;
  return 'ok';
end $$;

-- every morning 08:00 (Bangkok): one reminder per teacher with parcels waiting more than 3 days, at most once a day
create function private.tk_mail_remind() returns int language plpgsql security definer set search_path to '' as $$
declare r record; v_n int := 0;
begin
  for r in select m.to_user u, count(*) n from public.tk_mail m
            where m.status = 'waiting' and m.to_user is not null and m.created_at < now() - interval '3 days'
              and (m.reminded_at is null or m.reminded_at < now() - interval '20 hours') group by m.to_user loop
    perform private.push_notify(array[r.u], 'มีพัสดุรอคุณรับ', r.n || ' ชิ้น ค้างเกิน 3 วัน · กดรับของแล้วเมื่อได้รับ', '#/mail', 'mail-remind');
    update public.tk_mail set reminded_at = now() where to_user = r.u and status = 'waiting' and created_at < now() - interval '3 days';
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;
select cron.schedule('tk-mail-remind', '0 1 * * *', 'select private.tk_mail_remind()');

-- ---------- files ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('tk-mail', 'tk-mail', false, 5242880, array['image/jpeg']) on conflict (id) do nothing;
create policy "tk mail upload" on storage.objects for insert to authenticated with check (bucket_id = 'tk-mail' and private.mail_upload_ok(name));
create policy "tk mail read" on storage.objects for select to authenticated using (bucket_id = 'tk-mail' and private.mail_file_ok(name));

-- ---------- rights of every function ----------
do $r$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.pronamespace = 'public'::regnamespace pub, p.proname nm from pg_proc p
            where (p.proname like 'cal\_%' or p.proname like 'mail\_%' or p.proname like 'tk\_mail%' or p.proname like 'tk\_event%'
                   or p.proname in ('tk_cal', 'tk_name', 'tk_svc_log'))
              and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.pub or f.nm in ('mail_upload_ok', 'mail_file_ok') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $r$;
