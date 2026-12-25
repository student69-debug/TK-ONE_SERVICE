-- Rollback of 20261225090000_fs_rules_timetable_summary + 20261225093000_fs_tt_last_fast (5S round 48).
-- Puts back the functions as they were on 25 Dec 2026 before the change. Data is not touched.

do $$
declare v_old text := pg_get_functiondef('public.fs_submit(jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old, $b$if not private.fs_admin() and ((coalesce(private.my_role(), '') = 'parent') <> (v_kind = 'area')) then
raise exception '%', case when v_kind = 'area' then 'เขตพื้นที่ให้นักเรียนทีมงานตรวจ' else 'นักเรียนทีมงานตรวจได้เฉพาะเขตพื้นที่' end using errcode = '42501'; end if;
$b$, '');
  if v_new = v_old then raise exception 'fs_submit: block not found'; end if;
  execute v_new;
end $$;

-- fs_team_save: remove the two kind rules (students only areas / staff only rooms)
do $$
declare v_old text := pg_get_functiondef('public.fs_team_save(uuid, uuid, jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(replace(v_old,
    $a$if v_role = 'parent' and v_el.kd is distinct from 'area' then raise exception 'นักเรียนทีมงานตรวจได้เฉพาะเขตพื้นที่'; end if;
$a$, ''),
    $a$if v_role <> 'parent' and v_el.kd is distinct from 'room' then raise exception 'บุคลากรตรวจได้เฉพาะห้องเรียน (เขตพื้นที่ให้นักเรียนทีมงานตรวจ และผู้ดูแล 5ส. ยืนยัน)'; end if;
$a$, '');
  if v_new = v_old then raise exception 'fs_team_save: rules not found'; end if;
  execute v_new;
end $$;

-- original definitions, copied from 20261220130000_fs_inspect.sql / 20261220140000_fs_reports.sql
create or replace function public.fs_board(p_kind text, p_grp text, p_day date) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_term uuid := private.fs_term();
begin
  if not private.fs_on() or not coalesce(private.fs_can_grp(v_term, p_kind, p_grp, 'inspector'), false) then raise exception 'คุณไม่ได้ดูแลส่วนนี้' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('place_id', p.id, 'code', p.code, 'detail', p.detail,
      'keepers', coalesce((select jsonb_agg(distinct k.name) from public.fs_keepers k where k.place_id = p.id), '[]'),
      'last', coalesce((select jsonb_agg(l.name order by l.name) from public.fs_last_teachers l where l.place_id = p.id and l.dow = extract(isodow from p_day)::int), '[]'),
      'report', (select jsonb_build_object('id', r.id, 'version', r.version, 'issues', r.issues, 'photo_wide', r.photo_wide, 'photo_close', r.photo_close, 'note', r.note, 'status', r.status,
          'by_name', r.by_name, 'mine', r.by_user = auth.uid(), 'reason', case when r.status in ('returned', 'cancelled') then r.log -> -1 ->> 'reason' end)
        from public.fs_reports r where r.place_id = p.id and r.day = p_day)) order by p.code)
    from public.fs_places p where p.term_id = v_term and p.kind = p_kind and p.grp = p_grp and p.active), '[]');
end $$;

create or replace function private.fs_copy_people(p_report uuid) returns void language sql volatile security definer set search_path to '' as $$
  insert into public.fs_report_people (report_id, as_role, user_id, name)
  select r.id, case pl.kind when 'area' then 'advisor' else 'keeper' end, (array_agg(k.user_id) filter (where k.user_id is not null))[1], k.name
    from public.fs_reports r join public.fs_places pl on pl.id = r.place_id join public.fs_keepers k on k.place_id = r.place_id where r.id = p_report group by r.id, pl.kind, k.name
  union all
  select r.id, 'last', l.user_id, l.name from public.fs_reports r join public.fs_last_teachers l on l.place_id = r.place_id and l.dow = extract(isodow from r.day)::int where r.id = p_report
  on conflict do nothing $$;

