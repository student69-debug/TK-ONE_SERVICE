-- Round 25d (16 Dec 2026, owner item 4): one history page of what users and heads do in TK-ONE SERVICE (like Student Life's history table),
-- for TK-ONE admins only (sidebar ระบบ → ประวัติการใช้งาน).
-- Sources: repair_requests.log, veh_requests.log, svc_audit, inv_moves, and a new private.tk_admin_log filled by a trigger on the setting tables
-- (roles of the three services, rooms, loan equipment, vehicles, settings, service switches). Read only through tk_audit() (repair admin).

create table if not exists private.tk_admin_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  by_user uuid,
  by_name text,
  service text not null,
  action text not null,
  detail text,
  xid bigint default txid_current()
);
alter table private.tk_admin_log enable row level security;
revoke all on private.tk_admin_log from public, anon, authenticated;
create index if not exists tk_admin_log_at on private.tk_admin_log (at desc);

create or replace function private.tk_admin_audit()
 returns trigger language plpgsql security definer set search_path to ''
as $function$
declare v_row jsonb := to_jsonb(coalesce(new, old)); v_old jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end; v_svc text; v_what text; v_act text;
  v_who text; v_target text;
begin
  if auth.uid() is null then return null; end if;   -- system work (cron, migrations) is not a user action
  v_act := case tg_op when 'INSERT' then 'เพิ่ม' when 'DELETE' then 'ลบ' else 'แก้ไข' end;
  v_svc := case when tg_table_name like 'svc_%' then 'svc' when tg_table_name like 'veh_%' then 'veh' when tg_table_name = 'tk_switch' then 'sys' else 'repair' end;
  if tg_table_name in ('repair_roles', 'svc_roles', 'veh_roles') then
    select coalesce(nullif(p.name, ''), p.email) into v_target from public.profiles p where p.id = (v_row ->> 'user_id')::uuid;
    v_what := 'สิทธิ์ ' || coalesce(v_row ->> 'unit' || ' · ', '') || (v_row ->> 'role') || ' · ' || coalesce(v_target, '-');
    v_act := case tg_op when 'INSERT' then 'ให้สิทธิ์' when 'DELETE' then 'ถอนสิทธิ์' else 'แก้สิทธิ์' end;
  elsif tg_table_name = 'svc_rooms' then v_what := 'ห้อง ' || coalesce(v_row ->> 'name', '');
  elsif tg_table_name = 'svc_equipment' then v_what := 'อุปกรณ์ ' || coalesce(v_row ->> 'name', v_row ->> 'code', '');
  elsif tg_table_name = 'veh_vehicles' then v_what := 'รถ ' || coalesce(v_row ->> 'plate', '') || ' ' || coalesce(v_row ->> 'kind', '');
  elsif tg_table_name in ('svc_settings', 'veh_settings') then v_what := 'ตั้งค่า ' || coalesce(v_row ->> 'key', '');
  elsif tg_table_name = 'tk_switch' then
    v_what := 'สถานะบริการ: แจ้งซ่อม ' || case when (v_row ->> 'repair')::boolean then 'เปิด' else 'ปิด' end
      || ' · ห้องประชุม ' || case when (v_row ->> 'svc')::boolean then 'เปิด' else 'ปิด' end
      || ' · ขอใช้รถ ' || case when (v_row ->> 'veh')::boolean then 'เปิด' else 'ปิด' end
      || case when (v_row ->> 'maintenance')::boolean then ' · ปิดปรับปรุง' else '' end;
  else v_what := tg_table_name;
  end if;
  if tg_op = 'UPDATE' and v_old = v_row then return null; end if;
  -- svc / veh role saves delete every row and insert them again: a role removed and given back in the same save is no change
  if tg_op = 'INSERT' and tg_table_name in ('svc_roles', 'veh_roles') then
    delete from private.tk_admin_log where xid = txid_current() and action = 'ถอนสิทธิ์' and detail = left(v_what, 300);
    if found then return null; end if;
  end if;
  select coalesce(nullif(p.name, ''), p.email) into v_who from public.profiles p where p.id = auth.uid();
  insert into private.tk_admin_log (by_user, by_name, service, action, detail) values (auth.uid(), v_who, v_svc, v_act, left(v_what, 300));
  return null;
