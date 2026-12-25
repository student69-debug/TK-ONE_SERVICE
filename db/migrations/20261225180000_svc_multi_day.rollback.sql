-- rollback of 20261225180000_svc_multi_day (sets must be split / cancelled first: members keep their own rows)
drop function if exists public.svc_series_save(jsonb);
drop function if exists public.svc_review(uuid, text, jsonb);
drop function if exists public.svc_decide(uuid, text, jsonb);
drop function if exists public.svc_cancel(uuid, text);
alter function private.svc_review_one(uuid, text, jsonb) set schema public;
alter function public.svc_review_one(uuid, text, jsonb) rename to svc_review;
alter function private.svc_decide_one(uuid, text, jsonb) set schema public;
alter function public.svc_decide_one(uuid, text, jsonb) rename to svc_decide;
alter function private.svc_cancel_one(uuid, text) set schema public;
alter function public.svc_cancel_one(uuid, text) rename to svc_cancel;
revoke all on function public.svc_review(uuid, text, jsonb), public.svc_decide(uuid, text, jsonb), public.svc_cancel(uuid, text) from public, anon;
grant execute on function public.svc_review(uuid, text, jsonb), public.svc_decide(uuid, text, jsonb), public.svc_cancel(uuid, text) to authenticated;

do $m$
declare d text := pg_get_functiondef('public.svc_save(jsonb)'::regprocedure);
  a1 text := $q$interval '7 days') then raise exception 'เวลาสิ้นสุดต้องหลังเวลาเริ่ม และไม่เกิน 7 วัน'$q$;
  b1 text := $q$interval '24 hours') then raise exception 'เวลาสิ้นสุดต้องหลังเวลาเริ่ม และไม่เกิน 24 ชั่วโมง'$q$;
  a2 text := $q$if x.layout_file is null and not exists (select 1 from public.svc_bookings o where x.series_id is not null and o.series_id = x.series_id and o.layout_file is not null) then raise$q$;
  b2 text := $q$if x.layout_file is null then raise$q$;
  a3 text := $q$doc_no = coalesce(doc_no, case when x.series_no > 1 then (select o.doc_no || '/' || x.series_no from public.svc_bookings o where o.series_id = x.series_id and o.series_no = 1 and o.doc_no is not null) end, private.svc_next_doc())$q$;
  b3 text := $q$doc_no = coalesce(doc_no, private.svc_next_doc())$q$;
begin
  if position(a1 in d) = 0 or position(a2 in d) = 0 or position(a3 in d) = 0 then raise exception 'svc_save: pattern not found'; end if;
  execute replace(replace(replace(d, a1, b1), a2, b2), a3, b3);
end $m$;

do $m$
declare d text := pg_get_functiondef('private.svc_run_checks(uuid)'::regprocedure);
  a2 text := $q$string_agg(distinct case when lower(v_span) + interval '1 day' < upper(v_span) then to_char(g.d, 'DD/MM') || ' ' else '' end || 'คาบ ' || s.period$q$;
  b2 text := $q$string_agg(distinct 'คาบ ' || s.period$q$;
  a3 text := $q$
            cross join lateral generate_series((lower(v_span) at time zone 'Asia/Bangkok')::date, ((upper(v_span) - interval '1 second') at time zone 'Asia/Bangkok')::date, interval '1 day') g(d)$q$;
  a4 text := $q$s.day = extract(isodow from g.d)::int$q$;
  b4 text := $q$s.day = v_dow$q$;
  a5 text := $q$tstzrange((g.d::date + p.starts) at time zone 'Asia/Bangkok', (g.d::date + p.ends) at time zone 'Asia/Bangkok', '[)')$q$;
  b5 text := $q$tstzrange((v_day + p.starts) at time zone 'Asia/Bangkok', (v_day + p.ends) at time zone 'Asia/Bangkok', '[)')$q$;
  a6 text := $q$if rm.tt_place is not null then$q$;
  b6 text := $q$if rm.tt_place is not null then
        v_dow := extract(isodow from v_day)::int;$q$;
begin
  if position(a2 in d) = 0 or position(a3 in d) = 0 or position(a4 in d) = 0 or position(a5 in d) = 0 then raise exception 'svc_run_checks: pattern not found'; end if;
  execute replace(replace(replace(replace(replace(d, a2, b2), a3, ''), a4, b4), a5, b5), a6, b6);
end $m$;

alter table public.svc_bookings drop constraint svc_bookings_check1;
alter table public.svc_bookings add constraint svc_bookings_check1 check ((ends_at - starts_at) <= interval '24 hours');
alter table public.svc_bookings drop constraint svc_bookings_series;
drop index if exists public.svc_bookings_series_idx;
alter table public.svc_bookings drop column series_no, drop column series_id;
