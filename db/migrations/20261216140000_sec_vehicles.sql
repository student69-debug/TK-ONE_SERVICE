-- งานรักษาความปลอดภัย เฟส 1 · ส่วนรถ (16 Dec 2026)
-- spec: docs/specs/2026-12-16-security-gate-emergency-design.md · plan task 1
-- tables sec_roles / sec_vehicles / sec_gates / sec_gate_events / sec_move_requests / sec_settings,
-- helpers, registration / decision / claim / import / guard lookup RPCs, tk_switch.sec, audit

-- ---------- tables ----------
create table public.sec_settings (key text primary key, value jsonb not null, by_name text, updated_at timestamptz not null default now());
insert into public.sec_settings (key, value) values
  ('gate', '{"auto_open": true}'),
  ('sos', jsonb_build_object(
     'fire', 'อพยพตามเส้นทางหนีไฟ ไม่ใช้ลิฟต์ พานักเรียนไปจุดรวมพล นับจำนวน แล้วรายงานในระบบ',
     'intruder', 'ล็อกประตู ปิดไฟ ปิดม่าน ให้นักเรียนหลบห่างประตูหน้าต่าง ปิดเสียงมือถือ ห้ามออกจากห้องจนกว่าจะมีประกาศยุติ รายงานสถานะในระบบเงียบ ๆ',
     'other', 'ปฏิบัติตามคำสั่งของหัวหน้างานรักษาความปลอดภัย และรายงานสถานะห้องในระบบ',
     'assembly', 'สนามฟุตบอลหน้าโรงเรียน'));

create table public.sec_roles (
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null check (role in ('head', 'guard', 'admin')),
  by_name text, created_at timestamptz not null default now(),
  primary key (user_id, role));

