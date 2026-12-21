-- Owner, 21 Dec 2026: "รถที่ไม่ได้ลงทะเบียน มาติดต่อราชการไม่ได้แจ้งล่วงหน้า สามารถลงทะเบียนได้ หรือบันทึกเข้าออกได้"
--   + "ทำสติกเกอร์ออนไลน์ หรือโค้ด ใช้เมื่อไม้กั้นชำรุด" + "ดำเนินการตามข้อเสนอ".
-- 1. public.sec_visitors: a guard (or head) records a walk-in visitor; the plate may pass the camera until valid_until
--    (default 17:00 the same day, set by the page), once out it is closed. The teacher being met gets a notice.
-- 2. api_gate_check: a plate not in sec_vehicles but with a live visitor row → allow, reason VISITOR (auto_open still applies);
--    dir out closes the visit. api_gate_list adds live visitor rows and a new column "until" (null for registered cars).
-- 3. sec_gate_broken(code, note): a guard or head switches the online pass on at once (closure now → 23:59 today Bangkok),
--    same effect as sec_gate_close (new pass codes, owners notified) + heads notified. sec_gate_open may now be called by guards too.
-- Rollback: 20261221090000_sec_visitors_broken_gate.rollback.sql

-- 1. table ---------------------------------------------------------------------------------------------------------
create table public.sec_visitors (
  id uuid primary key default gen_random_uuid(),
  plate_text text not null check (char_length(plate_text) between 2 and 20),
  plate_norm text not null,
  province text check (province is null or char_length(province) <= 40),
  kind text not null default 'car' check (kind in ('car', 'moto')),
  visitor_name text not null check (char_length(visitor_name) between 2 and 100),
  phone text check (phone is null or phone ~ '^0[0-9]{9}$'),
  meet_user uuid references public.profiles(id) on delete set null,
  meet_name text check (meet_name is null or char_length(meet_name) <= 100),
  purpose text not null check (char_length(purpose) between 2 and 200),
  photo text check (photo is null or photo ~ ('^' || id::text || '/visit-[0-9a-z-]+\.jpg$')),
  gate text check (gate is null or char_length(gate) <= 20),
  in_at timestamptz not null default now(),
  valid_until timestamptz not null,
  out_at timestamptz,
  out_by_name text,
  by_user uuid,
  by_name text,
  created_at timestamptz not null default now()
);
create index sec_visitors_live on public.sec_visitors (plate_norm) where out_at is null;
create index sec_visitors_in_at on public.sec_visitors (in_at);
create index sec_visitors_meet on public.sec_visitors (meet_user) where meet_user is not null;
alter table public.sec_visitors enable row level security;
revoke all on public.sec_visitors from anon, authenticated;
grant select on public.sec_visitors to authenticated;
create policy "security or the met teacher reads visitors" on public.sec_visitors for select to authenticated
  using ((select private.sec_reads_all()) or meet_user = (select auth.uid()));
create trigger zz_readonly_guard before insert or update or delete on public.sec_visitors for each statement execute function private.readonly_guard();

-- 2. who may record --------------------------------------------------------------------------------------------------
-- staff list for the "มาพบ" picker (guards are role security, so they cannot read profiles)
create or replace function public.sec_meet_find(p_q text)
returns table (id uuid, name text)
language plpgsql stable security definer set search_path = ''
as $$
declare v_q text := trim(coalesce(p_q, ''));
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  if char_length(v_q) < 2 then return; end if;
  return query select p.id, p.name from public.profiles p
    where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')
      and p.name ilike '%' || replace(replace(v_q, '%', ''), '_', '') || '%'
    order by p.name limit 10;
end $$;

