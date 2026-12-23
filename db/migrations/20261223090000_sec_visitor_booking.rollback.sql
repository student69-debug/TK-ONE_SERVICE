-- Rollback of 20261223090000_sec_visitor_booking.sql (bookings are deleted; walk-in visitors stay).
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.api_gate_check(text,text,text,text,text)'::regprocedure) into d;
  n := replace(d, ' and (w.valid_from is null or w.valid_from <= now())', '');
  n := regexp_replace(n, 'if v_allow and s\.id is not null and coalesce\(p_dir, ''in''\) = ''in'' and s\.arrived_at is null then.*?end if;\s*end if;\s*', '', 's');
  if n = d then raise exception 'rollback api_gate_check failed'; end if;
  execute n;
  select pg_get_functiondef('public.api_gate_list(text,timestamptz)'::regprocedure) into d;
  n := replace(d, ' and (w.valid_from is null or w.valid_from <= now())', '');
  if n = d then raise exception 'rollback api_gate_list failed'; end if;
  execute n;
  select pg_get_functiondef('public.sec_visitor_save(jsonb)'::regprocedure) into d;
  n := replace(d, ' and (s.valid_from is null or s.valid_from <= now())', '');
  if n = d then raise exception 'rollback sec_visitor_save failed'; end if;
  execute n;
end $$;
-- sec_notify keeps "is distinct from" (it only fixes notices from anon callers; the old text dropped every receiver there).
drop function public.sec_visitor_book(jsonb);
drop function public.sec_visitor_cancel(uuid);
delete from public.sec_visitors where booked;
drop index public.sec_visitors_booked_by;
alter table public.sec_visitors drop constraint sec_visitors_window,
  drop column valid_from, drop column booked, drop column arrived_at, drop column cancelled_at;
