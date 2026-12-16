-- งานรักษาความปลอดภัย · แจ้งย้ายรถ + ปิดประตู / บัตรผ่าน + จับคู่แท็บเล็ตป้อมยาม (16 Dec 2026, plan task 3)

-- ---------- move-car requests ----------
-- answers found / not_found only (never the owner's name or phone)
create or replace function public.sec_move_request(p jsonb) returns text language plpgsql security definer set search_path to '' as $$
declare v_norm text := private.sec_plate_norm(p ->> 'plate'); v_prov text := nullif(trim(coalesce(p ->> 'province', '')), '');
  v_place text := nullif(trim(coalesce(p ->> 'place', '')), ''); v_note text := nullif(trim(coalesce(p ->> 'note', '')), '');
  x public.sec_vehicles; v_id uuid; v_guard boolean;
begin
  if not private.is_staff() then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  if not private.sec_plate_ok(v_norm) then raise exception 'ทะเบียนรถไม่ถูกต้อง'; end if;
  if char_length(coalesce(v_place, '')) not between 1 and 100 then raise exception 'ระบุบริเวณที่จอด'; end if;
  if char_length(coalesce(v_note, '')) > 200 then raise exception 'หมายเหตุยาวเกินไป'; end if;
  if (select count(*) from public.sec_move_requests m where m.by_user = auth.uid() and m.at > now() - interval '1 hour') >= 5 then
    raise exception 'แจ้งย้ายรถได้ไม่เกิน 5 ครั้งต่อชั่วโมง'; end if;
  select * into x from public.sec_vehicles v where v.plate_norm = v_norm and v.status in ('active', 'suspended', 'pending')
    and (v_prov is null or v.province = v_prov) order by (v.status = 'active') desc, (v.owner_user is not null) desc limit 1;
  v_guard := x.owner_user is null;
  insert into public.sec_move_requests (vehicle_id, plate_norm, plate_text, place, note, by_user, by_name, to_guard)
  values (x.id, v_norm, coalesce(x.plate_text, left(trim(p ->> 'plate'), 20)), v_place, v_note, auth.uid(), private.sec_actor(), v_guard)
  returning id into v_id;
  if v_guard then
    perform private.sec_notify(private.sec_people('guard') || private.sec_people('head'), 'มีผู้ขอให้ช่วยตามเจ้าของรถ',
      coalesce(x.plate_text, left(trim(p ->> 'plate'), 20)) || ' · ' || v_place, '#/repair/sec/move/' || v_id, 'sec-move');
  else
    perform private.sec_notify(array[x.owner_user], 'มีผู้ขอให้ย้ายรถ', x.plate_text || ' · ' || v_place || coalesce(' · ' || v_note, ''),
      '#/repair/sec/move/' || v_id, 'sec-move');
  end if;
  return case when x.id is null then 'not_found' else 'found' end;
end $$;

create or replace function public.sec_move_action(p_id uuid, p_action text) returns text language plpgsql security definer set search_path to '' as $$
declare m public.sec_move_requests; v_owner uuid; v_ok boolean;
begin
  select * into m from public.sec_move_requests r where r.id = p_id for update;
  if not found then raise exception 'ไม่พบคำขอ'; end if;
  if m.status not in ('open', 'coming') then raise exception 'คำขอนี้ปิดแล้ว'; end if;
  select v.owner_user into v_owner from public.sec_vehicles v where v.id = m.vehicle_id;
  if p_action = 'cancel' then
    v_ok := m.by_user = auth.uid() or private.sec_head();
  elsif p_action in ('coming', 'done') then
    v_ok := v_owner = auth.uid() or private.sec_guard();
  else raise exception 'คำสั่งไม่ถูกต้อง';
  end if;
  if not coalesce(v_ok, false) then raise exception 'ไม่มีสิทธิ์' using errcode = '42501'; end if;
  if p_action = 'coming' and m.status <> 'open' then raise exception 'ตอบรับแล้ว'; end if;
  update public.sec_move_requests set status = case p_action when 'cancel' then 'cancelled' else p_action end,
    ack_at = case when p_action = 'coming' then now() else ack_at end,
    done_at = case when p_action in ('done', 'cancel') then now() else done_at end
  where id = p_id;
  if p_action <> 'cancel' then
    perform private.sec_notify(array[m.by_user], case p_action when 'coming' then 'เจ้าของรถกำลังไปย้ายรถ' else 'ย้ายรถแล้ว' end,
      coalesce(m.plate_text, m.plate_norm) || ' · ' || coalesce(m.place, ''), '#/repair/sec/move/' || p_id, 'sec-move-ack');
  end if;
  return 'ok';
end $$;

-- ---------- gate closure + digital pass ----------
-- a closure counts from one day before it starts (owners see their pass the day before) until it ends
create or replace function private.sec_closure_live() returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.sec_gates g where g.active and g.closed_to > now() and g.closed_from <= now() + interval '1 day') $$;
revoke all on function private.sec_closure_live() from public, anon, authenticated;

