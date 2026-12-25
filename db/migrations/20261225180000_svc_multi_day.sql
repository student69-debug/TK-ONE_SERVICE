-- Room booking: one request over several days (owner, 25 Dec 2026: "อนุมัติ สร้างจองหลายวันและช่วงยาวต่อเนื่องได้เลย")
-- 1. long continuous span: one booking may last up to 7 days (was 24 hours)
-- 2. multi-day set: 2-10 bookings with the same details on different days share series_id;
--    the set is created / submitted with svc_series_save, and review / decide / cancel on one member
--    apply to every open member of the set (doc numbers EV-2569-0001, EV-2569-0001/2, ...)
-- 3. timetable check covers every day of the span
-- rollback: 20261225180000_svc_multi_day.rollback.sql

alter table public.svc_bookings add column if not exists series_id uuid, add column if not exists series_no int;
alter table public.svc_bookings add constraint svc_bookings_series check ((series_id is null) = (series_no is null) and (series_no is null or series_no between 1 and 10));
create index if not exists svc_bookings_series_idx on public.svc_bookings (series_id) where series_id is not null;
alter table public.svc_bookings drop constraint svc_bookings_check1;
alter table public.svc_bookings add constraint svc_bookings_check1 check ((ends_at - starts_at) <= interval '7 days');

-- svc_save: 7 days, plan file of the set counts, doc number of the set
do $m$
declare d text := pg_get_functiondef('public.svc_save(jsonb)'::regprocedure);
  a1 text := $q$interval '24 hours') then raise exception 'เวลาสิ้นสุดต้องหลังเวลาเริ่ม และไม่เกิน 24 ชั่วโมง'$q$;
  b1 text := $q$interval '7 days') then raise exception 'เวลาสิ้นสุดต้องหลังเวลาเริ่ม และไม่เกิน 7 วัน'$q$;
  a2 text := $q$if x.layout_file is null then raise$q$;
  b2 text := $q$if x.layout_file is null and not exists (select 1 from public.svc_bookings o where x.series_id is not null and o.series_id = x.series_id and o.layout_file is not null) then raise$q$;
  a3 text := $q$doc_no = coalesce(doc_no, private.svc_next_doc())$q$;
  b3 text := $q$doc_no = coalesce(doc_no, case when x.series_no > 1 then (select o.doc_no || '/' || x.series_no from public.svc_bookings o where o.series_id = x.series_id and o.series_no = 1 and o.doc_no is not null) end, private.svc_next_doc())$q$;
begin
  if position(a1 in d) = 0 or position(a2 in d) = 0 or position(a3 in d) = 0 then raise exception 'svc_save: pattern not found'; end if;
  d := replace(replace(replace(d, a1, b1), a2, b2), a3, b3);
  execute d;
end $m$;