create or replace function private.fs_check(p_place public.fs_places, p_day date, p_issues jsonb, p_note text, p_wide text, p_close text, p_old text[]) returns text[]
 language plpgsql stable security definer set search_path to '' as $$
declare v_out text[]; v_path text; v_kind text; v_lbl text := private.fs_place_th(p_place.kind, p_place.code);
begin
  if jsonb_typeof(coalesce(p_issues, '[]')) <> 'array' then raise exception 'รายการตรวจไม่ถูกต้อง'; end if;
  if exists (select 1 from jsonb_array_elements_text(coalesce(p_issues, '[]')) e where e.value not in ('dirty', 'light', 'fan', 'ac', 'tv')) then raise exception 'รายการตรวจไม่ถูกต้อง'; end if;
  v_out := array(select k.v from unnest(array['dirty', 'light', 'fan', 'ac', 'tv']) with ordinality k(v, n) where p_issues ? k.v order by k.n);
  if p_place.kind = 'area' and not (v_out <@ array['dirty']) then raise exception 'เขตพื้นที่มีเฉพาะรายการ ไม่สะอาด'; end if;
  if char_length(coalesce(p_note, '')) > 500 then raise exception '%: หมายเหตุยาวเกินไป', v_lbl; end if;
  if 'dirty' = any (v_out) and (p_wide is null or p_close is null) then raise exception '%: ไม่สะอาดต้องมีรูป 2 รูป (มุมกว้างและมุมแคบ)', v_lbl; end if;
  if p_wide = p_close then raise exception '%: รูปมุมกว้างและมุมแคบต้องเป็นคนละรูป', v_lbl; end if;
  foreach v_kind in array array['wide', 'close'] loop
    v_path := case v_kind when 'wide' then p_wide else p_close end;
    continue when v_path is null or v_path = any (coalesce(p_old, '{}'));
    if v_path !~ ('^' || p_place.id || '/' || to_char(p_day, 'YYYYMMDD') || '-' || v_kind || '-[0-9]{1,16}\.jpg$')
      or not exists (select 1 from storage.objects o where o.bucket_id = 'fives-files' and o.name = v_path and o.owner = auth.uid()) then
      raise exception '%: ไม่พบรูปที่แนบ กรุณาถ่ายใหม่', v_lbl; end if;
  end loop;
  return v_out;
end $$;

create or replace function public.fs_report(p_type text, p jsonb) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_all boolean; v_kind text := p ->> 'kind'; v_grp text := nullif(p ->> 'grp', ''); v_from date; v_to date; v_terms uuid[]; v_rows jsonb; v_head jsonb;
begin
  v_all := private.fs_on() and (private.fs_admin() or coalesce(private.my_role() = 'executive', false));
  if p_type = 'month' then
    if v_kind is null or v_kind not in ('room', 'area') then raise exception 'เลือกห้องเรียนหรือเขตพื้นที่'; end if;
    if not v_all and not (private.fs_on() and coalesce(private.is_staff(), false) and exists (select 1 from public.fs_team m where m.user_id = auth.uid() and m.role = 'head' and m.term_id = private.fs_term() and m.kind = v_kind and m.grp = v_grp)) then
      raise exception 'ดูรายงานได้เฉพาะส่วนที่คุณเป็นหัวหน้า' using errcode = '42501'; end if;
    v_from := (p ->> 'from')::date; v_to := (p ->> 'to')::date;
    if v_from is null or v_to is null or v_to < v_from or v_to - v_from > 366 then raise exception 'ช่วงวันที่ไม่ถูกต้อง'; end if;
    v_rows := private.fs_rep_places(v_kind, v_grp, null, v_from, v_to);
  elsif p_type in ('person', 'year') then
    if not v_all then raise exception 'รายงานนี้สำหรับผู้ดูแล 5ส. และผู้บริหาร' using errcode = '42501'; end if;
    if p_type = 'person' then v_terms := array[coalesce(private.as_uuid(p ->> 'term'), private.fs_term())];
    else v_terms := array(select t.id from public.fs_terms t where t.year = (p ->> 'year')::int); end if;
    if p_type = 'person' then v_rows := private.fs_rep_people(v_terms, true);
    else v_rows := jsonb_build_object('places', private.fs_rep_places(null, null, v_terms, null, null), 'people', private.fs_rep_people(v_terms, false)); end if;
  else raise exception 'ชนิดรายงานไม่ถูกต้อง'; end if;
  select jsonb_build_object('days', count(distinct r.day) filter (where r.status = 'confirmed'), 'confirmed', count(*) filter (where r.status = 'confirmed'), 'pending', count(*) filter (where r.status in ('pending', 'returned'))) into v_head
    from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
    where (v_terms is null or pl.term_id = any (v_terms)) and (p_type <> 'month' or (pl.kind = v_kind and (v_grp is null or pl.grp = v_grp) and r.day between v_from and v_to));
  return jsonb_build_object('head', v_head, 'rows', v_rows,
    'terms', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'year', t.year, 'term', t.term, 'starts', t.starts, 'ends', t.ends) order by t.year desc, t.term desc), '[]') from public.fs_terms t where t.status <> 'draft'));