create or replace function public.sec_visitor_save(p jsonb)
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
  v_meet uuid := private.as_uuid(p ->> 'meet_user');
  v_meet_name text := nullif(trim(coalesce(p ->> 'meet_name', '')), '');
  v_purpose text := trim(coalesce(p ->> 'purpose', ''));
  v_photo text := nullif(p ->> 'photo', '');
  v_until timestamptz;
  v_gate text := nullif(left(coalesce(p ->> 'gate', ''), 20), '');
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  if v_id is null then raise exception 'ข้อมูลไม่ครบ (id)'; end if;
  if not private.sec_plate_ok(v_norm) then raise exception 'ป้ายทะเบียนไม่ถูกต้อง'; end if;
  if v_kind not in ('car', 'moto') then raise exception 'ประเภทรถไม่ถูกต้อง'; end if;
  if char_length(v_name) not between 2 and 100 then raise exception 'กรอกชื่อผู้มาติดต่อ'; end if;
  if v_phone is not null and v_phone !~ '^0[0-9]{9}$' then raise exception 'เบอร์โทรต้องเป็นตัวเลข 10 หลัก'; end if;
  if char_length(v_purpose) not between 2 and 200 then raise exception 'กรอกเรื่องที่มาติดต่อ'; end if;
  if char_length(coalesce(v_prov, '')) > 40 or char_length(coalesce(v_meet_name, '')) > 100 then raise exception 'ข้อมูลยาวเกินไป'; end if;
  begin v_until := (p ->> 'until')::timestamptz; exception when others then raise exception 'เวลาสิ้นสุดไม่ถูกต้อง'; end;
  if v_until is null or v_until < now() + interval '10 minutes' or v_until > now() + interval '24 hours' then
    raise exception 'เวลาที่อนุญาตต้องอยู่ระหว่าง 10 นาที ถึง 24 ชั่วโมงจากนี้';
  end if;
  if v_meet is not null then
    select p2.name into v_meet_name from public.profiles p2 where p2.id = v_meet
      and p2.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive');
    if not found then raise exception 'ไม่พบบุคลากรที่มาพบ'; end if;
  end if;
  if v_photo is not null and not exists (select 1 from storage.objects o where o.bucket_id = 'sec-files' and o.name = v_photo
      and o.owner = auth.uid() and split_part(v_photo, '/', 1) = v_id::text and v_photo ~ '^[0-9a-f-]{36}/visit-[0-9a-z-]+\.jpg$') then
    raise exception 'ไม่พบรูปที่ถ่าย ลองถ่ายใหม่';
  end if;
  if exists (select 1 from public.sec_vehicles v where v.plate_norm = v_norm and v.status = 'active' and (v_prov is null or v.province = v_prov)) then
    raise exception 'ทะเบียนนี้เป็นรถที่ลงทะเบียนแล้ว ไม่ต้องบันทึกเป็นผู้มาติดต่อ';
  end if;
  if exists (select 1 from public.sec_visitors s where s.plate_norm = v_norm and s.out_at is null and s.valid_until > now()) then
    raise exception 'ทะเบียนนี้บันทึกเป็นผู้มาติดต่ออยู่แล้ว (ยังไม่ออก)';
  end if;
  if (select count(*) from public.sec_visitors s where s.by_user = auth.uid() and s.created_at > now() - interval '1 day') >= 300 then
    raise exception 'บันทึกวันนี้ครบ 300 รายการแล้ว';
  end if;
  insert into public.sec_visitors (id, plate_text, plate_norm, province, kind, visitor_name, phone, meet_user, meet_name, purpose, photo, gate, valid_until, by_user, by_name)
  values (v_id, v_plate, v_norm, v_prov, v_kind, v_name, v_phone, v_meet, v_meet_name, v_purpose, v_photo, v_gate, v_until, auth.uid(), private.sec_actor());
  insert into public.sec_gate_events (gate, dir, plate_norm, province, result, reason, source, by_user, by_name)
  values (v_gate, 'in', v_norm, v_prov, 'allow', 'VISITOR', 'guard', auth.uid(), private.sec_actor());
  if v_meet is not null then
    perform private.sec_notify(array[v_meet], 'มีผู้มาติดต่อคุณที่ประตู', 'ผู้มาติดต่อ: ' || v_name, '#/repair/sec/visitors', 'sec-visitor');
  end if;
  return v_id;
end $$;

create or replace function public.sec_visitor_out(p_id uuid, p_gate text default null)
returns text
language plpgsql security definer set search_path = ''
as $$
declare s public.sec_visitors;
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  select * into s from public.sec_visitors v where v.id = p_id for update;
  if not found then raise exception 'ไม่พบรายการ'; end if;
  if s.out_at is not null then return 'done'; end if;
  update public.sec_visitors set out_at = now(), out_by_name = private.sec_actor() where id = p_id;
  insert into public.sec_gate_events (gate, dir, plate_norm, province, result, reason, source, by_user, by_name)
  values (left(p_gate, 20), 'out', s.plate_norm, s.province, 'allow', 'VISITOR', 'guard', auth.uid(), private.sec_actor());
  return 'ok';
end $$;

-- 3. camera API -------------------------------------------------------------------------------------------------------
create or replace function public.api_gate_check(p_key text, p_plate text, p_province text DEFAULT NULL::text, p_gate text DEFAULT NULL::text, p_dir text DEFAULT 'in'::text)
 returns jsonb
 language plpgsql security definer set search_path = ''
