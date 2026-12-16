-- งานรักษาความปลอดภัย · แผนเผชิญเหตุ (ไฟไหม้ / บุคคลอันตราย) (16 Dec 2026, plan task 5)
-- report → declare (head / admin / executive) → red banner (Realtime + 60 s fallback) → teachers check in → command board → end

create table public.sec_incidents (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('fire', 'intruder', 'other')),
  drill boolean not null default false,
  status text not null default 'reported' check (status in ('reported', 'declared', 'ended', 'dismissed')),
  place text not null check (char_length(place) between 1 and 150),
  note text check (char_length(note) <= 500),
  reported_by uuid, reported_name text, reported_at timestamptz not null default now(),
  declared_by uuid, declared_name text, declared_at timestamptz,
  ended_by uuid, ended_name text, ended_at timestamptz, end_note text check (char_length(end_note) <= 500),
  instructions text, assembly text,
  log jsonb not null default '[]',
  updated_at timestamptz not null default now());
create unique index sec_incidents_one_live on public.sec_incidents ((true)) where status = 'declared';
create index sec_incidents_at on public.sec_incidents (reported_at);
create index sec_incidents_by on public.sec_incidents (reported_by);

create table public.sec_checkins (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid not null references public.sec_incidents(id) on delete cascade,
  user_id uuid not null, user_name text,
  place text not null check (char_length(place) between 1 and 100),
  grade int check (grade between 1 and 6), room int check (room between 1 and 99),
  students int check (students between 0 and 200),
  state text not null check (state in ('safe', 'evacuated', 'help')),
  note text check (char_length(note) <= 300),
  at timestamptz not null default now(),
  unique (incident_id, user_id, place));
create index sec_checkins_user on public.sec_checkins (user_id);

