-- Round 24 (14 Dec 2026, owner: "ปรับหน้าจัดการระบบ ให้ปิดการรับข้อมูล และหน้าต่างซ่อนจากเว็บไปเลย และเปิดใหม่ถึงแสดงขึ้นมา").
-- A service switched off on จัดการระบบ now refuses EVERY change by users, not only new requests:
-- no new request, no step on a request already in the flow (approve, assign, cancel, edit…). TK-ONE admins still pass (testing).
-- System work without a signed-in user (cron, service role) passes. Maintenance mode keeps its old rule (new requests refused).
create or replace function private.tk_gate() returns trigger language plpgsql security definer set search_path to ''
as $function$
declare v_on boolean; v_maint boolean; v_name text; v_new boolean;
begin
  if auth.uid() is null then return new; end if;
  if private.repair_has('admin') then return new; end if;
  select case tg_table_name when 'repair_requests' then s.repair when 'svc_bookings' then s.svc else s.veh end, s.maintenance
    into v_on, v_maint from private.tk_switch s where s.id = 1;
  v_name := case tg_table_name when 'repair_requests' then 'แจ้งซ่อม' when 'svc_bookings' then 'จองห้องประชุม' else 'ขอใช้รถ' end;
  if not coalesce(v_on, true) then raise exception 'งาน% ปิดให้บริการชั่วคราว', v_name using errcode = 'P0001'; end if;
  -- maintenance: only a NEW request (insert, or a draft / sent-back request being sent) is refused, as before
  v_new := tg_op = 'INSERT' or (old.status in ('draft', 'needs_revision') and new.status not in ('draft', 'needs_revision', 'cancelled'));
  if v_new and coalesce(v_maint, false) then raise exception 'ระบบปิดปรับปรุงชั่วคราว ยังไม่รับคำขอ' using errcode = 'P0001'; end if;
  return new;
end $function$;
revoke all on function private.tk_gate() from public, anon, authenticated;

drop trigger if exists tk_gate on public.repair_requests;
drop trigger if exists tk_gate on public.svc_bookings;
drop trigger if exists tk_gate on public.veh_requests;
create trigger tk_gate before insert or update on public.repair_requests for each row execute function private.tk_gate();
create trigger tk_gate before insert or update on public.svc_bookings for each row execute function private.tk_gate();
create trigger tk_gate before insert or update on public.veh_requests for each row execute function private.tk_gate();
