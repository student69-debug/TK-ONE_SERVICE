-- รถ: เบอร์โทรผู้ใช้รถ (owner, 22 Dec 2026: "การลงทะเบียนให้ใส่เบอร์โทรด้วย · ผมจะนำเข้าข้อมูลที่มีเบอร์โทร ด้วย").
-- Phone becomes required for new cars in 20261222091000 (after the site sends it, so an old cached page never fails).
-- sec_vehicles.phone = 10 digits from 0, read through the table's own RLS (owner, claimer, security / executive) — never in sec_find (every staff).
alter table public.sec_vehicles add column if not exists phone text;
alter table public.sec_vehicles drop constraint if exists sec_vehicles_phone_check;
alter table public.sec_vehicles add constraint sec_vehicles_phone_check check (phone is null or phone ~ '^0[0-9]{9}$');
grant select (phone) on public.sec_vehicles to authenticated;

-- "081-234-5678", "812345678" (Excel dropped the 0), "0812345678 / 02..." → first 10-digit number from 0, else null
create or replace function private.sec_phone(p text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text; m text;
begin
  for m in select (regexp_matches(coalesce(p, ''), '[0-9][0-9 .\-]{7,13}[0-9]', 'g'))[1] loop
    v := regexp_replace(m, '[^0-9]', '', 'g');
    if v ~ '^[1-9][0-9]{8}$' then v := '0' || v; end if;
    if v ~ '^0[0-9]{9}$' then return v; end if;
  end loop;
  return null;
end $$;
revoke all on function private.sec_phone(text) from public, anon, authenticated;

create or replace function public.sec_vehicle_save(p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_norm text := private.sec_plate_norm(p ->> 'plate'); v_prov text := trim(coalesce(p ->> 'province', ''));
  v_kind text := p ->> 'kind'; x public.sec_vehicles; v_head boolean := private.sec_head(); v_phone text := private.sec_phone(p ->> 'phone');
begin
  if not private.is_staff() then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  if v_kind not in ('car', 'moto') then raise exception 'เลือกประเภทรถ'; end if;
  if not private.sec_plate_ok(v_norm) then raise exception 'ทะเบียนรถไม่ถูกต้อง เช่น 1กข 1234 หรือ กข 1234'; end if;
  if not (v_prov = any(private.sec_provinces())) then raise exception 'เลือกจังหวัด'; end if;
  if nullif(trim(p ->> 'owner_name'), '') is not null and char_length(trim(p ->> 'owner_name')) not between 2 and 100 then raise exception 'ชื่อเจ้าของรถ 2–100 ตัวอักษร'; end if;
  if char_length(coalesce(p ->> 'note', '')) > 300 or char_length(coalesce(p ->> 'dept', '')) > 100 then raise exception 'ข้อความยาวเกินไป'; end if;
  if nullif(trim(coalesce(p ->> 'phone', '')), '') is not null and v_phone is null then raise exception 'เบอร์โทรต้องเป็นตัวเลข 10 หลัก ขึ้นต้นด้วย 0'; end if;
  if exists (select 1 from public.sec_vehicles v where v.plate_norm = v_norm and v.province = v_prov and v.status not in ('rejected', 'retired')
             and v.id is distinct from v_id) then
    raise exception 'ทะเบียนนี้มีในระบบแล้ว ถ้าเป็นรถของคุณ ใช้ปุ่ม "นี่คือรถของฉัน"';
  end if;
  if v_id is null then
    if (select count(*) from public.sec_vehicles v where v.by_user = auth.uid() and v.created_at > now() - interval '1 day') >= 10 then
      raise exception 'ลงทะเบียนได้วันละไม่เกิน 10 คัน'; end if;
    insert into public.sec_vehicles (owner_user, owner_name, dept, kind, plate_text, plate_norm, province, note, phone, status, source, by_user, by_name,
      sticker_no, decided_by, decided_name, decided_at)
    values (auth.uid(), private.sec_actor(), nullif(trim(p ->> 'dept'), ''), v_kind, left(trim(p ->> 'plate'), 20), v_norm, v_prov, nullif(trim(p ->> 'note'), ''), v_phone,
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
      owner_name = case when x.owner_user is not null
        then coalesce((select coalesce(nullif(pr.name, ''), pr.email) from public.profiles pr where pr.id = x.owner_user), x.owner_name)
        else coalesce(nullif(trim(p ->> 'owner_name'), ''), x.owner_name) end, dept = nullif(trim(p ->> 'dept'), ''), note = nullif(trim(p ->> 'note'), ''),
      phone = coalesce(v_phone, x.phone) where id = v_id;
  end if;
  return v_id;
end $$;

-- import: a phone column fills new cars and also updates the phone of cars already in the system (same plate + province)
create or replace function public.sec_import(p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_norm text; v_prov text; v_kind text; v_owner uuid; v_n int; v_add int := 0; v_exist int := 0; v_bad int := 0; v_match int := 0;
  v_sticker int; v_key text; v_ph text; v_phset int := 0; v_k int;
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแลงานรักษาความปลอดภัย' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 2000 then raise exception 'ไม่เกิน 2,000 แถว'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_norm := private.sec_plate_norm(r ->> 'plate'); v_prov := trim(coalesce(r ->> 'province', '')); v_kind := r ->> 'kind';
    v_ph := private.sec_phone(r ->> 'phone');
    if not private.sec_plate_ok(v_norm) or not (v_prov = any(private.sec_provinces())) or v_kind not in ('car', 'moto')
       or char_length(coalesce(r ->> 'name', '')) not between 1 and 100 then v_bad := v_bad + 1; continue; end if;
    if exists (select 1 from public.sec_vehicles v where v.plate_norm = v_norm and v.province = v_prov and v.status not in ('rejected', 'retired')) then
      v_exist := v_exist + 1;
      if v_ph is not null then
        update public.sec_vehicles v set phone = v_ph
          where v.plate_norm = v_norm and v.province = v_prov and v.status not in ('rejected', 'retired') and v.phone is distinct from v_ph;
        get diagnostics v_k = row_count; v_phset := v_phset + v_k;
      end if;
      continue;
    end if;
    v_key := private.repair_name_key(r ->> 'name'); v_owner := null;
    select count(*), min(p.id::text)::uuid into v_n, v_owner from public.profiles p
      where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive') and private.repair_name_key(p.name) = v_key and v_key <> '';
    if v_n <> 1 then v_owner := null; else v_match := v_match + 1; end if;
    v_sticker := case when coalesce(r ->> 'sticker', '') ~ '^[0-9]{1,5}$' and (r ->> 'sticker')::int > 0 then (r ->> 'sticker')::int end;
    insert into public.sec_vehicles (owner_user, owner_name, dept, kind, plate_text, plate_norm, province, sticker_no, phone, status, source, by_user, by_name,
      decided_by, decided_name, decided_at)
    values (v_owner, left(trim(r ->> 'name'), 100), left(nullif(trim(r ->> 'dept'), ''), 100), v_kind, left(trim(r ->> 'plate'), 20), v_norm, v_prov, v_sticker, v_ph,
      'active', 'import', auth.uid(), private.sec_actor(), auth.uid(), private.sec_actor(), now());
    v_add := v_add + 1;
    if v_ph is not null then v_phset := v_phset + 1; end if;
  end loop;
  return jsonb_build_object('added', v_add, 'existing', v_exist, 'bad', v_bad, 'matched', v_match, 'phones', v_phset);
end $$;

-- guard lookup also returns the phone (guards already read the table; for move-car calls)
drop function if exists public.sec_lookup(text, text);
create function public.sec_lookup(p_plate text, p_province text default null)
returns table(id uuid, kind text, plate_text text, province text, sticker_no integer, status text, owner_name text, dept text, photo text, phone text)
language plpgsql stable security definer set search_path = '' as $$
declare v_norm text := private.sec_plate_norm(p_plate);
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  return query select v.id, v.kind, v.plate_text, v.province, v.sticker_no, v.status, v.owner_name, v.dept, v.photo, v.phone from public.sec_vehicles v
    where v.status not in ('rejected', 'retired') and (v.plate_norm = v_norm or (char_length(v_norm) >= 3 and v.plate_norm like '%' || v_norm || '%'))
    order by (v.plate_norm = v_norm) desc, (v.province = coalesce(p_province, '')) desc, (v.status = 'active') desc limit 20;
end $$;
revoke all on function public.sec_lookup(text, text) from public, anon;
grant execute on function public.sec_lookup(text, text) to authenticated;
revoke all on function public.sec_vehicle_save(jsonb) from public, anon;
grant execute on function public.sec_vehicle_save(jsonb) to authenticated;
revoke all on function public.sec_import(jsonb) from public, anon;
grant execute on function public.sec_import(jsonb) to authenticated;
