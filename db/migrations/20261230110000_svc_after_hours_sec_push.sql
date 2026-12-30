-- งานรักษาความปลอดภัย is told automatically when a room booking outside school hours is approved or later cancelled
-- (owner, 30 Dec 2026: "ทำให้ระบบเด้งไปแจ้ง งานรักษาความปลอดภัย อัตโนมัติเมื่อมีการขอเปิดตึกวันหยุดหรือหลังเลิกเรียน").
-- Outside school hours = Saturday / Sunday, a day in private.tk_holidays, starts before 07:00 or ends after 16:30 (Bangkok).
-- Who: role guard + head in sec_roles (sec_people falls back to heads, then TK admins, while no guard account exists yet:
-- new guard accounts get the notices as soon as the admin gives them the guard role). Text has no phone / no student data.
-- Errors are swallowed (sec_notify), so an approval is never blocked by a push problem.
create or replace function private.svc_after_hours(b public.svc_bookings) returns boolean
language sql stable security definer set search_path = '' as $$
  select extract(isodow from b.starts_at at time zone 'Asia/Bangkok') in (6, 7)
      or extract(isodow from b.ends_at at time zone 'Asia/Bangkok') in (6, 7)
      or exists (select 1 from private.tk_holidays h
                 where h.day between (b.starts_at at time zone 'Asia/Bangkok')::date and (b.ends_at at time zone 'Asia/Bangkok')::date)
      or (b.starts_at at time zone 'Asia/Bangkok')::time < time '07:00'
      or (b.ends_at at time zone 'Asia/Bangkok')::time > time '16:30'
      or (b.ends_at at time zone 'Asia/Bangkok')::date > (b.starts_at at time zone 'Asia/Bangkok')::date $$;
revoke all on function private.svc_after_hours(public.svc_bookings) from public, anon, authenticated;

create or replace function private.svc_after_hours_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_room text; v_when text; v_day text; v_title text;
begin
  if new.status = 'approved' and old.status is distinct from 'approved' then v_title := 'ขอเปิดอาคารนอกเวลา';
  elsif new.status = 'cancelled' and old.status in ('approved', 'in_preparation', 'ready') then v_title := 'ยกเลิกการเปิดอาคารนอกเวลา';
  else return null; end if;
  if not private.svc_after_hours(new) then return null; end if;
  v_room := coalesce((select r.name from public.svc_rooms r where r.id = new.room_id), new.place_text, '');
  v_day := to_char(new.starts_at at time zone 'Asia/Bangkok', 'YYYY-MM-DD');
  v_when := to_char(new.starts_at at time zone 'Asia/Bangkok', 'DD/MM/YYYY HH24:MI') || '–' || to_char(new.ends_at at time zone 'Asia/Bangkok', 'HH24:MI');
  perform private.sec_notify(array(select distinct u from unnest(private.sec_people('guard') || private.sec_people('head')) u),
    v_title, left(coalesce(new.doc_no, '') || ' · ' || v_when || ' · ' || v_room || ' · ' || coalesce(new.attendees, 0) || ' คน · ผู้ขอ ' || coalesce(new.requester_name, ''), 300),
    '#/cal?m=' || left(v_day, 7) || '&d=' || v_day, 'svc-after-hours');
  return null;
end $$;
revoke all on function private.svc_after_hours_push() from public, anon, authenticated;
drop trigger if exists svc_after_hours_push on public.svc_bookings;
create trigger svc_after_hours_push after update of status on public.svc_bookings
  for each row execute function private.svc_after_hours_push();
