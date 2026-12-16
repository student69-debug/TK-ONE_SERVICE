-- Round 25c (16 Dec 2026, owner item 1.3): vehicle allocation rules.
--  * a vehicle with a trip in the slot can't be given again (exclusion constraint on veh_holds — already there);
--  * a shared ride (ทางผ่าน / ไปทางเดียวกัน) must lie INSIDE the host trip's time and fit the seats left;
--  * new officer action no_car = "จัดรถไม่ได้" with a reason → back to the requester (change time / another way);
--  * when a host trip leaves (cancelled / rejected / sent back), its riders go back to the vehicle unit to be allocated again.

do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('public.veh_action(uuid,text,jsonb)'::regprocedure);
  -- shared: inside the host span
  n := replace(d, 'if not (tstzrange(h.starts_at, h.ends_at) && tstzrange(x.starts_at, x.ends_at)) then raise exception ''เวลาไม่ตรงกับเที่ยวรถที่เลือก''; end if;',
    'if not (tstzrange(x.starts_at, x.ends_at) <@ tstzrange(h.starts_at, h.ends_at)) then raise exception ''เวลาเดินทางต้องอยู่ภายในเวลาของเที่ยวรถที่รวม (% – %)'', private.svc_bkk(h.starts_at), private.svc_bkk(h.ends_at); end if;');
  -- no_car: a new branch before the deputy step
  n := replace(n, '  elsif p_action in (''deputy_ok'', ''deputy_no'') then',
    '  elsif p_action = ''no_car'' then' || chr(10) ||
    '    if not (private.veh_has(''officer'') or private.veh_admin()) then raise exception ''เฉพาะงานยานพาหนะ'' using errcode = ''42501''; end if;' || chr(10) ||
    '    if x.status not in (''pending_officer'', ''pending_deputy'') then raise exception ''คำขอไม่ได้รองานยานพาหนะ''; end if;' || chr(10) ||
    '    if char_length(coalesce(v_note, '''')) < 3 then raise exception ''ระบุเหตุผลที่จัดรถไม่ได้''; end if;' || chr(10) ||
    '    delete from public.veh_holds where request_id = p_id;' || chr(10) ||
    '    update public.veh_requests set status = ''needs_revision'', message = ''งานยานพาหนะจัดรถให้ไม่ได้: '' || v_note, head_sign = null, head_at = null, officer_sign = null, officer_at = null, officer_id = null, officer_name = null,' || chr(10) ||
    '      mode = null, vehicle_id = null, driver_user = null, driver_name = null, driver_phone = null, trip_mode = null, share_of = null where id = p_id;' || chr(10) ||
    '    perform private.veh_log(p_id, ''no_car'', v_note); perform private.veh_notify(array[x.requester_id], ''งานยานพาหนะจัดรถให้ไม่ได้ (ดูเหตุผล แก้วันเวลา แล้วส่งใหม่)'', p_id, ''veh-nocar''); v_to := ''needs_revision'';' || chr(10) || chr(10) ||
    '  elsif p_action in (''deputy_ok'', ''deputy_no'') then');
  if n = d or position('<@ tstzrange(h.starts_at' in n) = 0 or position('''no_car''' in n) = 0 then raise exception 'veh_action pattern not found'; end if;
  execute n;
end $mig$;

-- riders follow their host
create or replace function private.veh_host_left()
 returns trigger language plpgsql security definer set search_path to ''
as $function$
declare r record;
begin
  if new.status is not distinct from old.status or new.status not in ('cancelled', 'rejected', 'needs_revision') then return null; end if;
  for r in select o.id, o.requester_id from public.veh_requests o
      where o.share_of = new.id and o.status in ('pending_deputy', 'pending_director', 'approved') loop
    update public.veh_requests set status = 'pending_officer', share_of = null, vehicle_id = null, driver_user = null, driver_name = null, driver_phone = null, trip_mode = null,
      mode = null, officer_sign = null, officer_at = null, officer_id = null, officer_name = null, deputy_ok = null, deputy_note = null, deputy_id = null, deputy_name = null,
      deputy_sign = null, deputy_at = null, director_ok = null, director_note = null, director_at = null, director_by = null,
      message = 'เที่ยวรถที่รวมไว้ (' || coalesce(new.doc_no, '-') || ') ถูกยกเลิก / ส่งกลับ งานยานพาหนะต้องจัดรถใหม่' where id = r.id;
    perform private.veh_log(r.id, 'host_left', 'เที่ยวรถที่รวม ' || coalesce(new.doc_no, '-') || ' ออกจากคิว');
    perform private.veh_notify(private.veh_people('officer') || r.requester_id, 'เที่ยวรถที่รวมไว้ถูกยกเลิก ต้องจัดรถใหม่', r.id, 'veh-host-left');
  end loop;
  return null;
end $function$;
revoke all on function private.veh_host_left() from public, anon, authenticated;
drop trigger if exists veh_host_left on public.veh_requests;
create trigger veh_host_left after update of status on public.veh_requests for each row execute function private.veh_host_left();
