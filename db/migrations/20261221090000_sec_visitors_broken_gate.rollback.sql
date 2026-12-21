-- Undo 20261221090000_sec_visitors_broken_gate.sql (restores the 20 Dec 2026 live definitions; visitor rows are lost).
select cron.unschedule('purge-sec-visitors');
drop policy if exists "sec visit photos read" on storage.objects;
drop function if exists public.sec_gate_broken(text, text);
drop function if exists public.sec_visitor_out(uuid, text);
drop function if exists public.sec_visitor_save(jsonb);
drop function if exists public.sec_meet_find(text);

create or replace function public.api_gate_check(p_key text, p_plate text, p_province text DEFAULT NULL::text, p_gate text DEFAULT NULL::text, p_dir text DEFAULT 'in'::text)
 returns jsonb language plpgsql security definer set search_path to ''
as $function$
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
end $function$;

drop function public.api_gate_list(text, timestamptz);
create function public.api_gate_list(p_key text, p_since timestamptz default null)
returns table(plate text, plate_norm text, province text, kind text, sticker integer, allow boolean, updated_at timestamptz)
language plpgsql security definer set search_path to ''
as $function$
declare v_client uuid; v_n int;
begin
  v_client := integration.check_key(p_key, 'gate:check');
  return query select v.plate_text, v.plate_norm, v.province, v.kind, v.sticker_no, v.status = 'active', v.updated_at
    from public.sec_vehicles v where v.status <> 'pending' and (p_since is null or v.updated_at >= p_since) order by v.updated_at;
  get diagnostics v_n = row_count;
  insert into integration.access_log (client_id, fn, rows_returned) values (v_client, 'api_gate_list', v_n);
end $function$;
revoke all on function public.api_gate_list(text, timestamptz) from public;
grant execute on function public.api_gate_list(text, timestamptz) to anon, authenticated;

create or replace function public.sec_gate_open(p_code text)
returns text language plpgsql security definer set search_path to ''
as $function$
begin
  if not private.sec_head() then raise exception 'เฉพาะหัวหน้างานรักษาความปลอดภัย' using errcode = '42501'; end if;
  update public.sec_gates set closed_from = null, closed_to = null, closed_note = null, alt_gate = null, by_name = private.sec_actor(), updated_at = now()
    where code = p_code and closed_to is not null;
  if not found then raise exception 'ประตูนี้ไม่ได้ปิดอยู่'; end if;
  return 'ok';
end $function$;

create or replace function private.sec_upload_ok(p_name text)
returns boolean language sql stable security definer set search_path to ''
as $function$
  select case
    when split_part(p_name, '/', 2) ~ '^move-[0-9a-z-]+\.jpg$' then
      coalesce(private.is_staff(), false)
      and array_length(string_to_array(p_name, '/'), 1) = 2
      and private.as_uuid(split_part(p_name, '/', 1)) is not null
      and not exists (select 1 from public.sec_move_requests m where m.id = private.as_uuid(split_part(p_name, '/', 1)))
      and not exists (select 1 from public.sec_vehicles v where v.id = private.as_uuid(split_part(p_name, '/', 1)))
      and (select count(*) from storage.objects o where o.bucket_id = 'sec-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 20
    else
      coalesce((select (v.owner_user = auth.uid() or private.sec_head()) and v.status in ('pending', 'active', 'suspended')
        and split_part(p_name, '/', 2) ~ '^car-[0-9a-z-]+\.jpg$'
        and (select count(*) from storage.objects o where o.bucket_id = 'sec-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 20
      from public.sec_vehicles v where v.id = private.as_uuid(split_part(p_name, '/', 1)) and array_length(string_to_array(p_name, '/'), 1) = 2), false)
  end $function$;

drop table if exists public.sec_visitors;
