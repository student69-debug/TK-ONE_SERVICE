-- กิจกรรม 5ส. (3 of 3): the printed summaries, counted in the database. Installed 20 Dec 2026 (owner approved).
-- Only confirmed reports count; the head tells how many still wait. Owner / last period / advisor are never added together.
do $g$ begin if to_regclass('public.fs_report_people') is null then raise exception 'run fs_inspect first'; end if; end $g$;

create function private.fs_rep_places(p_kind text, p_grp text, p_terms uuid[], p_from date, p_to date) returns jsonb language sql stable security definer set search_path to '' as $$
  with w as (select r.id, r.issues, pl.kind, pl.grp, pl.code from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
      where r.status = 'confirmed' and r.issues <> '{}' and (p_kind is null or pl.kind = p_kind) and (p_grp is null or pl.grp = p_grp) and (p_terms is null or pl.term_id = any (p_terms))
        and (p_from is null or r.day >= p_from) and (p_to is null or r.day <= p_to)),
    c as (select w.kind, max(w.grp) grp, w.code, count(*) times, count(*) filter (where 'dirty' = any (w.issues)) dirty, count(*) filter (where 'light' = any (w.issues)) light, count(*) filter (where 'fan' = any (w.issues)) fan,
        count(*) filter (where 'ac' = any (w.issues)) ac, count(*) filter (where 'tv' = any (w.issues)) tv from w group by w.kind, w.code),
    n as (select w.kind, w.code, jsonb_agg(distinct rp.name) filter (where rp.as_role <> 'last') keepers, jsonb_agg(distinct rp.name) filter (where rp.as_role = 'last') last
      from w join public.fs_report_people rp on rp.report_id = w.id group by w.kind, w.code)
  select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object('keepers', coalesce(n.keepers, '[]'), 'last', coalesce(n.last, '[]')) order by c.kind desc, c.grp, c.code), '[]')
    from c left join n on n.kind = c.kind and n.code = c.code $$;

create function private.fs_rep_people(p_terms uuid[], p_items boolean) returns jsonb language sql stable security definer set search_path to '' as $$
  with w as (select coalesce(rp.user_id::text, 'n:' || private.fs_name_key(rp.name)) who, rp.user_id, rp.name, rp.as_role, r.day, r.issues, pl.code
      from public.fs_report_people rp join public.fs_reports r on r.id = rp.report_id join public.fs_places pl on pl.id = r.place_id
      where r.status = 'confirmed' and r.issues <> '{}' and pl.term_id = any (p_terms)),
    c as (select w.who, w.as_role, max(w.user_id::text) uid, (array_agg(w.name order by w.day desc))[1] as name, count(*) times, count(*) filter (where 'dirty' = any (w.issues)) dirty, count(*) filter (where 'light' = any (w.issues)) light,
        count(*) filter (where 'fan' = any (w.issues)) fan, count(*) filter (where 'ac' = any (w.issues)) ac, count(*) filter (where 'tv' = any (w.issues)) tv,
        case when p_items then jsonb_agg(jsonb_build_object('day', w.day, 'code', w.code, 'issues', w.issues) order by w.day, w.code) end items from w group by w.who, w.as_role)
  select coalesce(jsonb_agg(jsonb_strip_nulls(to_jsonb(c) - 'who') order by c.name, c.as_role), '[]') from c $$;

-- month {kind, from, to, grp?}: admin, executive, and a head for the own buildings / grades · person {term} and year {year}: admin and executive only
create function public.fs_report(p_type text, p jsonb) returns jsonb language plpgsql stable security definer set search_path to '' as $$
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

do $r$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.pronamespace = 'public'::regnamespace pub from pg_proc p where p.proname in ('fs_report', 'fs_rep_places', 'fs_rep_people') and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.pub then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $r$;