create table public.sec_vehicles (
  id uuid primary key default gen_random_uuid(),
  owner_user uuid references public.profiles(id) on delete set null,
  owner_name text check (char_length(owner_name) <= 100),
  dept text check (char_length(dept) <= 100),
  kind text not null check (kind in ('car', 'moto')),
  plate_text text not null check (char_length(plate_text) between 1 and 20),
  plate_norm text not null check (plate_norm ~ '^[0-9]{0,2}[ก-ฮ]{0,3}[0-9]{1,4}$' and char_length(plate_norm) >= 3),
  province text not null check (char_length(province) <= 40),
  sticker_no int check (sticker_no between 1 and 99999),
  status text not null default 'pending' check (status in ('pending', 'active', 'suspended', 'rejected', 'retired')),
  note text check (char_length(note) <= 300),
  photo text check (photo is null or photo ~ '^[0-9a-f-]{36}/car-[0-9a-z-]+\.jpg$'),
  source text not null default 'self' check (source in ('import', 'self', 'admin')),
  claim_user uuid references public.profiles(id) on delete set null, claim_name text, claim_at timestamptz,
  decided_by uuid, decided_name text, decided_at timestamptz, decide_note text check (char_length(decide_note) <= 300),
  pass_code text, by_user uuid, by_name text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create unique index sec_vehicles_plate_live on public.sec_vehicles (plate_norm, province) where status not in ('rejected', 'retired');
create index sec_vehicles_plate on public.sec_vehicles (plate_norm);
create index sec_vehicles_owner on public.sec_vehicles (owner_user);
create index sec_vehicles_claim on public.sec_vehicles (claim_user) where claim_user is not null;
create unique index sec_vehicles_pass on public.sec_vehicles (pass_code) where pass_code is not null;

create table public.sec_gates (
  code text primary key check (code ~ '^[a-z0-9_-]{1,20}$'),
  name text not null check (char_length(name) between 1 and 60),
  active boolean not null default true, sort int not null default 0,
  closed_from timestamptz, closed_to timestamptz, closed_note text check (char_length(closed_note) <= 300), alt_gate text,
  by_name text, updated_at timestamptz not null default now());
insert into public.sec_gates (code, name, sort) values ('front', 'ประตูหน้า', 1);

create table public.sec_gate_events (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  gate text, dir text check (dir in ('in', 'out')),
  plate_norm text, province text,
  result text not null check (result in ('allow', 'deny')), reason text,
  vehicle_id uuid references public.sec_vehicles(id) on delete set null,
  source text not null check (source in ('api', 'guard')),
  by_user uuid, by_client uuid, by_name text);
create index sec_gate_events_at on public.sec_gate_events (at);
create index sec_gate_events_vehicle on public.sec_gate_events (vehicle_id);

create table public.sec_move_requests (
  id uuid primary key default gen_random_uuid(),
  vehicle_id uuid references public.sec_vehicles(id) on delete set null,
  plate_norm text not null, plate_text text,
  place text check (char_length(place) <= 100), note text check (char_length(note) <= 200),
  by_user uuid, by_name text,
  to_guard boolean not null default false,
  status text not null default 'open' check (status in ('open', 'coming', 'done', 'cancelled')),
  at timestamptz not null default now(), ack_at timestamptz, done_at timestamptz, updated_at timestamptz not null default now());
create index sec_move_vehicle on public.sec_move_requests (vehicle_id);
create index sec_move_by on public.sec_move_requests (by_user);
create index sec_move_at on public.sec_move_requests (at);

create table private.sec_sticker_counters (kind text primary key, n int not null default 0);

do $g$ declare t text; begin
  foreach t in array array['sec_settings', 'sec_roles', 'sec_vehicles', 'sec_gates', 'sec_gate_events', 'sec_move_requests'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create trigger zz_readonly_guard before insert or update or delete on public.%I for each statement execute function private.readonly_guard()', t);
  end loop;
end $g$;
alter table private.sec_sticker_counters enable row level security;
revoke all on private.sec_sticker_counters from public, anon, authenticated;

-- updated_at for incremental reads
create trigger tk_touch before update on public.sec_vehicles for each row execute function private.tk_touch();
create trigger tk_touch before update on public.sec_move_requests for each row execute function private.tk_touch();

-- ---------- helpers ----------
create or replace function private.sec_has(p_role text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(exists (select 1 from public.sec_roles r join public.profiles p on p.id = r.user_id
    where r.user_id = auth.uid() and r.role = p_role
      and case when p_role = 'guard' then p.role = 'security' else private.is_staff() end), false) $$;
create or replace function private.sec_admin() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.repair_has('admin'), false) or private.sec_has('admin') $$;
create or replace function private.sec_head() returns boolean language sql stable security definer set search_path to '' as $$
  select private.sec_admin() or private.sec_has('head') $$;
create or replace function private.sec_guard() returns boolean language sql stable security definer set search_path to '' as $$
  select private.sec_head() or private.sec_has('guard') $$;
create or replace function private.sec_reads_all() returns boolean language sql stable security definer set search_path to '' as $$
  select private.sec_guard() or coalesce(private.my_role() = 'executive', false) $$;
revoke all on function private.sec_has(text), private.sec_admin(), private.sec_head(), private.sec_guard(), private.sec_reads_all() from public, anon;
grant execute on function private.sec_has(text), private.sec_admin(), private.sec_head(), private.sec_guard(), private.sec_reads_all() to authenticated;

-- plate: Thai digits → 0-9, keep only 0-9 and ก-ฮ
create or replace function private.sec_plate_norm(p text) returns text language sql immutable set search_path to '' as $$
  select regexp_replace(translate(coalesce(p, ''), '๐๑๒๓๔๕๖๗๘๙', '0123456789'), '[^0-9ก-ฮ]', '', 'g') $$;
create or replace function private.sec_plate_ok(p text) returns boolean language sql immutable set search_path to '' as $$
  select p ~ '^[0-9]{0,2}[ก-ฮ]{0,3}[0-9]{1,4}$' and char_length(p) >= 3 $$;
create or replace function private.sec_provinces() returns text[] language sql immutable set search_path to '' as $$
  select array['กรุงเทพมหานคร','กระบี่','กาญจนบุรี','กาฬสินธุ์','กำแพงเพชร','ขอนแก่น','จันทบุรี','ฉะเชิงเทรา','ชลบุรี','ชัยนาท','ชัยภูมิ','ชุมพร',
    'เชียงราย','เชียงใหม่','ตรัง','ตราด','ตาก','นครนายก','นครปฐม','นครพนม','นครราชสีมา','นครศรีธรรมราช','นครสวรรค์','นนทบุรี','นราธิวาส','น่าน',
    'บึงกาฬ','บุรีรัมย์','ปทุมธานี','ประจวบคีรีขันธ์','ปราจีนบุรี','ปัตตานี','พระนครศรีอยุธยา','พะเยา','พังงา','พัทลุง','พิจิตร','พิษณุโลก','เพชรบุรี',
    'เพชรบูรณ์','แพร่','ภูเก็ต','มหาสารคาม','มุกดาหาร','แม่ฮ่องสอน','ยโสธร','ยะลา','ร้อยเอ็ด','ระนอง','ระยอง','ราชบุรี','ลพบุรี','ลำปาง','ลำพูน',
    'เลย','ศรีสะเกษ','สกลนคร','สงขลา','สตูล','สมุทรปราการ','สมุทรสงคราม','สมุทรสาคร','สระแก้ว','สระบุรี','สิงห์บุรี','สุโขทัย','สุพรรณบุรี',
    'สุราษฎร์ธานี','สุรินทร์','หนองคาย','หนองบัวลำภู','อ่างทอง','อำนาจเจริญ','อุดรธานี','อุตรดิตถ์','อุทัยธานี','อุบลราชธานี'] $$;
create or replace function private.sec_actor() returns text language sql stable security definer set search_path to '' as $$
  select coalesce(nullif(p.name, ''), p.email) from public.profiles p where p.id = auth.uid() $$;
-- people of a role; nobody → sec admins; nobody → TK-ONE admins
create or replace function private.sec_people(p_role text) returns uuid[] language sql stable security definer set search_path to '' as $$
  select case when cardinality(a) > 0 then a
    when cardinality(b) > 0 then b else private.repair_staff('admin') end
  from (select array(select distinct r.user_id from public.sec_roles r where r.role = p_role) a,
               array(select distinct r.user_id from public.sec_roles r where r.role = 'admin') b) t $$;
create or replace function private.sec_notify(p_users uuid[], p_title text, p_body text, p_url text, p_tag text) returns void language plpgsql security definer set search_path to '' as $$
begin
  begin perform private.push_notify(array(select distinct u from unnest(p_users) u where u is not null and u <> auth.uid()),
    'งานรักษาความปลอดภัย: ' || p_title, coalesce(p_body, ''), p_url, p_tag); exception when others then null; end;
end $$;
create or replace function private.sec_next_sticker(p_kind text) returns int language plpgsql security definer set search_path to '' as $$
declare v_n int;
begin
  insert into private.sec_sticker_counters as c (kind, n)
    values (p_kind, coalesce((select max(v.sticker_no) from public.sec_vehicles v where v.kind = p_kind), 0) + 1)
    on conflict (kind) do update set n = greatest(c.n, (select coalesce(max(v.sticker_no), 0) from public.sec_vehicles v where v.kind = p_kind)) + 1
    returning n into v_n;
  return v_n;
end $$;
revoke all on function private.sec_plate_norm(text), private.sec_plate_ok(text), private.sec_provinces(), private.sec_actor(), private.sec_people(text),
  private.sec_notify(uuid[], text, text, text, text), private.sec_next_sticker(text) from public, anon, authenticated;

-- ---------- read policies ----------
create policy "staff read sec settings" on public.sec_settings for select to authenticated using ((select private.is_staff()) or (select private.sec_guard()));
create policy "own or admin read sec roles" on public.sec_roles for select to authenticated using (user_id = (select auth.uid()) or (select private.sec_admin()));
create policy "owner or security reads vehicle" on public.sec_vehicles for select to authenticated
  using (owner_user = (select auth.uid()) or claim_user = (select auth.uid()) or (select private.sec_reads_all()));
create policy "staff read gates" on public.sec_gates for select to authenticated using ((select private.is_staff()) or (select private.sec_guard()));
create policy "security reads gate events" on public.sec_gate_events for select to authenticated using ((select private.sec_reads_all()));
create policy "people of a move request" on public.sec_move_requests for select to authenticated
  using (by_user = (select auth.uid()) or vehicle_id in (select v.id from public.sec_vehicles v where v.owner_user = (select auth.uid()))
    or (select private.sec_reads_all()));

-- ---------- storage: car photos ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('sec-files', 'sec-files', false, 5242880, array['image/jpeg']) on conflict (id) do nothing;
create or replace function private.sec_upload_ok(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select (v.owner_user = auth.uid() or private.sec_head()) and v.status in ('pending', 'active', 'suspended')
      and split_part(p_name, '/', 2) ~ '^car-[0-9a-z-]+\.jpg$'
      and (select count(*) from storage.objects o where o.bucket_id = 'sec-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 20
    from public.sec_vehicles v where v.id = private.as_uuid(split_part(p_name, '/', 1)) and array_length(string_to_array(p_name, '/'), 1) = 2), false) $$;
revoke all on function private.sec_upload_ok(text) from public, anon;
grant execute on function private.sec_upload_ok(text) to authenticated;
create policy "sec files read" on storage.objects for select to authenticated
  using (bucket_id = 'sec-files' and exists (select 1 from public.sec_vehicles v where v.id = private.as_uuid(split_part(name, '/', 1))));
create policy "sec files upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'sec-files' and private.sec_upload_ok(name));

-- ---------- registration ----------
create or replace function public.sec_vehicle_save(p jsonb) returns uuid language plpgsql security definer set search_path to '' as $$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_norm text := private.sec_plate_norm(p ->> 'plate'); v_prov text := trim(coalesce(p ->> 'province', ''));
  v_kind text := p ->> 'kind'; x public.sec_vehicles; v_head boolean := private.sec_head();
begin
  if not private.is_staff() then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  if v_kind not in ('car', 'moto') then raise exception 'เลือกประเภทรถ'; end if;
  if not private.sec_plate_ok(v_norm) then raise exception 'ทะเบียนรถไม่ถูกต้อง เช่น 1กข 1234 หรือ กข 1234'; end if;
  if not (v_prov = any(private.sec_provinces())) then raise exception 'เลือกจังหวัด'; end if;
  if char_length(coalesce(p ->> 'note', '')) > 300 or char_length(coalesce(p ->> 'dept', '')) > 100 then raise exception 'ข้อความยาวเกินไป'; end if;
  if exists (select 1 from public.sec_vehicles v where v.plate_norm = v_norm and v.province = v_prov and v.status not in ('rejected', 'retired')
             and v.id is distinct from v_id) then
    raise exception 'ทะเบียนนี้มีในระบบแล้ว ถ้าเป็นรถของคุณ ใช้ปุ่ม "นี่คือรถของฉัน"';
  end if;
  if v_id is null then
    if (select count(*) from public.sec_vehicles v where v.by_user = auth.uid() and v.created_at > now() - interval '1 day') >= 10 then
      raise exception 'ลงทะเบียนได้วันละไม่เกิน 10 คัน'; end if;
    insert into public.sec_vehicles (owner_user, owner_name, dept, kind, plate_text, plate_norm, province, note, status, source, by_user, by_name,
      sticker_no, decided_by, decided_name, decided_at)
    values (auth.uid(), private.sec_actor(), nullif(trim(p ->> 'dept'), ''), v_kind, left(trim(p ->> 'plate'), 20), v_norm, v_prov, nullif(trim(p ->> 'note'), ''),
      case when v_head then 'active' else 'pending' end, 'self', auth.uid(), private.sec_actor(),
      case when v_head then private.sec_next_sticker(v_kind) end, case when v_head then auth.uid() end,
      case when v_head then private.sec_actor() end, case when v_head then now() end)
    returning id into v_id;
    if not v_head then
      perform private.sec_notify(private.sec_people('head'), 'ลงทะเบียนรถใหม่ รออนุมัติ', left(trim(p ->> 'plate'), 20) || ' ' || v_prov, '#/repair/sec/all?st=pending', 'sec-veh-new');
    end if;
  else
    select * into x from public.sec_vehicles v where v.id = v_id for update;
    if not found then raise exception 'ไม่พบรถ'; end if;
    if not (v_head or (x.owner_user = auth.uid() and x.status = 'pending')) then raise exception 'แก้ไขได้เฉพาะรถที่ยังรออนุมัติ' using errcode = '42501'; end if;
    update public.sec_vehicles set kind = v_kind, plate_text = left(trim(p ->> 'plate'), 20), plate_norm = v_norm, province = v_prov,
      dept = nullif(trim(p ->> 'dept'), ''), note = nullif(trim(p ->> 'note'), '') where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function public.sec_vehicle_photo(p_id uuid, p_path text) returns text language plpgsql security definer set search_path to '' as $$
declare x public.sec_vehicles;
begin
  select * into x from public.sec_vehicles v where v.id = p_id for update;
  if not found then raise exception 'ไม่พบรถ'; end if;
  if not (x.owner_user = auth.uid() or private.sec_head()) then raise exception 'ไม่มีสิทธิ์' using errcode = '42501'; end if;
  if p_path is not null and not (split_part(p_path, '/', 1) = p_id::text and split_part(p_path, '/', 2) ~ '^car-[0-9a-z-]+\.jpg$'
     and exists (select 1 from storage.objects o where o.bucket_id = 'sec-files' and o.name = p_path and o.owner = auth.uid())) then
    raise exception 'ไม่พบไฟล์รูป'; end if;
  update public.sec_vehicles set photo = p_path where id = p_id;
  return 'ok';
end $$;

-- head / admin: approve | reject | suspend | restore | claim_ok | claim_no
create or replace function public.sec_vehicle_decide(p_id uuid, p_action text, p_note text default null) returns text language plpgsql security definer set search_path to '' as $$
declare x public.sec_vehicles; v_note text := nullif(trim(coalesce(p_note, '')), ''); v_msg text; v_to uuid;
begin
  if not private.sec_head() then raise exception 'เฉพาะหัวหน้างานรักษาความปลอดภัย' using errcode = '42501'; end if;
  if char_length(coalesce(v_note, '')) > 300 then raise exception 'ข้อความยาวเกินไป'; end if;
  select * into x from public.sec_vehicles v where v.id = p_id for update;
  if not found then raise exception 'ไม่พบรถ'; end if;
  v_to := x.owner_user;
  if p_action = 'approve' then
    if x.status <> 'pending' then raise exception 'รถคันนี้ไม่ได้รออนุมัติ'; end if;
    update public.sec_vehicles set status = 'active', sticker_no = coalesce(sticker_no, private.sec_next_sticker(x.kind)),
      decided_by = auth.uid(), decided_name = private.sec_actor(), decided_at = now(), decide_note = v_note where id = p_id;
    v_msg := 'อนุมัติรถแล้ว';
  elsif p_action in ('reject', 'suspend') then
    if char_length(coalesce(v_note, '')) < 3 then raise exception 'ระบุเหตุผล'; end if;
    if p_action = 'reject' and x.status <> 'pending' then raise exception 'รถคันนี้ไม่ได้รออนุมัติ'; end if;
    if p_action = 'suspend' and x.status <> 'active' then raise exception 'ระงับได้เฉพาะรถที่อนุญาตอยู่'; end if;
    update public.sec_vehicles set status = case p_action when 'reject' then 'rejected' else 'suspended' end,
      decided_by = auth.uid(), decided_name = private.sec_actor(), decided_at = now(), decide_note = v_note where id = p_id;
    v_msg := case p_action when 'reject' then 'ไม่อนุมัติรถ' else 'ระงับสิทธิ์รถ' end;
  elsif p_action = 'restore' then
    if x.status <> 'suspended' then raise exception 'รถคันนี้ไม่ได้ถูกระงับ'; end if;
    if exists (select 1 from public.sec_vehicles v where v.plate_norm = x.plate_norm and v.province = x.province and v.status not in ('rejected', 'retired') and v.id <> p_id) then
      raise exception 'มีทะเบียนนี้ในระบบอีกคันแล้ว'; end if;
    update public.sec_vehicles set status = 'active', decided_by = auth.uid(), decided_name = private.sec_actor(), decided_at = now(), decide_note = v_note where id = p_id;
    v_msg := 'คืนสิทธิ์รถแล้ว';
  elsif p_action in ('claim_ok', 'claim_no') then
    if x.claim_user is null then raise exception 'ไม่มีคำขอยืนยันเจ้าของ'; end if;
    v_to := x.claim_user;
    if p_action = 'claim_ok' then
      update public.sec_vehicles set owner_user = claim_user, owner_name = claim_name, claim_user = null, claim_name = null, claim_at = null,
        decided_by = auth.uid(), decided_name = private.sec_actor(), decided_at = now(), decide_note = v_note where id = p_id;
      v_msg := 'ยืนยันเจ้าของรถแล้ว';
    else
      update public.sec_vehicles set claim_user = null, claim_name = null, claim_at = null, decide_note = v_note where id = p_id;
      v_msg := 'ไม่ยืนยันเจ้าของรถ';
    end if;
  else raise exception 'คำสั่งไม่ถูกต้อง';
  end if;
  perform private.sec_notify(array[v_to], v_msg, x.plate_text || ' ' || x.province || coalesce(' · ' || v_note, ''), '#/repair/sec/my', 'sec-veh-decide');
  return 'ok';
end $$;

-- "this is my car" for an imported row without an owner
create or replace function public.sec_vehicle_claim(p_plate text, p_province text) returns text language plpgsql security definer set search_path to '' as $$
declare v_norm text := private.sec_plate_norm(p_plate); x public.sec_vehicles;
begin
  if not private.is_staff() then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  select * into x from public.sec_vehicles v where v.plate_norm = v_norm and v.province = trim(coalesce(p_province, ''))
    and v.status not in ('rejected', 'retired') for update;
  if not found then return 'not_found'; end if;
  if x.owner_user = auth.uid() then return 'mine'; end if;
  if x.owner_user is not null then return 'owned'; end if;
  if x.claim_user is not null and x.claim_user <> auth.uid() then return 'claimed'; end if;
  update public.sec_vehicles set claim_user = auth.uid(), claim_name = private.sec_actor(), claim_at = now() where id = x.id;
  perform private.sec_notify(private.sec_people('head'), 'มีผู้ขอยืนยันเป็นเจ้าของรถ', x.plate_text || ' ' || x.province, '#/repair/sec/all?st=claim', 'sec-veh-claim');
  return 'ok';
end $$;

-- owner stops using a car (never deleted)
create or replace function public.sec_vehicle_drop(p_id uuid) returns text language plpgsql security definer set search_path to '' as $$
begin
  update public.sec_vehicles set status = 'retired', decide_note = 'เจ้าของยกเลิก', decided_at = now(), decided_name = private.sec_actor()
    where id = p_id and status in ('pending', 'active') and (owner_user = auth.uid() or private.sec_head());
  if not found then raise exception 'ยกเลิกไม่ได้' using errcode = '42501'; end if;
  return 'ok';
end $$;

-- ---------- import (admin; all rows checked, bad rows reported) ----------
-- rows: [{name, dept, kind car|moto, plate, province, sticker}] — the page already removed duplicates (latest wins)
create or replace function public.sec_import(p_rows jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare r jsonb; v_norm text; v_prov text; v_kind text; v_owner uuid; v_n int; v_add int := 0; v_exist int := 0; v_bad int := 0; v_match int := 0;
  v_sticker int; v_key text;
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแลงานรักษาความปลอดภัย' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 2000 then raise exception 'ไม่เกิน 2,000 แถว'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_norm := private.sec_plate_norm(r ->> 'plate'); v_prov := trim(coalesce(r ->> 'province', '')); v_kind := r ->> 'kind';
    if not private.sec_plate_ok(v_norm) or not (v_prov = any(private.sec_provinces())) or v_kind not in ('car', 'moto')
       or char_length(coalesce(r ->> 'name', '')) not between 1 and 100 then v_bad := v_bad + 1; continue; end if;
    if exists (select 1 from public.sec_vehicles v where v.plate_norm = v_norm and v.province = v_prov and v.status not in ('rejected', 'retired')) then
      v_exist := v_exist + 1; continue; end if;
    v_key := private.repair_name_key(r ->> 'name'); v_owner := null;
    select count(*), min(p.id::text)::uuid into v_n, v_owner from public.profiles p
      where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive') and private.repair_name_key(p.name) = v_key and v_key <> '';
    if v_n <> 1 then v_owner := null; else v_match := v_match + 1; end if;
    v_sticker := case when coalesce(r ->> 'sticker', '') ~ '^[0-9]{1,5}$' and (r ->> 'sticker')::int > 0 then (r ->> 'sticker')::int end;
    insert into public.sec_vehicles (owner_user, owner_name, dept, kind, plate_text, plate_norm, province, sticker_no, status, source, by_user, by_name,
      decided_by, decided_name, decided_at)
    values (v_owner, left(trim(r ->> 'name'), 100), left(nullif(trim(r ->> 'dept'), ''), 100), v_kind, left(trim(r ->> 'plate'), 20), v_norm, v_prov, v_sticker,
      'active', 'import', auth.uid(), private.sec_actor(), auth.uid(), private.sec_actor(), now());
    v_add := v_add + 1;
  end loop;
  return jsonb_build_object('added', v_add, 'existing', v_exist, 'bad', v_bad, 'matched', v_match);
end $$;

-- ---------- guard post ----------
create or replace function public.sec_lookup(p_plate text, p_province text default null) returns table (id uuid, kind text, plate_text text, province text,
  sticker_no int, status text, owner_name text, dept text, photo text) language plpgsql stable security definer set search_path to '' as $$
declare v_norm text := private.sec_plate_norm(p_plate);
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  return query select v.id, v.kind, v.plate_text, v.province, v.sticker_no, v.status, v.owner_name, v.dept, v.photo from public.sec_vehicles v
    where v.status not in ('rejected', 'retired') and (v.plate_norm = v_norm or (char_length(v_norm) >= 3 and v.plate_norm like '%' || v_norm || '%'))
    order by (v.plate_norm = v_norm) desc, (v.province = coalesce(p_province, '')) desc, (v.status = 'active') desc limit 20;
end $$;

create or replace function public.sec_gate_log(p_vehicle uuid, p_plate text, p_province text, p_gate text, p_dir text) returns text language plpgsql security definer set search_path to '' as $$
declare v_norm text := private.sec_plate_norm(p_plate); x public.sec_vehicles; v_res text; v_reason text;
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  if p_dir not in ('in', 'out') then raise exception 'เลือกเข้า / ออก'; end if;
  if p_vehicle is not null then select * into x from public.sec_vehicles v where v.id = p_vehicle; end if;
  v_res := case when x.status = 'active' then 'allow' else 'deny' end;
  v_reason := case when x.id is null then 'NOT_FOUND' when x.status = 'active' then 'OK' when x.status = 'suspended' then 'SUSPENDED' else 'PENDING' end;
  insert into public.sec_gate_events (gate, dir, plate_norm, province, result, reason, vehicle_id, source, by_user, by_name)
  values (left(p_gate, 20), p_dir, coalesce(x.plate_norm, v_norm), coalesce(x.province, left(p_province, 40)), v_res, v_reason, x.id, 'guard', auth.uid(), private.sec_actor());
  return v_res;
end $$;

-- ---------- admin ----------
create or replace function public.sec_staff() returns table (id uuid, name text, email text) language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแล' using errcode = '42501'; end if;
  return query select p.id, p.name, p.email from public.profiles p where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive') order by p.name;
end $$;
create or replace function public.sec_role_list() returns table (user_id uuid, name text, email text, role text, device boolean) language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแล' using errcode = '42501'; end if;
  return query select r.user_id, p.name, p.email, r.role, p.role = 'security' from public.sec_roles r join public.profiles p on p.id = r.user_id order by r.role, p.name;
end $$;
-- people roles (head / admin); the guard role belongs to paired tablets only (task 3)
create or replace function public.sec_admin_roles(p_user uuid, p_roles text[]) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแล' using errcode = '42501'; end if;
  if not coalesce(p_roles, '{}') <@ array['head', 'admin'] then raise exception 'บทบาทไม่ถูกต้อง'; end if;
  if cardinality(coalesce(p_roles, '{}')) > 0 and not exists (select 1 from public.profiles p where p.id = p_user
       and p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')) then raise exception 'เลือกได้เฉพาะบุคลากร'; end if;
  delete from public.sec_roles where user_id = p_user and role in ('head', 'admin') and not (role = any(coalesce(p_roles, '{}')));
  insert into public.sec_roles (user_id, role, by_name) select p_user, r, private.sec_actor() from unnest(coalesce(p_roles, '{}')) r
    on conflict (user_id, role) do nothing;
  return 'ok';
end $$;
create or replace function public.sec_admin_gate(p jsonb) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแล' using errcode = '42501'; end if;
  if coalesce(p ->> 'code', '') !~ '^[a-z0-9_-]{1,20}$' or char_length(trim(coalesce(p ->> 'name', ''))) not between 1 and 60 then
    raise exception 'รหัสประตู a-z 0-9 และชื่อ 1–60 ตัว'; end if;
  insert into public.sec_gates (code, name, active, sort, by_name) values (p ->> 'code', trim(p ->> 'name'), coalesce((p ->> 'active')::boolean, true),
    coalesce(nullif(p ->> 'sort', '')::int, 0), private.sec_actor())
  on conflict (code) do update set name = excluded.name, active = excluded.active, sort = excluded.sort, by_name = excluded.by_name, updated_at = now();
  return 'ok';
end $$;
create or replace function public.sec_admin_settings(p_key text, p_value jsonb) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.sec_head() then raise exception 'เฉพาะหัวหน้างาน / ผู้ดูแล' using errcode = '42501'; end if;
  if p_key = 'gate' then
    if p_value ? 'auto_open' is false or jsonb_typeof(p_value -> 'auto_open') <> 'boolean' then raise exception 'ค่าไม่ถูกต้อง'; end if;
    if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแล' using errcode = '42501'; end if;
    update public.sec_settings set value = jsonb_build_object('auto_open', (p_value ->> 'auto_open')::boolean), by_name = private.sec_actor(), updated_at = now() where key = 'gate';
  elsif p_key = 'sos' then
    if exists (select 1 from jsonb_each_text(p_value) e where e.key not in ('fire', 'intruder', 'other', 'assembly') or char_length(e.value) > 1000) then
      raise exception 'ข้อความไม่ถูกต้อง (ไม่เกิน 1,000 ตัว)'; end if;
    update public.sec_settings set value = value || p_value, by_name = private.sec_actor(), updated_at = now() where key = 'sos';
  else raise exception 'ไม่รู้จักการตั้งค่า';
  end if;
  return 'ok';
end $$;

do $g$ declare f text; begin
  foreach f in array array['public.sec_vehicle_save(jsonb)', 'public.sec_vehicle_photo(uuid,text)', 'public.sec_vehicle_decide(uuid,text,text)',
    'public.sec_vehicle_claim(text,text)', 'public.sec_vehicle_drop(uuid)', 'public.sec_import(jsonb)', 'public.sec_lookup(text,text)',
    'public.sec_gate_log(uuid,text,text,text,text)', 'public.sec_staff()', 'public.sec_role_list()', 'public.sec_admin_roles(uuid,text[])',
    'public.sec_admin_gate(jsonb)', 'public.sec_admin_settings(text,jsonb)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

-- ---------- service switch: tk_switch.sec ----------
alter table private.tk_switch add column if not exists sec boolean not null default true;
create or replace function public.tk_status() returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('repair', s.repair, 'svc', s.svc, 'veh', s.veh, 'sec', s.sec, 'maintenance', s.maintenance, 'note', s.note,
    'by_name', s.by_name, 'updated_at', s.updated_at, 'admin', private.repair_has('admin'))
  from private.tk_switch s where s.id = 1 and auth.uid() is not null $$;
create or replace function public.tk_set_status(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
begin
  if not private.repair_has('admin') then raise exception 'เฉพาะผู้ดูแลระบบ TK-ONE' using errcode = '42501'; end if;
  if char_length(coalesce(p ->> 'note', '')) > 300 then raise exception 'ข้อความยาวเกินไป'; end if;
  update private.tk_switch set
    repair = coalesce((p ->> 'repair')::boolean, repair), svc = coalesce((p ->> 'svc')::boolean, svc), veh = coalesce((p ->> 'veh')::boolean, veh),
    sec = coalesce((p ->> 'sec')::boolean, sec), maintenance = coalesce((p ->> 'maintenance')::boolean, maintenance),
    note = case when p ? 'note' then nullif(trim(p ->> 'note'), '') else note end,
    by_name = (select coalesce(nullif(pr.name, ''), pr.email) from public.profiles pr where pr.id = auth.uid()), updated_at = now()
  where id = 1;
  return public.tk_status();
end $$;
create or replace function private.tk_gate() returns trigger language plpgsql security definer set search_path to '' as $$
declare v_on boolean; v_maint boolean; v_name text; v_new boolean;
begin
  if auth.uid() is null then return new; end if;
  if private.repair_has('admin') then return new; end if;
  select case when tg_table_name = 'repair_requests' then s.repair when tg_table_name = 'svc_bookings' then s.svc
              when tg_table_name like 'sec_%' then s.sec else s.veh end, s.maintenance
    into v_on, v_maint from private.tk_switch s where s.id = 1;
  v_name := case when tg_table_name = 'repair_requests' then 'แจ้งซ่อม' when tg_table_name = 'svc_bookings' then 'จองห้องประชุม'
                 when tg_table_name like 'sec_%' then 'รักษาความปลอดภัย (รถ)' else 'ขอใช้รถ' end;
  if not coalesce(v_on, true) then raise exception 'งาน% ปิดให้บริการชั่วคราว', v_name using errcode = 'P0001'; end if;
  v_new := tg_op = 'INSERT' or (tg_table_name not like 'sec_%' and old.status in ('draft', 'needs_revision') and new.status not in ('draft', 'needs_revision', 'cancelled'));
  if v_new and coalesce(v_maint, false) then raise exception 'ระบบปิดปรับปรุงชั่วคราว ยังไม่รับคำขอ' using errcode = 'P0001'; end if;
  return new;
end $$;
create trigger tk_gate before insert or update on public.sec_vehicles for each row execute function private.tk_gate();
create trigger tk_gate before insert or update on public.sec_move_requests for each row execute function private.tk_gate();

-- ---------- admin history (tk_admin_log) ----------
do $p$ declare v_def text; begin
  v_def := pg_get_functiondef('private.tk_admin_audit()'::regprocedure);
  if position('when tg_table_name like ''veh_%'' then ''veh''' in v_def) = 0 then raise exception 'tk_admin_audit changed: patch by hand'; end if;
  v_def := replace(v_def, 'when tg_table_name like ''veh_%'' then ''veh''', 'when tg_table_name like ''veh_%'' then ''veh'' when tg_table_name like ''sec_%'' then ''sec''');
  v_def := replace(v_def, 'tg_table_name in (''repair_roles'', ''svc_roles'', ''veh_roles'')', 'tg_table_name in (''repair_roles'', ''svc_roles'', ''veh_roles'', ''sec_roles'')');
  v_def := replace(v_def, 'tg_table_name in (''svc_roles'', ''veh_roles'')', 'tg_table_name in (''svc_roles'', ''veh_roles'', ''sec_roles'')');
  v_def := replace(v_def, 'elsif tg_table_name in (''svc_settings'', ''veh_settings'')', 'elsif tg_table_name = ''sec_gates'' then v_what := ''ประตู '' || coalesce(v_row ->> ''name'', '''');
  elsif tg_table_name in (''svc_settings'', ''veh_settings'', ''sec_settings'')');
  v_def := replace(v_def, '|| case when (v_row ->> ''maintenance'')::boolean', '|| '' · ความปลอดภัย '' || case when coalesce((v_row ->> ''sec'')::boolean, true) then ''เปิด'' else ''ปิด'' end
      || case when (v_row ->> ''maintenance'')::boolean');
  execute v_def;
  v_def := pg_get_functiondef('public.tk_audit(date,date,text,text,integer)'::regprocedure);
  if position('(''repair'', ''svc'', ''veh'', ''inv'', ''sys'')' in v_def) = 0 then raise exception 'tk_audit changed: patch by hand'; end if;
  execute replace(v_def, '(''repair'', ''svc'', ''veh'', ''inv'', ''sys'')', '(''repair'', ''svc'', ''veh'', ''inv'', ''sys'', ''sec'')');
end $p$;
create trigger tk_admin_audit after insert or update or delete on public.sec_roles for each row execute function private.tk_admin_audit();
create trigger tk_admin_audit after insert or update or delete on public.sec_gates for each row execute function private.tk_admin_audit();
create trigger tk_admin_audit after insert or update or delete on public.sec_settings for each row execute function private.tk_admin_audit();

-- gate events kept 400 days
select cron.schedule('purge-sec-gate-events', '40 19 * * *', $c$ delete from public.sec_gate_events where at < now() - interval '400 days' $c$);