create or replace function public.sec_gate_close(p jsonb) returns text language plpgsql security definer set search_path to '' as $$
declare g public.sec_gates; v_from timestamptz; v_to timestamptz; v_note text := nullif(trim(coalesce(p ->> 'note', '')), ''); v_alt text := nullif(p ->> 'alt', '');
begin
  if not private.sec_head() then raise exception 'เฉพาะหัวหน้างานรักษาความปลอดภัย' using errcode = '42501'; end if;
  select * into g from public.sec_gates s where s.code = p ->> 'code' for update;
  if not found then raise exception 'ไม่พบประตู'; end if;
  begin v_from := (p ->> 'from')::timestamptz; v_to := (p ->> 'to')::timestamptz; exception when others then raise exception 'วันเวลาไม่ถูกต้อง'; end;
  if v_from is null or v_to is null or v_to <= v_from then raise exception 'เวลาสิ้นสุดต้องหลังเวลาเริ่ม'; end if;
  if v_to <= now() or v_to > now() + interval '120 days' then raise exception 'ปิดได้ไม่เกิน 120 วันข้างหน้า'; end if;
  if char_length(coalesce(v_note, '')) > 300 then raise exception 'หมายเหตุยาวเกินไป'; end if;
  if v_alt is not null and not exists (select 1 from public.sec_gates s where s.code = v_alt and s.active and s.code <> g.code) then raise exception 'ประตูที่ใช้แทนไม่ถูกต้อง'; end if;
  update public.sec_gates set closed_from = v_from, closed_to = v_to, closed_note = v_note, alt_gate = v_alt, by_name = private.sec_actor(), updated_at = now()
    where code = g.code;
  -- new pass codes every closure: screenshots of an earlier closure stop working
  update public.sec_vehicles set pass_code = encode(extensions.gen_random_bytes(12), 'hex') where status = 'active';
  perform private.sec_notify(array(select distinct v.owner_user from public.sec_vehicles v where v.status = 'active' and v.owner_user is not null),
    g.name || ' ปิดปรับปรุงชั่วคราว', 'ใช้บัตรผ่านออนไลน์ในเมนู รถของฉัน' || coalesce(' · ' || v_note, ''), '#/repair/sec/my', 'sec-gate-closed');
  return 'ok';
end $$;

create or replace function public.sec_gate_open(p_code text) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.sec_head() then raise exception 'เฉพาะหัวหน้างานรักษาความปลอดภัย' using errcode = '42501'; end if;
  update public.sec_gates set closed_from = null, closed_to = null, closed_note = null, alt_gate = null, by_name = private.sec_actor(), updated_at = now()
    where code = p_code and closed_to is not null;
  if not found then raise exception 'ประตูนี้ไม่ได้ปิดอยู่'; end if;
  return 'ok';
end $$;

-- the owner's passes while a closure is announced
create or replace function public.sec_my_passes() returns table (id uuid, kind text, plate_text text, province text, sticker_no int, owner_name text, dept text, pass_code text)
language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.is_staff() then raise exception 'เฉพาะบุคลากร' using errcode = '42501'; end if;
  if not private.sec_closure_live() then return; end if;
  return query select v.id, v.kind, v.plate_text, v.province, v.sticker_no, v.owner_name, v.dept, v.pass_code from public.sec_vehicles v
    where v.owner_user = auth.uid() and v.status = 'active' and v.pass_code is not null order by v.kind, v.plate_text;
