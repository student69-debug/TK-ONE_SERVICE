drop trigger if exists svc_after_hours_push on public.svc_bookings;
drop function if exists private.svc_after_hours_push();
drop function if exists private.svc_after_hours(public.svc_bookings);