as $function$
declare v_client uuid; v_norm text := private.sec_plate_norm(p_plate); v_prov text := nullif(trim(coalesce(p_province, '')), '');
  x public.sec_vehicles; s public.sec_visitors; v_allow boolean := false; v_reason text; v_auto boolean;
begin
  v_client := integration.check_key(p_key, 'gate:check');
  if coalesce(p_dir, 'in') not in ('in', 'out') then raise exception 'p_dir must be in or out' using errcode = '22023'; end if;
  if not private.sec_plate_ok(v_norm) then
    v_reason := 'BAD_PLATE';
  else
    select * into x from public.sec_vehicles v
      where v.plate_norm = v_norm and v.status not in ('rejected', 'retired') and (v_prov is null or v.province = v_prov)
      order by (v.status = 'active') desc, v.updated_at desc limit 1;
    v_reason := case when x.id is null then 'NOT_FOUND' when x.status = 'active' then 'OK' when x.status = 'suspended' then 'SUSPENDED' else 'PENDING' end;
    if v_reason = 'NOT_FOUND' then
      select * into s from public.sec_visitors w
        where w.plate_norm = v_norm and w.out_at is null and w.valid_until > now() and (v_prov is null or w.province is null or w.province = v_prov)
        order by w.in_at desc limit 1;
      if s.id is not null then v_reason := 'VISITOR'; end if;
    end if;
    v_allow := v_reason in ('OK', 'VISITOR');
    select coalesce((st.value ->> 'auto_open')::boolean, true) into v_auto from public.sec_settings st where st.key = 'gate';
    if v_allow and not coalesce(v_auto, true) then v_allow := false; v_reason := 'SERVICE_OFF'; end if;
    if v_allow and s.id is not null and coalesce(p_dir, 'in') = 'out' then
      update public.sec_visitors set out_at = now(), out_by_name = 'กล้องอ่านป้าย' where id = s.id;
    end if;
  end if;
  insert into public.sec_gate_events (gate, dir, plate_norm, province, result, reason, vehicle_id, source, by_client)
  values (left(p_gate, 20), coalesce(p_dir, 'in'), left(v_norm, 20), coalesce(x.province, s.province, left(v_prov, 40)),
    case when v_allow then 'allow' else 'deny' end, v_reason, x.id, 'api', v_client);
  insert into integration.access_log (client_id, fn, rows_returned) values (v_client, 'api_gate_check', case when v_allow then 1 else 0 end);
  return jsonb_build_object('allow', v_allow, 'reason', v_reason, 'sticker', x.sticker_no, 'kind', coalesce(x.kind, s.kind),
    'plate', coalesce(x.plate_text, s.plate_text, left(p_plate, 20)), 'province', coalesce(x.province, s.province),
    'until', s.valid_until, 'at', now());
end $function$;

drop function public.api_gate_list(text, timestamptz);
create function public.api_gate_list(p_key text, p_since timestamptz default null)
returns table (plate text, plate_norm text, province text, kind text, sticker integer, allow boolean, updated_at timestamptz, until timestamptz)
language plpgsql security definer set search_path = ''
as $$
declare v_client uuid; v_n int;
begin
  v_client := integration.check_key(p_key, 'gate:check');
  return query
    select v.plate_text, v.plate_norm, v.province, v.kind, v.sticker_no, v.status = 'active', v.updated_at, null::timestamptz
      from public.sec_vehicles v where v.status <> 'pending' and (p_since is null or v.updated_at >= p_since)
    union all
    select w.plate_text, w.plate_norm, w.province, w.kind, null::int, w.out_at is null and w.valid_until > now(), coalesce(w.out_at, w.created_at), w.valid_until
      from public.sec_visitors w where w.created_at > now() - interval '2 days' and (p_since is null or coalesce(w.out_at, w.created_at) >= p_since)
    order by 7;
  get diagnostics v_n = row_count;
  insert into integration.access_log (client_id, fn, rows_returned) values (v_client, 'api_gate_list', v_n);
end $$;