end $$;

-- guard scans the QR
create or replace function public.sec_pass_check(p_code text, p_gate text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare x public.sec_vehicles; v_reason text;
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  if coalesce(p_code, '') !~ '^[0-9a-f]{24}$' then return jsonb_build_object('ok', false, 'reason', 'NOT_FOUND'); end if;
  if not private.sec_closure_live() then return jsonb_build_object('ok', false, 'reason', 'NO_CLOSURE'); end if;
  select * into x from public.sec_vehicles v where v.pass_code = p_code;
  v_reason := case when x.id is null then 'NOT_FOUND' when x.status = 'active' then 'OK' when x.status = 'suspended' then 'SUSPENDED' else 'PENDING' end;
  if x.id is not null then
    insert into public.sec_gate_events (gate, dir, plate_norm, province, result, reason, vehicle_id, source, by_user, by_name)
    values (left(p_gate, 20), 'in', x.plate_norm, x.province, case when v_reason = 'OK' then 'allow' else 'deny' end, 'PASS_' || v_reason, x.id, 'guard', auth.uid(), private.sec_actor());
  end if;
  return jsonb_build_object('ok', v_reason = 'OK', 'reason', v_reason, 'id', x.id, 'plate', x.plate_text, 'province', x.province, 'kind', x.kind,
    'sticker', x.sticker_no, 'owner_name', x.owner_name, 'dept', x.dept, 'photo', x.photo, 'at', now());
end $$;

-- ---------- shared guard tablet (pairs like the gate TV) ----------
alter table private.tv_pairs add column if not exists kind text not null default 'tv' check (kind in ('tv', 'guard'));

create or replace function public.sec_pair_approve(p_code text, p_name text) returns text language plpgsql security definer set search_path to '' as $$
declare n text := btrim(coalesce(p_name, '')); k text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  if not private.sec_head() then raise exception 'เฉพาะหัวหน้างาน / ผู้ดูแลงานรักษาความปลอดภัย' using errcode = '42501'; end if;
  if length(n) < 2 or length(n) > 60 then return 'name'; end if;
  update private.tv_pairs set name = n, kind = 'guard', approved_by = auth.uid(), approved_at = now()
   where code = k and approved_at is null and expires_at > now();
  if not found then return 'notfound'; end if;
  insert into private.tk_admin_log (by_user, by_name, service, action, detail) values (auth.uid(), private.sec_actor(), 'sec', 'จับคู่แท็บเล็ตป้อมยาม', left(n, 300));
  return 'ok';
end $$;

create or replace function private.sec_device_role() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.role = 'security' and exists (select 1 from private.tv_pairs t where t.user_id = new.id and t.kind = 'guard') then
    insert into public.sec_roles (user_id, role, by_name) values (new.id, 'guard', 'จับคู่เครื่อง') on conflict do nothing;
  end if;
  return null;
end $$;
revoke all on function private.sec_device_role() from public, anon, authenticated;
create trigger sec_device_role after insert on public.profiles for each row execute function private.sec_device_role();

-- remove a tablet's guard right (deleting the account is done in Student Life as before)
create or replace function public.sec_device_revoke(p_user uuid) returns text language plpgsql security definer set search_path to '' as $$
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแล' using errcode = '42501'; end if;
  delete from public.sec_roles where user_id = p_user and role = 'guard';
  if not found then raise exception 'ไม่พบเครื่อง'; end if;
  return 'ok';
end $$;

do $g$ declare f text; begin
  foreach f in array array['public.sec_move_request(jsonb)', 'public.sec_move_action(uuid,text)', 'public.sec_gate_close(jsonb)', 'public.sec_gate_open(text)',
    'public.sec_my_passes()', 'public.sec_pass_check(text,text)', 'public.sec_pair_approve(text,text)', 'public.sec_device_revoke(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;