end $$;

drop function if exists public.fs_feed(text, text, date, date, integer, text);
create or replace function public.fs_feed(p_kind text default null, p_grp text default null, p_from date default null, p_to date default null, p_offset int default 0) returns jsonb
 language plpgsql stable security definer set search_path to '' as $$
declare v_total int; v_rows jsonb; v_term uuid := private.fs_term();
begin
  if not coalesce(private.fs_sees(), false) then raise exception 'ขณะนี้ยังไม่เปิดให้ดูผล' using errcode = '42501'; end if;
  select count(*) into v_total from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
    where pl.term_id = v_term and r.status = 'confirmed' and r.issues <> '{}' and (p_kind is null or pl.kind = p_kind) and (p_grp is null or pl.grp = p_grp) and (p_from is null or r.day >= p_from) and (p_to is null or r.day <= p_to);
  select coalesce(jsonb_agg(jsonb_build_object('kind', z.kind, 'grp', z.grp, 'code', z.code, 'day', z.day, 'issues', z.issues, 'photo_wide', z.photo_wide, 'photo_close', z.photo_close,
      'keepers', coalesce((select jsonb_agg(rp.name order by rp.name) from public.fs_report_people rp where rp.report_id = z.id and rp.as_role <> 'last'), '[]'),
      'last', coalesce((select jsonb_agg(rp.name order by rp.name) from public.fs_report_people rp where rp.report_id = z.id and rp.as_role = 'last'), '[]')) order by z.day desc, z.kind desc, z.grp, z.code), '[]') into v_rows
    from (select r.id, r.day, r.issues, r.photo_wide, r.photo_close, pl.kind, pl.grp, pl.code from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
      where pl.term_id = v_term and r.status = 'confirmed' and r.issues <> '{}' and (p_kind is null or pl.kind = p_kind) and (p_grp is null or pl.grp = p_grp) and (p_from is null or r.day >= p_from) and (p_to is null or r.day <= p_to)
      order by r.day desc, pl.kind desc, pl.grp, pl.code limit 30 offset least(greatest(coalesce(p_offset, 0), 0), 100000)) z;
  return jsonb_build_object('total', v_total, 'rows', v_rows);
end $$;
revoke all on function public.fs_feed(text, text, date, date, integer) from public, anon;
grant execute on function public.fs_feed(text, text, date, date, integer) to authenticated;

drop function if exists public.fs_tt_cover(uuid);
drop function if exists private.fs_rep_sum(text, text, date, date);
drop function if exists private.fs_tt_last(uuid[]);
