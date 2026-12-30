-- ปฏิทินโรงเรียน: one call per month instead of three (owner, 30 Dec 2026: "ทำข้อปฏิทิน ห้อง รถ คำขอเดียวเลย").
-- SECURITY INVOKER wrapper: each part runs the existing definer RPC with its own checks (tk_cal / svc_calendar / veh_calendar),
-- so nobody sees more than today. A part the caller may not use (app off, no right) comes back as null, never an error for the whole call.
-- Only the columns the calendar page draws, and no rejected / cancelled / draft rows (smaller answer).
create or replace function public.tk_cal_month(p_from date, p_to date, p_rooms boolean default true, p_veh boolean default true)
returns jsonb language plpgsql stable security invoker set search_path = '' as $$
declare v_cal jsonb; v_room jsonb; v_veh jsonb;
begin
  v_cal := public.tk_cal(p_from, p_to);           -- raises for non-staff / bad range, like today
  if p_rooms then
    begin
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'room_id', c.room_id, 'title', c.title, 'status', c.status,
        'starts_at', c.starts_at, 'ends_at', c.ends_at, 'mine', c.mine) order by c.starts_at), '[]')
        into v_room from public.svc_calendar(p_from, p_to) c where c.status not in ('rejected', 'cancelled', 'draft');
    exception when others then v_room := null; end;
  end if;
  if p_veh then
    begin
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'destination', c.destination, 'status', c.status,
        'starts_at', c.starts_at, 'ends_at', c.ends_at, 'mine', c.mine) order by c.starts_at), '[]')
        into v_veh from public.veh_calendar(p_from, p_to) c where c.share_of is null and c.status not in ('rejected', 'cancelled', 'draft');
    exception when others then v_veh := null; end;
  end if;
  return jsonb_build_object('cal', v_cal, 'rooms', v_room, 'veh', v_veh);
end $$;
revoke all on function public.tk_cal_month(date, date, boolean, boolean) from public, anon;
grant execute on function public.tk_cal_month(date, date, boolean, boolean) to authenticated;
