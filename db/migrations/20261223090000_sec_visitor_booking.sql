-- Owner, 23 Dec 2026: "แจ้งเลขทะเบียนมาล่วงหน้า" → "ทำเลย ครูแจ้งได้เลย เผื่อก่อน 30 หลัง 60 นาที".
-- Any staff member books a visitor's plate for a date + time window (up to 30 days ahead, ≤ 12 h). The camera
-- (api_gate_check) opens from 30 min before the start until 60 min after the end, answer VISITOR as for walk-ins;
-- the first "in" read marks arrival and notifies the teacher who booked. The booker or a head may cancel before arrival.
-- Rows live in public.sec_visitors (same RLS: security / executive read all, a teacher reads rows where meet_user = self;
-- a booking always has meet_user = the booker).
-- Rollback: 20261223090000_sec_visitor_booking.rollback.sql

alter table public.sec_visitors
  add column valid_from timestamptz,
  add column booked boolean not null default false,
  add column arrived_at timestamptz,
  add column cancelled_at timestamptz;
update public.sec_visitors set arrived_at = in_at where arrived_at is null;
alter table public.sec_visitors alter column arrived_at set default now();
alter table public.sec_visitors add constraint sec_visitors_window check (valid_from is null or valid_from < valid_until);
create index sec_visitors_booked_by on public.sec_visitors (by_user) where booked;

