-- Round 25a (16 Dec 2026, owner): vehicle request needs ตามบันทึกข้อความ / เขต-อำเภอ / จังหวัด; everyone sees who goes where;
-- meeting rooms get a minimum and maximum number of people (over max = refused, under min = note only).
-- Functions are patched from their live definition with checked replace(): a missing pattern stops the migration.

do $mig$
declare d text; n text;
begin
  -- 1. veh_action submit: three more required fields
  d := pg_get_functiondef('public.veh_action(uuid,text,jsonb)'::regprocedure);
  n := replace(d, 'or x.phone is null' || chr(10), 'or x.phone is null' || chr(10) || '      or nullif(trim(coalesce(x.memo_ref, '''')), '''') is null or nullif(trim(coalesce(x.district, '''')), '''') is null or nullif(trim(coalesce(x.province, '''')), '''') is null' || chr(10));
  n := replace(n, 'หัวหน้า ตำแหน่ง ฝ่าย เบอร์โทร)', 'หัวหน้า ตำแหน่ง ฝ่าย เบอร์โทร ตามบันทึกข้อความ เขต/อำเภอ จังหวัด)');
  if n = d or position('x.memo_ref' in n) = 0 or position('ตามบันทึกข้อความ เขต/อำเภอ จังหวัด)' in n) = 0 then raise exception 'veh_action submit pattern not found'; end if;
  execute n;

  -- 2. rooms: minimum people
  alter table public.svc_rooms add column if not exists cap_min int;
  alter table public.svc_rooms drop constraint if exists svc_rooms_cap_min_ok;
  alter table public.svc_rooms add constraint svc_rooms_cap_min_ok check (cap_min is null or (cap_min >= 0 and (capacity is null or cap_min <= capacity)));
  update public.svc_rooms set cap_min = 1000, capacity = 4500 where code = 'DOME';
  update public.svc_rooms set cap_min = 200, capacity = 500 where code = 'HALL';
  update public.svc_rooms set cap_min = 100, capacity = 200 where code = 'PETCH';
  update public.svc_rooms set cap_min = 20, capacity = 40 where code = 'KAEW';

  -- svc_admin_room stores cap_min (insert + update)
  d := pg_get_functiondef('public.svc_admin_room(jsonb)'::regprocedure);
  n := replace(d, 'insert into public.svc_rooms (code, name, building, capacity,', 'insert into public.svc_rooms (code, name, building, capacity, cap_min,');
  n := replace(n, 'nullif(trim(p ->> ''building''), ''''), nullif(p ->> ''capacity'', '''')::int, coalesce(',
                  'nullif(trim(p ->> ''building''), ''''), nullif(p ->> ''capacity'', '''')::int, nullif(p ->> ''cap_min'', '''')::int, coalesce(');
  n := replace(n, 'capacity = nullif(p ->> ''capacity'', '''')::int,', 'capacity = nullif(p ->> ''capacity'', '''')::int, cap_min = nullif(p ->> ''cap_min'', '''')::int,');
  if n = d or (length(n) - length(replace(n, 'cap_min', ''))) / 7 <> 4 then raise exception 'svc_admin_room pattern not found'; end if;
  execute n;

  -- svc_save: over the room's maximum = refused
  d := pg_get_functiondef('public.svc_save(jsonb)'::regprocedure);
  n := replace(d, 'then raise exception ''ห้องนี้ไม่เปิดให้จอง''; end if;',
    'then raise exception ''ห้องนี้ไม่เปิดให้จอง''; end if;' || chr(10) ||
    '  if v_room is not null and v_att is not null and exists (select 1 from public.svc_rooms r where r.id = v_room and r.capacity is not null and v_att > r.capacity) then' || chr(10) ||
    '    raise exception ''จำนวนผู้เข้าร่วมเกินที่ห้องรองรับ (สูงสุด % คน) เลือกห้องที่ใหญ่กว่า'', (select r.capacity from public.svc_rooms r where r.id = v_room); end if;');
  if n = d then raise exception 'svc_save pattern not found'; end if;
  execute n;

  -- svc_run_checks: under the minimum = a note (not blocking)
  d := pg_get_functiondef('private.svc_run_checks(uuid)'::regprocedure);
  n := replace(d, 'format(''%s ≥ %s คน'', rm.capacity, b.attendees)',
    'case when rm.cap_min is not null and b.attendees < rm.cap_min then format(''ผู้เข้าร่วม %s คน น้อยกว่าขั้นต่ำของห้อง %s คน (จองได้)'', b.attendees, rm.cap_min) else format(''รองรับ %s–%s คน · ผู้เข้าร่วม %s คน'', coalesce(rm.cap_min, 1), rm.capacity, b.attendees) end');
  if n = d then raise exception 'svc_run_checks pattern not found'; end if;
  execute n;
end $mig$;

-- 3. veh_calendar: who (requester name) + district / province for everyone (no phone, purpose, people names, files)
drop function if exists public.veh_calendar(date, date);
create function public.veh_calendar(p_from date, p_to date)
 returns table(id uuid, vehicle_id uuid, starts_at timestamptz, ends_at timestamptz, destination text, status text, mode text, share_of uuid, people integer,
   mine boolean, submitted_at timestamptz, requester_name text, district text, province text)
 language plpgsql stable security definer set search_path to ''
as $function$
begin
  if not coalesce(private.is_staff(), false) then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 62 then raise exception 'ช่วงวันที่ไม่ถูกต้อง (ไม่เกิน 62 วัน)'; end if;
  return query select r.id, r.vehicle_id, r.starts_at, r.ends_at, left(r.destination, 60), r.status, r.mode, r.share_of, coalesce(r.staff_n, 0) + coalesce(r.student_n, 0),
      r.requester_id = auth.uid(), r.submitted_at, left(r.requester_name, 80), left(r.district, 60), left(r.province, 60)
    from public.veh_requests r
    where r.status in ('pending_head', 'pending_officer', 'pending_deputy', 'pending_director', 'approved', 'returned', 'done')
      and tstzrange(r.starts_at, r.ends_at) && tstzrange((p_from::timestamp) at time zone 'Asia/Bangkok', ((p_to + 1)::timestamp) at time zone 'Asia/Bangkok', '[)')
    order by r.starts_at, r.submitted_at;
end $function$;
revoke all on function public.veh_calendar(date, date) from public, anon;
grant execute on function public.veh_calendar(date, date) to authenticated;