-- 4. barrier broken: online pass at once ------------------------------------------------------------------------------
create or replace function public.sec_gate_broken(p_code text, p_note text default null)
returns text
language plpgsql security definer set search_path = ''
as $$
declare g public.sec_gates; v_note text := left(coalesce(nullif(trim(coalesce(p_note, '')), ''), 'ไม้กั้นใช้งานไม่ได้'), 300);
  v_to timestamptz := (date_trunc('day', now() at time zone 'Asia/Bangkok') + interval '23 hours 59 minutes') at time zone 'Asia/Bangkok';
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  select * into g from public.sec_gates s where s.code = p_code and s.active for update;
  if not found then raise exception 'ไม่พบประตู'; end if;
  if g.closed_to > now() and g.closed_from <= now() then raise exception 'ประตูนี้เปิดบัตรผ่านออนไลน์อยู่แล้ว'; end if;
  update public.sec_gates set closed_from = now(), closed_to = v_to, closed_note = v_note, alt_gate = null, by_name = private.sec_actor(), updated_at = now()
    where code = g.code;
  update public.sec_vehicles set pass_code = encode(extensions.gen_random_bytes(12), 'hex') where status = 'active';
  perform private.sec_notify(array(select distinct v.owner_user from public.sec_vehicles v where v.status = 'active' and v.owner_user is not null),
    g.name || ': ' || v_note, 'ใช้บัตรผ่านออนไลน์ในเมนู รถของฉัน ให้ รปภ. สแกน', '#/repair/sec/my', 'sec-gate-closed');
  perform private.sec_notify(array(select r.user_id from public.sec_roles r where r.role in ('head', 'admin')),
    g.name || ': ' || v_note, 'เปิดบัตรผ่านออนไลน์แล้ว โดย ' || coalesce(private.sec_actor(), '-'), '#/repair/sec/admin', 'sec-gate-broken');
  return 'ok';
end $$;

create or replace function public.sec_gate_open(p_code text)
returns text
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  update public.sec_gates set closed_from = null, closed_to = null, closed_note = null, alt_gate = null, by_name = private.sec_actor(), updated_at = now()
    where code = p_code and closed_to is not null;
  if not found then raise exception 'ประตูนี้ไม่ได้ปิดอยู่'; end if;
  return 'ok';
end $$;

-- 5. visitor photos in sec-files (folder = visitor id, before the row exists) ------------------------------------------
create or replace function private.sec_upload_ok(p_name text)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select case
    when split_part(p_name, '/', 2) ~ '^move-[0-9a-z-]+\.jpg$' then
      coalesce(private.is_staff(), false)
      and array_length(string_to_array(p_name, '/'), 1) = 2
      and private.as_uuid(split_part(p_name, '/', 1)) is not null
      and not exists (select 1 from public.sec_move_requests m where m.id = private.as_uuid(split_part(p_name, '/', 1)))
      and not exists (select 1 from public.sec_vehicles v where v.id = private.as_uuid(split_part(p_name, '/', 1)))
      and (select count(*) from storage.objects o where o.bucket_id = 'sec-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 20
    when split_part(p_name, '/', 2) ~ '^visit-[0-9a-z-]+\.jpg$' then
      private.sec_guard()
      and array_length(string_to_array(p_name, '/'), 1) = 2
      and private.as_uuid(split_part(p_name, '/', 1)) is not null
      and not exists (select 1 from public.sec_visitors s where s.id = private.as_uuid(split_part(p_name, '/', 1)))
      and not exists (select 1 from public.sec_vehicles v where v.id = private.as_uuid(split_part(p_name, '/', 1)))
      and (select count(*) from storage.objects o where o.bucket_id = 'sec-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 300
    else
      coalesce((select (v.owner_user = auth.uid() or private.sec_head()) and v.status in ('pending', 'active', 'suspended')
        and split_part(p_name, '/', 2) ~ '^car-[0-9a-z-]+\.jpg$'
        and (select count(*) from storage.objects o where o.bucket_id = 'sec-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 20
      from public.sec_vehicles v where v.id = private.as_uuid(split_part(p_name, '/', 1)) and array_length(string_to_array(p_name, '/'), 1) = 2), false)
  end $$;

create policy "sec visit photos read" on storage.objects for select to authenticated
  using (bucket_id = 'sec-files' and split_part(name, '/', 2) like 'visit-%'
    and (exists (select 1 from public.sec_visitors s where s.id = private.as_uuid(split_part(objects.name, '/', 1))) or owner = (select auth.uid())));

-- 6. grants + purge ------------------------------------------------------------------------------------------------------
revoke all on function public.sec_meet_find(text), public.sec_visitor_save(jsonb), public.sec_visitor_out(uuid, text),
  public.sec_gate_broken(text, text), public.sec_gate_open(text), public.api_gate_list(text, timestamptz) from public, anon, authenticated;
grant execute on function public.sec_meet_find(text), public.sec_visitor_save(jsonb), public.sec_visitor_out(uuid, text),
  public.sec_gate_broken(text, text), public.sec_gate_open(text) to authenticated;
grant execute on function public.api_gate_list(text, timestamptz) to anon, authenticated;
select cron.schedule('purge-sec-visitors', '45 19 * * *', $c$ delete from public.sec_visitors where in_at < now() - interval '365 days' $c$);