-- 1. patch the existing functions (checked replace: stops if the text is not found) -------------------------------------
do $$
declare d text; n text;
begin
  -- camera: a booking counts only inside its window; first "in" = arrival (+ notice to the booker)
  select pg_get_functiondef('public.api_gate_check(text,text,text,text,text)'::regprocedure) into d;
  n := replace(d, 'w.out_at is null and w.valid_until > now() and (v_prov',
    'w.out_at is null and w.valid_until > now() and (w.valid_from is null or w.valid_from <= now()) and (v_prov');
  if n = d then raise exception 'patch api_gate_check window failed'; end if;
  d := n;
  n := replace(d, 'if v_allow and s.id is not null and coalesce(p_dir, ''in'') = ''out'' then',
    'if v_allow and s.id is not null and coalesce(p_dir, ''in'') = ''in'' and s.arrived_at is null then
      update public.sec_visitors set arrived_at = now() where id = s.id;
      if s.booked and s.meet_user is not null then
        perform private.sec_notify(array[s.meet_user], ''ผู้มาติดต่อที่คุณนัดมาถึงประตูแล้ว'', ''ทะเบียน '' || s.plate_text || '' · '' || s.visitor_name, ''#/repair/sec/visitors'', ''sec-visitor'');
      end if;
    end if;
    if v_allow and s.id is not null and coalesce(p_dir, ''in'') = ''out'' then');
  if n = d then raise exception 'patch api_gate_check arrival failed'; end if;
  execute n;

  -- offline copy: a booking is "allow" only inside its window
  select pg_get_functiondef('public.api_gate_list(text,timestamptz)'::regprocedure) into d;
  n := replace(d, 'w.out_at is null and w.valid_until > now(), coalesce',
    'w.out_at is null and w.valid_until > now() and (w.valid_from is null or w.valid_from <= now()), coalesce');
  if n = d then raise exception 'patch api_gate_list failed'; end if;
  execute n;

  -- walk-in: a booking for later does not block recording the same plate now
  select pg_get_functiondef('public.sec_visitor_save(jsonb)'::regprocedure) into d;
  n := replace(d, 's.out_at is null and s.valid_until > now())',
    's.out_at is null and s.valid_until > now() and (s.valid_from is null or s.valid_from <= now()))');
  if n = d then raise exception 'patch sec_visitor_save failed'; end if;
  execute n;
end $$;

-- 1b. sec_notify: "u <> auth.uid()" dropped everyone when there is no signed-in user (camera calls run as anon), so the
--     arrival notice never went out. "is distinct from" keeps the old rule for signed-in callers.
create or replace function private.sec_notify(p_users uuid[], p_title text, p_body text, p_url text, p_tag text)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  begin perform private.push_notify(array(select distinct u from unnest(p_users) u where u is not null and u is distinct from auth.uid()),
    'งานรักษาความปลอดภัย: ' || p_title, coalesce(p_body, ''), p_url, p_tag); exception when others then null; end;
end $$;

-- 2. book ----------------------------------------------------------------------------------------------------------------
create or replace function public.sec_visitor_book(p jsonb)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_id uuid := private.as_uuid(p ->> 'id');
  v_plate text := left(trim(coalesce(p ->> 'plate', '')), 20);
  v_norm text := private.sec_plate_norm(p ->> 'plate');
  v_prov text := nullif(trim(coalesce(p ->> 'province', '')), '');
  v_kind text := coalesce(nullif(p ->> 'kind', ''), 'car');
  v_name text := trim(coalesce(p ->> 'name', ''));
  v_phone text := nullif(regexp_replace(coalesce(p ->> 'phone', ''), '[^0-9]', '', 'g'), '');
  v_purpose text := trim(coalesce(p ->> 'purpose', ''));
  v_from timestamptz; v_to timestamptz; v_me text;
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะบุคลากรของโรงเรียน' using errcode = '42501'; end if;
  if v_id is null then raise exception 'ข้อมูลไม่ครบ (id)'; end if;
  if not private.sec_plate_ok(v_norm) then raise exception 'ป้ายทะเบียนไม่ถูกต้อง'; end if;
  if v_kind not in ('car', 'moto') then raise exception 'ประเภทรถไม่ถูกต้อง'; end if;
  if char_length(v_name) not between 2 and 100 then raise exception 'กรอกชื่อผู้มาติดต่อ'; end if;
  if v_phone is not null and v_phone !~ '^0[0-9]{9}$' then raise exception 'เบอร์โทรต้องเป็นตัวเลข 10 หลัก'; end if;
  if char_length(v_purpose) not between 2 and 200 then raise exception 'กรอกเรื่องที่มาติดต่อ'; end if;
  if char_length(coalesce(v_prov, '')) > 40 then raise exception 'ข้อมูลยาวเกินไป'; end if;
  begin v_from := (p ->> 'from')::timestamptz; v_to := (p ->> 'to')::timestamptz;
  exception when others then raise exception 'วันเวลาไม่ถูกต้อง'; end;
  if v_from is null or v_to is null or v_to <= v_from then raise exception 'เวลาสิ้นสุดต้องหลังเวลาเริ่ม'; end if;
  if v_to - v_from > interval '12 hours' then raise exception 'ช่วงเวลานัดยาวได้ไม่เกิน 12 ชั่วโมง'; end if;
  if v_to < now() then raise exception 'เวลานัดผ่านไปแล้ว'; end if;
  if v_from > now() + interval '30 days' then raise exception 'แจ้งล่วงหน้าได้ไม่เกิน 30 วัน'; end if;
  if exists (select 1 from public.sec_vehicles v where v.plate_norm = v_norm and v.status = 'active' and (v_prov is null or v.province = v_prov)) then
    raise exception 'ทะเบียนนี้เป็นรถที่ลงทะเบียนแล้ว ไม้กั้นเปิดให้อยู่แล้ว';
  end if;
  if exists (select 1 from public.sec_visitors s where s.plate_norm = v_norm and s.out_at is null
      and tstzrange(coalesce(s.valid_from, s.in_at), s.valid_until) && tstzrange(v_from - interval '30 minutes', v_to + interval '60 minutes')) then
    raise exception 'ทะเบียนนี้มีนัดหรือบันทึกผู้มาติดต่อในช่วงเวลานี้อยู่แล้ว';
  end if;
  if (select count(*) from public.sec_visitors s where s.booked and s.by_user = auth.uid() and s.created_at > now() - interval '1 day') >= 20 then
    raise exception 'แจ้งล่วงหน้าวันนี้ครบ 20 รายการแล้ว';
  end if;
  select pr.name into v_me from public.profiles pr where pr.id = auth.uid();
  insert into public.sec_visitors (id, plate_text, plate_norm, province, kind, visitor_name, phone, meet_user, meet_name, purpose,
      in_at, valid_from, valid_until, booked, arrived_at, by_user, by_name)
  values (v_id, v_plate, v_norm, v_prov, v_kind, v_name, v_phone, auth.uid(), left(v_me, 100), v_purpose,
      v_from - interval '30 minutes', v_from - interval '30 minutes', v_to + interval '60 minutes', true, null, auth.uid(), private.sec_actor());
  return v_id;
end $$;

-- 3. cancel (booker or head, before arrival) -------------------------------------------------------------------------------
create or replace function public.sec_visitor_cancel(p_id uuid)
returns text
language plpgsql security definer set search_path = ''
as $$
declare s public.sec_visitors;
begin
  if not coalesce(private.is_staff(), false) and not private.sec_guard() then raise exception 'ไม่มีสิทธิ์' using errcode = '42501'; end if;
  select * into s from public.sec_visitors v where v.id = p_id for update;
  if not found or not s.booked then raise exception 'ไม่พบนัด'; end if;
  if s.by_user is distinct from auth.uid() and not private.sec_head() then raise exception 'ยกเลิกได้เฉพาะผู้แจ้งนัดหรือหัวหน้างาน' using errcode = '42501'; end if;
  if s.out_at is not null then return 'done'; end if;
  if s.arrived_at is not null then raise exception 'ผู้มาติดต่อมาถึงแล้ว ยกเลิกไม่ได้'; end if;
  update public.sec_visitors set cancelled_at = now(), out_at = now(), out_by_name = 'ยกเลิกนัด · ' || coalesce(private.sec_actor(), '') where id = p_id;
  return 'ok';
end $$;

revoke all on function public.sec_visitor_book(jsonb), public.sec_visitor_cancel(uuid) from public, anon, authenticated;
grant execute on function public.sec_visitor_book(jsonb), public.sec_visitor_cancel(uuid) to authenticated;