-- svc_run_checks: timetable for every day of the span
do $m$
declare d text := pg_get_functiondef('private.svc_run_checks(uuid)'::regprocedure);
  a1 text := $q$v_dow := extract(isodow from v_day)::int;$q$;
  a2 text := $q$string_agg(distinct 'คาบ ' || s.period$q$;
  b2 text := $q$string_agg(distinct case when lower(v_span) + interval '1 day' < upper(v_span) then to_char(g.d, 'DD/MM') || ' ' else '' end || 'คาบ ' || s.period$q$;
  a3 text := $q$from public.tt_slots s join public.tt_periods p on p.year = s.year and p.term = s.term and p.period = s.period$q$;
  b3 text := $q$from public.tt_slots s join public.tt_periods p on p.year = s.year and p.term = s.term and p.period = s.period
            cross join lateral generate_series((lower(v_span) at time zone 'Asia/Bangkok')::date, ((upper(v_span) - interval '1 second') at time zone 'Asia/Bangkok')::date, interval '1 day') g(d)$q$;
  a4 text := $q$s.day = v_dow$q$;
  b4 text := $q$s.day = extract(isodow from g.d)::int$q$;
  a5 text := $q$tstzrange((v_day + p.starts) at time zone 'Asia/Bangkok', (v_day + p.ends) at time zone 'Asia/Bangkok', '[)')$q$;
  b5 text := $q$tstzrange((g.d::date + p.starts) at time zone 'Asia/Bangkok', (g.d::date + p.ends) at time zone 'Asia/Bangkok', '[)')$q$;
begin
  if position(a1 in d) = 0 or position(a2 in d) = 0 or position(a3 in d) = 0 or position(a4 in d) = 0 or position(a5 in d) = 0 then raise exception 'svc_run_checks: pattern not found'; end if;
  d := replace(replace(replace(replace(replace(d, a1, ''), a2, b2), a3, b3), a4, b4), a5, b5);
  execute d;
end $m$;

-- review / decide / cancel: the old bodies become private *_one, public wrappers repeat them for the whole set
alter function public.svc_review(uuid, text, jsonb) rename to svc_review_one;
alter function public.svc_review_one(uuid, text, jsonb) set schema private;
alter function public.svc_decide(uuid, text, jsonb) rename to svc_decide_one;
alter function public.svc_decide_one(uuid, text, jsonb) set schema private;
alter function public.svc_cancel(uuid, text) rename to svc_cancel_one;
alter function public.svc_cancel_one(uuid, text) set schema private;
revoke all on function private.svc_review_one(uuid, text, jsonb), private.svc_decide_one(uuid, text, jsonb), private.svc_cancel_one(uuid, text) from public, anon, authenticated;

create function public.svc_review(p_id uuid, p_unit text, p jsonb)
returns text language plpgsql security definer set search_path = '' as $f$
declare v text; v_sid uuid; o record;
begin
  v := private.svc_review_one(p_id, p_unit, p);
  select b.series_id into v_sid from public.svc_bookings b where b.id = p_id;
  if v_sid is not null then
    for o in select b.id from public.svc_bookings b where b.series_id = v_sid and b.id <> p_id and b.status in ('pending_review', 'ready_for_approval') order by b.series_no loop
      if p_unit = any (private.svc_booking_units(o.id)) then perform private.svc_review_one(o.id, p_unit, p); end if;
    end loop;
  end if;
  return v;
end $f$;

create function public.svc_decide(p_id uuid, p_action text, p jsonb default '{}'::jsonb)
returns text language plpgsql security definer set search_path = '' as $f$
declare v text; v_sid uuid; o record;
begin
  v := private.svc_decide_one(p_id, p_action, p);
  select b.series_id into v_sid from public.svc_bookings b where b.id = p_id;
  if v_sid is not null and p_action in ('approve', 'reject', 'revise', 'info', 'modify') then
    for o in select b.id from public.svc_bookings b where b.series_id = v_sid and b.id <> p_id and b.status in ('pending_review', 'ready_for_approval') order by b.series_no loop
      perform private.svc_decide_one(o.id, p_action, p);
    end loop;
  end if;
  return v;
end $f$;

create function public.svc_cancel(p_id uuid, p_note text default null)
returns text language plpgsql security definer set search_path = '' as $f$
declare v text; v_sid uuid; o record;
begin
  v := private.svc_cancel_one(p_id, p_note);
  select b.series_id into v_sid from public.svc_bookings b where b.id = p_id;
  if v_sid is not null then
    for o in select b.id from public.svc_bookings b where b.series_id = v_sid and b.id <> p_id and b.status not in ('done', 'rejected', 'cancelled') order by b.series_no loop
      perform private.svc_cancel_one(o.id, p_note);
    end loop;
  end if;
  return v;
end $f$;

-- create / save / submit a set: p = the usual svc_save fields + series_id + items [{id, starts_at, ends_at}] (2-10, different days) + submit
create function public.svc_series_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $f$
declare v_sid uuid; v_submit boolean := coalesce((p ->> 'submit')::boolean, false); v_n int; v_ids uuid[]; v_i int := 0; e jsonb; v_id uuid; b public.svc_bookings;
  v_base jsonb; v_out jsonb := '[]';
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  begin v_sid := (p ->> 'series_id')::uuid; exception when others then raise exception 'รหัสชุดคำขอไม่ถูกต้อง'; end;
  if v_sid is null then raise exception 'รหัสชุดคำขอไม่ถูกต้อง'; end if;
  if jsonb_typeof(p -> 'items') <> 'array' then raise exception 'เลือกวันที่ของชุดคำขอ'; end if;
  v_n := jsonb_array_length(p -> 'items');
  if v_n not between 2 and 10 then raise exception 'จองหลายวันได้ 2–10 วันต่อคำขอ'; end if;
  begin
    select array_agg((x ->> 'id')::uuid order by i) into v_ids from jsonb_array_elements(p -> 'items') with ordinality t(x, i);
    if (select count(distinct (((x ->> 'starts_at')::timestamptz) at time zone 'Asia/Bangkok')::date) from jsonb_array_elements(p -> 'items') x) <> v_n then raise exception 'dup'; end if;
    if exists (select 1 from jsonb_array_elements(p -> 'items') x where ((x ->> 'ends_at')::timestamptz at time zone 'Asia/Bangkok')::date <> ((x ->> 'starts_at')::timestamptz at time zone 'Asia/Bangkok')::date) then raise exception 'span'; end if;
  exception when others then raise exception 'วันที่ของชุดคำขอไม่ถูกต้อง (แต่ละวันต้องไม่ซ้ำกัน และเริ่ม–จบในวันเดียวกัน)'; end;
  if array_position(v_ids, null) is not null or (select count(distinct u) from unnest(v_ids) u) <> v_n then raise exception 'รหัสคำขอไม่ถูกต้อง'; end if;
  -- rows that exist must be this caller's members of this set; nothing else may be taken over
  if exists (select 1 from public.svc_bookings o where o.id = any (v_ids) and (o.requester_id <> auth.uid() or o.series_id is distinct from v_sid)) then raise exception 'คำขอนี้ไม่ใช่ชุดของคุณ' using errcode = '42501'; end if;
  -- members dropped from the set while still drafts are closed
  for b in select * from public.svc_bookings o where o.series_id = v_sid and o.requester_id = auth.uid() and not (o.id = any (v_ids)) loop
    if b.status <> 'draft' then raise exception 'คำขอในชุดนี้ส่งแล้ว แก้วันที่ทีละรายการ'; end if;
    update public.svc_bookings set status = 'cancelled', series_id = null, series_no = null, updated_at = now() where id = b.id;
    update public.svc_holds set state = 'released' where booking_id = b.id;
    perform private.svc_log(b.id, 'cancel', 'draft', 'cancelled', 'นำออกจากชุดคำขอหลายวัน');
  end loop;
  v_base := p - 'items' - 'series_id' - 'submit';
  -- pass 1: every member saved (draft or its current state), set columns stamped
  for e in select x from jsonb_array_elements(p -> 'items') with ordinality t(x, i) order by i loop
    v_i := v_i + 1; v_id := v_ids[v_i];
    perform public.svc_save((case when v_i = 1 then v_base else v_base - 'layout_file' - 'layout_name' end)
      || jsonb_build_object('id', v_id, 'starts_at', e ->> 'starts_at', 'ends_at', e ->> 'ends_at', 'submit', false));
    update public.svc_bookings set series_id = v_sid, series_no = v_i where id = v_id and (series_id is distinct from v_sid or series_no is distinct from v_i);
  end loop;
  -- pass 2: submit in order (member 1 gets the number, the rest follow it)
  if v_submit then
    for v_i in 1 .. v_n loop
      select * into b from public.svc_bookings where id = v_ids[v_i];
      if b.status in ('draft', 'needs_revision', 'info_requested') then
        perform public.svc_save((v_base - 'layout_file' - 'layout_name') || jsonb_build_object('id', b.id, 'starts_at', b.starts_at, 'ends_at', b.ends_at, 'submit', true));
      end if;
    end loop;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'doc_no', o.doc_no, 'status', o.status, 'series_no', o.series_no) order by o.series_no), '[]') into v_out
    from public.svc_bookings o where o.series_id = v_sid;
  return jsonb_build_object('series_id', v_sid, 'items', v_out);
end $f$;

revoke all on function public.svc_review(uuid, text, jsonb), public.svc_decide(uuid, text, jsonb), public.svc_cancel(uuid, text), public.svc_series_save(jsonb) from public, anon;
grant execute on function public.svc_review(uuid, text, jsonb), public.svc_decide(uuid, text, jsonb), public.svc_cancel(uuid, text), public.svc_series_save(jsonb) to authenticated;
