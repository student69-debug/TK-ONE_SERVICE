-- งานรักษาความปลอดภัย · API สำหรับคอมพิวเตอร์ไม้กั้น (16 Dec 2026, plan task 2)
-- The gate PC calls api_gate_check for every car with its own API key (scope gate:check only; cannot read students).
-- Keys are issued / listed / revoked by security admins (sec_admin) — Student Life's own api key page also lists them.

-- one answer for a plate; never returns a name
create or replace function public.api_gate_check(p_key text, p_plate text, p_province text default null, p_gate text default null, p_dir text default 'in')
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_client uuid; v_norm text := private.sec_plate_norm(p_plate); v_prov text := nullif(trim(coalesce(p_province, '')), '');
  x public.sec_vehicles; v_allow boolean := false; v_reason text; v_auto boolean;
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
    v_allow := v_reason = 'OK';
    select coalesce((s.value ->> 'auto_open')::boolean, true) into v_auto from public.sec_settings s where s.key = 'gate';
    if v_allow and not coalesce(v_auto, true) then v_allow := false; v_reason := 'SERVICE_OFF'; end if;
  end if;
  insert into public.sec_gate_events (gate, dir, plate_norm, province, result, reason, vehicle_id, source, by_client)
  values (left(p_gate, 20), coalesce(p_dir, 'in'), left(v_norm, 20), coalesce(x.province, left(v_prov, 40)),
    case when v_allow then 'allow' else 'deny' end, v_reason, x.id, 'api', v_client);
  insert into integration.access_log (client_id, fn, rows_returned) values (v_client, 'api_gate_check', case when v_allow then 1 else 0 end);
  return jsonb_build_object('allow', v_allow, 'reason', v_reason, 'sticker', x.sticker_no, 'kind', x.kind,
    'plate', coalesce(x.plate_text, left(p_plate, 20)), 'province', x.province, 'at', now());
end $$;

-- whole list for an offline copy on the gate PC (changes since p_since); never names
create or replace function public.api_gate_list(p_key text, p_since timestamptz default null)
returns table (plate text, plate_norm text, province text, kind text, sticker int, allow boolean, updated_at timestamptz)
language plpgsql security definer set search_path to '' as $$
declare v_client uuid; v_n int;
begin
  v_client := integration.check_key(p_key, 'gate:check');
  return query select v.plate_text, v.plate_norm, v.province, v.kind, v.sticker_no, v.status = 'active', v.updated_at
    from public.sec_vehicles v where v.status <> 'pending' and (p_since is null or v.updated_at >= p_since) order by v.updated_at;
  get diagnostics v_n = row_count;
  insert into integration.access_log (client_id, fn, rows_returned) values (v_client, 'api_gate_list', v_n);
end $$;
revoke all on function public.api_gate_check(text, text, text, text, text), public.api_gate_list(text, timestamptz) from public;
grant execute on function public.api_gate_check(text, text, text, text, text), public.api_gate_list(text, timestamptz) to anon, authenticated;

-- keys (security admin)
create or replace function public.sec_issue_gate_key(p_name text) returns table (client_id uuid, api_key text)
language plpgsql security definer set search_path to '' as $$
declare v_key text; v_id uuid;
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแลงานรักษาความปลอดภัย' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_name, ''))) not between 1 and 80 then raise exception 'ตั้งชื่อเครื่อง 1–80 ตัวอักษร'; end if;
  if (select count(*) from integration.app_clients c where 'gate:check' = any(c.scopes) and c.active) >= 10 then
    raise exception 'มีกุญแจที่ใช้งานอยู่ครบ 10 อันแล้ว ยกเลิกอันที่ไม่ใช้ก่อน'; end if;
  v_key := 'thk_' || encode(extensions.gen_random_bytes(24), 'hex');
  insert into integration.app_clients (name, key_prefix, key_hash, scopes)
  values ('ไม้กั้น · ' || btrim(p_name), left(v_key, 10), encode(extensions.digest(v_key, 'sha256'), 'hex'), array['gate:check'])
  returning id into v_id;
  insert into private.tk_admin_log (by_user, by_name, service, action, detail)
  values (auth.uid(), private.sec_actor(), 'sec', 'ออกกุญแจ API', left('ไม้กั้น · ' || btrim(p_name), 300));
  return query select v_id, v_key;
end $$;
create or replace function public.sec_list_gate_keys() returns table (id uuid, name text, key_prefix text, active boolean, created_at timestamptz, last_used_at timestamptz, calls_today bigint)
language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแลงานรักษาความปลอดภัย' using errcode = '42501'; end if;
  return query select c.id, c.name, c.key_prefix, c.active, c.created_at, c.last_used_at,
    (select count(*) from integration.access_log l where l.client_id = c.id and l.at >= date_trunc('day', now() at time zone 'Asia/Bangkok') at time zone 'Asia/Bangkok')
    from integration.app_clients c where 'gate:check' = any(c.scopes) order by c.active desc, c.created_at desc;
end $$;
create or replace function public.sec_revoke_gate_key(p_id uuid) returns text language plpgsql security definer set search_path to '' as $$
declare v_name text;
begin
  if not private.sec_admin() then raise exception 'เฉพาะผู้ดูแลงานรักษาความปลอดภัย' using errcode = '42501'; end if;
  update integration.app_clients set active = false where id = p_id and 'gate:check' = any(scopes) and active returning name into v_name;
  if v_name is null then raise exception 'ไม่พบกุญแจ'; end if;
  insert into private.tk_admin_log (by_user, by_name, service, action, detail) values (auth.uid(), private.sec_actor(), 'sec', 'ยกเลิกกุญแจ API', left(v_name, 300));
  return 'ok';
end $$;
do $g$ declare f text; begin
  foreach f in array array['public.sec_issue_gate_key(text)', 'public.sec_list_gate_keys()', 'public.sec_revoke_gate_key(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

-- integration.app_clients only knew Student Life scopes; the gate scope is added (the student APIs still require their own scopes)
alter table integration.app_clients drop constraint scopes_known;
alter table integration.app_clients add constraint scopes_known check (scopes <@ array['students:read', 'students:contact', 'staff:read', 'gate:check']);