end $function$;
revoke all on function private.tk_admin_audit() from public, anon, authenticated;

do $mig$
declare t text;
begin
  foreach t in array array['public.repair_roles', 'public.svc_roles', 'public.veh_roles', 'public.svc_rooms', 'public.svc_equipment', 'public.svc_settings',
                           'public.veh_vehicles', 'public.veh_settings', 'private.tk_switch'] loop
    execute format('drop trigger if exists tk_admin_audit on %s', t);
    execute format('create trigger tk_admin_audit after insert or update or delete on %s for each row execute function private.tk_admin_audit()', t);
  end loop;
end $mig$;

-- the history list (100 a page, ≤ 62 days, Bangkok dates), TK-ONE admins only
create or replace function public.tk_audit(p_from date, p_to date, p_service text default null, p_q text default null, p_offset int default 0)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare v_from timestamptz; v_to timestamptz; v_q text := nullif(left(trim(coalesce(p_q, '')), 100), ''); v_total int; v_rows jsonb;
begin
  if not private.repair_has('admin') then raise exception 'เฉพาะผู้ดูแลระบบ TK-ONE' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 62 then raise exception 'ช่วงวันที่ไม่ถูกต้อง (ไม่เกิน 62 วัน)'; end if;
  if p_service is not null and p_service not in ('repair', 'svc', 'veh', 'inv', 'sys') then raise exception 'บริการไม่ถูกต้อง'; end if;
  if coalesce(p_offset, 0) < 0 or p_offset > 100000 then raise exception 'หน้าไม่ถูกต้อง'; end if;
  v_from := p_from::timestamp at time zone 'Asia/Bangkok'; v_to := (p_to + 1)::timestamp at time zone 'Asia/Bangkok';
  with ev as (
    select (e ->> 'at')::timestamptz at, coalesce(e ->> 'name', e ->> 'by') who, 'repair'::text service, r.doc_no, e ->> 'action' action, e ->> 'note' detail, r.id ref
      from public.repair_requests r, jsonb_array_elements(r.log) e
      where (p_service is null or p_service = 'repair') and r.updated_at >= v_from
    union all
    select (e ->> 'at')::timestamptz, e ->> 'by', 'veh', r.doc_no, e ->> 'action', e ->> 'note', r.id
      from public.veh_requests r, jsonb_array_elements(r.log) e
      where (p_service is null or p_service = 'veh') and r.updated_at >= v_from
    union all
    select a.at, a.actor_name, 'svc', b.doc_no, a.action, a.reason, a.booking_id
      from public.svc_audit a left join public.svc_bookings b on b.id = a.booking_id
      where (p_service is null or p_service = 'svc') and a.at >= v_from and a.at < v_to
    union all
    select m.at, m.by_name, 'inv', i.code, 'inv_' || m.kind, coalesce(i.name, '') || ' ' || m.qty || coalesce(' ' || i.unit, '') || coalesce(' · ' || m.note, ''), m.request_id
      from public.inv_moves m left join public.inv_items i on i.id = m.item_id
      where (p_service is null or p_service = 'inv') and m.at >= v_from and m.at < v_to
    union all
    select l.at, l.by_name, l.service, null, 'admin:' || l.action, l.detail, null
      from private.tk_admin_log l
      where (p_service is null or p_service = l.service or (p_service = 'sys' and l.service = 'sys')) and l.at >= v_from and l.at < v_to
  ), f as (
    select * from ev where at >= v_from and at < v_to
      and (v_q is null or strpos(lower(concat_ws(' ', who, doc_no, action, detail)), lower(v_q)) > 0)
  )
  select (select count(*) from f), coalesce((select jsonb_agg(jsonb_build_object('at', at, 'who', left(who, 120), 'service', service, 'doc_no', doc_no,
      'action', action, 'detail', left(detail, 300), 'ref', ref) order by at desc)
    from (select * from f order by at desc limit 100 offset coalesce(p_offset, 0)) p), '[]')
    into v_total, v_rows;
  return jsonb_build_object('total', v_total, 'rows', v_rows);
end $function$;
revoke all on function public.tk_audit(date, date, text, text, int) from public, anon;
grant execute on function public.tk_audit(date, date, text, text, int) to authenticated;