do $g$ declare t text; begin
  foreach t in array array['sec_incidents', 'sec_checkins'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create trigger zz_readonly_guard before insert or update or delete on public.%I for each statement execute function private.readonly_guard()', t);
  end loop;
end $g$;
create trigger tk_touch before update on public.sec_incidents for each row execute function private.tk_touch();

-- who may declare / end: security head, security / TK-ONE admin, executive
create or replace function private.sec_commander() returns boolean language sql stable security definer set search_path to '' as $$
  select private.sec_head() or coalesce(private.my_role() = 'executive', false) $$;
revoke all on function private.sec_commander() from public, anon;
grant execute on function private.sec_commander() to authenticated;
-- every staff member + guard tablets (no parents, pending, gate TV)
create or replace function private.sec_everyone() returns uuid[] language sql stable security definer set search_path to '' as $$
  select array(select p.id from public.profiles p where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')
    union select r.user_id from public.sec_roles r where r.role = 'guard') $$;
create or replace function private.sec_alert_people() returns uuid[] language sql stable security definer set search_path to '' as $$
  select private.sec_people('head') || private.sec_people('admin') || private.sec_people('guard')
    || array(select p.id from public.profiles p where p.role = 'executive') $$;
revoke all on function private.sec_everyone(), private.sec_alert_people() from public, anon, authenticated;

-- executives may write these two tables (the RPCs still check every step)
do $p$ declare v_def text; begin
  v_def := pg_get_functiondef('private.readonly_guard()'::regprocedure);
  if position('or (tg_table_name = ''registry_history'' and tg_op = ''INSERT'')' in v_def) = 0 then raise exception 'readonly_guard changed: patch by hand'; end if;
  execute replace(v_def, 'or (tg_table_name = ''registry_history'' and tg_op = ''INSERT'')',
    'or (tg_table_name = ''registry_history'' and tg_op = ''INSERT'')
              or (tg_table_name in (''sec_incidents'', ''sec_checkins''))');
end $p$;

create policy "incident readers" on public.sec_incidents for select to authenticated using (
  (status in ('declared', 'ended') and ((select private.is_staff()) or (select private.sec_guard())))
  or reported_by = (select auth.uid()) or (select private.sec_commander()) or (select private.sec_guard()));
create policy "checkin readers" on public.sec_checkins for select to authenticated using (
  user_id = (select auth.uid()) or (select private.sec_commander()) or (select private.sec_guard()));

-- ---------- helpers: where is this teacher teaching now ----------
create or replace function private.sec_slots_now() returns table (grade int, room int, place text, subject text, teacher text)
language sql stable security definer set search_path to '' as $$
  with t as (select (now() at time zone 'Asia/Bangkok') as n), s as (select a.year, a.term from public.app_settings a order by a.id limit 1)
  select x.grade, x.room, x.place, x.subject, x.teacher from public.tt_slots x, s, t, public.tt_periods pe
  where x.year = s.year and x.term = s.term and pe.year = s.year and pe.term = s.term and pe.period = x.period
    and x.day = extract(isodow from t.n)::int and x.kind = 'class' and t.n::time >= pe.starts and t.n::time < pe.ends $$;
revoke all on function private.sec_slots_now() from public, anon, authenticated;

create or replace function public.sec_my_place() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_key text; r record;
begin
  if not private.is_staff() then return null; end if;
  select private.repair_name_key(p.name) into v_key from public.profiles p where p.id = auth.uid();
  select s.grade, s.room, s.place, s.subject into r from private.sec_slots_now() s where private.repair_name_key(s.teacher) = v_key and v_key <> '' limit 1;
  if found then
    return jsonb_build_object('place', coalesce(nullif(r.place, ''), 'ม.' || r.grade || '/' || r.room), 'grade', r.grade, 'room', r.room, 'from', 'timetable',
      'students', (select count(*) from public.students st where st.grade = r.grade and st.room = r.room and st.status = 'studying'));
  end if;
  select tr.grade, tr.room into r from public.teacher_rooms tr where tr.user_id = auth.uid() order by tr.grade, tr.room limit 1;
  if found then
    return jsonb_build_object('place', 'ม.' || r.grade || '/' || r.room, 'grade', r.grade, 'room', r.room, 'from', 'homeroom',
      'students', (select count(*) from public.students st where st.grade = r.grade and st.room = r.room and st.status = 'studying'));
  end if;
  return jsonb_build_object('place', null);
end $$;

-- ---------- steps ----------
create or replace function private.sec_declare_now(p_id uuid) returns void language plpgsql security definer set search_path to '' as $$
declare x public.sec_incidents; v_sos jsonb;
begin
  select * into x from public.sec_incidents i where i.id = p_id for update;
  if x.status <> 'reported' then raise exception 'เหตุนี้ไม่ได้รอประกาศ'; end if;
  if exists (select 1 from public.sec_incidents i where i.status = 'declared') then raise exception 'มีเหตุที่ประกาศอยู่แล้ว ยุติเหตุเดิมก่อน'; end if;
  select s.value into v_sos from public.sec_settings s where s.key = 'sos';
  update public.sec_incidents set status = 'declared', declared_by = auth.uid(), declared_name = private.sec_actor(), declared_at = now(),
    instructions = v_sos ->> x.kind, assembly = v_sos ->> 'assembly',
    log = log || jsonb_build_object('at', now(), 'action', 'declare', 'by', private.sec_actor())
  where id = p_id;
  perform private.sec_notify(private.sec_everyone(),
    case when x.drill then 'ซ้อม: ' else '🔴 ' end || case x.kind when 'fire' then 'เหตุไฟไหม้' when 'intruder' then 'เหตุบุคคลอันตราย' else 'เหตุฉุกเฉิน' end || ' — ' || x.place,
    coalesce(v_sos ->> x.kind, '') , '#/repair/sec/i/' || p_id, 'sec-declared');
end $$;
revoke all on function private.sec_declare_now(uuid) from public, anon, authenticated;

create or replace function public.sec_incident_report(p jsonb) returns uuid language plpgsql security definer set search_path to '' as $$
declare v_id uuid; v_kind text := p ->> 'kind'; v_place text := nullif(trim(coalesce(p ->> 'place', '')), ''); v_note text := nullif(trim(coalesce(p ->> 'note', '')), '');
  v_drill boolean := coalesce((p ->> 'drill')::boolean, false); v_now boolean := coalesce((p ->> 'declare')::boolean, false);
begin
  if not (private.is_staff() or private.sec_guard()) then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  if v_kind not in ('fire', 'intruder', 'other') then raise exception 'เลือกประเภทเหตุ'; end if;
  if char_length(coalesce(v_place, '')) not between 1 and 150 then raise exception 'ระบุสถานที่เกิดเหตุ'; end if;
  if char_length(coalesce(v_note, '')) > 500 then raise exception 'หมายเหตุยาวเกินไป'; end if;
  if (v_drill or v_now) and not private.sec_commander() then raise exception 'ประกาศเหตุ / เปิดการซ้อมได้เฉพาะหัวหน้างานความปลอดภัย ผู้ดูแล และผู้บริหาร' using errcode = '42501'; end if;
  if (select count(*) from public.sec_incidents i where i.reported_by = auth.uid() and i.reported_at > now() - interval '1 hour') >= 3 then
    raise exception 'แจ้งเหตุได้ไม่เกิน 3 ครั้งต่อชั่วโมง ติดต่อป้อมยามโดยตรง'; end if;
  insert into public.sec_incidents (kind, drill, place, note, reported_by, reported_name, log)
  values (v_kind, v_drill, v_place, v_note, auth.uid(), private.sec_actor(), jsonb_build_array(jsonb_build_object('at', now(), 'action', 'report', 'by', private.sec_actor())))
  returning id into v_id;
  if v_now then
    perform private.sec_declare_now(v_id);
  else
    perform private.sec_notify(private.sec_alert_people(), 'มีการแจ้งเหตุ รอประกาศ: ' || case v_kind when 'fire' then 'ไฟไหม้' when 'intruder' then 'บุคคลอันตราย' else 'เหตุอื่น' end,
      v_place || coalesce(' · ' || v_note, ''), '#/repair/sec/i/' || v_id, 'sec-alert');
  end if;
  return v_id;
end $$;

create or replace function public.sec_incident_declare(p_id uuid) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.sec_commander() then raise exception 'เฉพาะหัวหน้างานความปลอดภัย ผู้ดูแล และผู้บริหาร' using errcode = '42501'; end if;
  perform private.sec_declare_now(p_id);
  return 'ok';
end $$;

create or replace function public.sec_incident_dismiss(p_id uuid, p_note text) returns text language plpgsql security definer set search_path to '' as $$
declare x public.sec_incidents; v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not private.sec_commander() then raise exception 'เฉพาะหัวหน้างานความปลอดภัย ผู้ดูแล และผู้บริหาร' using errcode = '42501'; end if;
  if char_length(coalesce(v_note, '')) not between 3 and 500 then raise exception 'ระบุเหตุผล'; end if;
  select * into x from public.sec_incidents i where i.id = p_id for update;
  if not found or x.status <> 'reported' then raise exception 'เหตุนี้ไม่ได้รอประกาศ'; end if;
  update public.sec_incidents set status = 'dismissed', ended_by = auth.uid(), ended_name = private.sec_actor(), ended_at = now(), end_note = v_note,
    log = log || jsonb_build_object('at', now(), 'action', 'dismiss', 'by', private.sec_actor(), 'note', v_note) where id = p_id;
  perform private.sec_notify(array[x.reported_by], 'ไม่ประกาศเหตุที่แจ้ง', v_note, '#/repair/sec/i/' || p_id, 'sec-dismissed');
  return 'ok';
end $$;

create or replace function public.sec_incident_end(p_id uuid, p_note text default null) returns text language plpgsql security definer set search_path to '' as $$
declare x public.sec_incidents; v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not private.sec_commander() then raise exception 'เฉพาะหัวหน้างานความปลอดภัย ผู้ดูแล และผู้บริหาร' using errcode = '42501'; end if;
  if char_length(coalesce(v_note, '')) > 500 then raise exception 'ข้อความยาวเกินไป'; end if;
  select * into x from public.sec_incidents i where i.id = p_id for update;
  if not found or x.status <> 'declared' then raise exception 'เหตุนี้ไม่ได้ประกาศอยู่'; end if;
  update public.sec_incidents set status = 'ended', ended_by = auth.uid(), ended_name = private.sec_actor(), ended_at = now(), end_note = v_note,
    log = log || jsonb_build_object('at', now(), 'action', 'end', 'by', private.sec_actor(), 'note', v_note) where id = p_id;
  perform private.sec_notify(private.sec_everyone(), case when x.drill then 'จบการซ้อม' else 'ยุติเหตุแล้ว' end || ' — ' || x.place,
    coalesce(v_note, 'กลับสู่การเรียนการสอนตามปกติ'), '#/repair/sec/i/' || p_id, 'sec-ended');
  return 'ok';
end $$;

create or replace function public.sec_checkin(p jsonb) returns text language plpgsql security definer set search_path to '' as $$
declare x public.sec_incidents; v_place text := nullif(trim(coalesce(p ->> 'place', '')), ''); v_state text := p ->> 'state';
  v_note text := nullif(trim(coalesce(p ->> 'note', '')), ''); v_students int; v_grade int; v_room int;
begin
  if not (private.is_staff() or private.sec_guard()) then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  select * into x from public.sec_incidents i where i.id = private.as_uuid(p ->> 'incident');
  if not found or x.status <> 'declared' then raise exception 'ไม่มีเหตุที่ประกาศอยู่'; end if;
  if v_state not in ('safe', 'evacuated', 'help') then raise exception 'เลือกสถานะ'; end if;
  if char_length(coalesce(v_place, '')) not between 1 and 100 then raise exception 'ระบุห้อง / สถานที่'; end if;
  if char_length(coalesce(v_note, '')) > 300 then raise exception 'หมายเหตุยาวเกินไป'; end if;
  begin
    v_students := nullif(p ->> 'students', '')::int; v_grade := nullif(p ->> 'grade', '')::int; v_room := nullif(p ->> 'room', '')::int;
  exception when others then raise exception 'ตัวเลขไม่ถูกต้อง'; end;
  if v_students is not null and v_students not between 0 and 200 then raise exception 'จำนวนนักเรียน 0–200'; end if;
  if v_grade is not null and (v_grade not between 1 and 6 or v_room is null or v_room not between 1 and 99) then v_grade := null; v_room := null; end if;
  if (select count(*) from public.sec_checkins c where c.incident_id = x.id and c.user_id = auth.uid()) >= 20
     and not exists (select 1 from public.sec_checkins c where c.incident_id = x.id and c.user_id = auth.uid() and c.place = v_place) then
    raise exception 'รายงานได้ไม่เกิน 20 สถานที่'; end if;
  insert into public.sec_checkins (incident_id, user_id, user_name, place, grade, room, students, state, note)
  values (x.id, auth.uid(), private.sec_actor(), v_place, v_grade, v_room, v_students, v_state, v_note)
  on conflict (incident_id, user_id, place) do update set grade = excluded.grade, room = excluded.room, students = excluded.students,
    state = excluded.state, note = excluded.note, at = now();
  if v_state = 'help' then
    perform private.sec_notify(private.sec_alert_people(), '🆘 ขอความช่วยเหลือ — ' || v_place,
      coalesce(v_students::text || ' คน · ', '') || coalesce(v_note, ''), '#/repair/sec/i/' || x.id, 'sec-help');
  end if;
  return 'ok';
end $$;

-- banner data for every open page (TK-ONE + gate TV); null when nothing is declared
create or replace function public.sec_active() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare x public.sec_incidents; v_waiting int := 0;
begin
  if not (private.is_staff() or private.sec_guard() or coalesce(private.my_role() = 'security', false)) then return null; end if;
  if private.sec_commander() then select count(*) into v_waiting from public.sec_incidents i where i.status = 'reported'; end if;
  select * into x from public.sec_incidents i where i.status = 'declared' limit 1;
  if not found then return case when v_waiting > 0 then jsonb_build_object('waiting', v_waiting) end; end if;
  return jsonb_build_object('id', x.id, 'kind', x.kind, 'drill', x.drill, 'place', x.place, 'declared_at', x.declared_at,
    'instructions', x.instructions, 'assembly', x.assembly, 'waiting', v_waiting,
    'mine', (select jsonb_agg(jsonb_build_object('place', c.place, 'state', c.state, 'at', c.at)) from public.sec_checkins c where c.incident_id = x.id and c.user_id = auth.uid()));
end $$;

-- command board
create or replace function public.sec_incident_board(p_id uuid) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare x public.sec_incidents; v_live boolean;
begin
  if not (private.sec_commander() or private.sec_guard()) then raise exception 'เฉพาะศูนย์สั่งการ' using errcode = '42501'; end if;
  select * into x from public.sec_incidents i where i.id = p_id;
  if not found then raise exception 'ไม่พบเหตุ'; end if;
  v_live := x.status = 'declared';
  return jsonb_build_object(
    'checkins', coalesce((select jsonb_agg(jsonb_build_object('user_name', c.user_name, 'place', c.place, 'grade', c.grade, 'room', c.room,
        'students', c.students, 'state', c.state, 'note', c.note, 'at', c.at) order by (c.state = 'help') desc, c.at desc)
      from public.sec_checkins c where c.incident_id = p_id), '[]'),
    'missing', case when v_live then coalesce((select jsonb_agg(jsonb_build_object('grade', s.grade, 'room', s.room, 'place', s.place, 'subject', s.subject, 'teacher', s.teacher)
        order by s.grade, s.room)
      from (select distinct on (s.grade, s.room) s.* from private.sec_slots_now() s order by s.grade, s.room) s
      where not exists (select 1 from public.sec_checkins c where c.incident_id = p_id
        and ((c.grade = s.grade and c.room = s.room) or (nullif(s.place, '') is not null and c.place = s.place)))), '[]') end);
end $$;

do $g$ declare f text; begin
  foreach f in array array['public.sec_my_place()', 'public.sec_incident_report(jsonb)', 'public.sec_incident_declare(uuid)', 'public.sec_incident_dismiss(uuid,text)',
    'public.sec_incident_end(uuid,text)', 'public.sec_checkin(jsonb)', 'public.sec_active()', 'public.sec_incident_board(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

alter publication supabase_realtime add table public.sec_incidents, public.sec_checkins;
