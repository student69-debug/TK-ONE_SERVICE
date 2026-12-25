-- กิจกรรม 5ส. round 48 (owner, 25 Dec 2026: "ปรับงาน 5ส." items 3, 4, 5, 7, 9, 10; approved "ทำตามที่เสนอได้เลย ใช้ข้อแนะนำทุกข้อ")
-- 7.1 / 7.2 / 5: student team members check AREAS only, staff (building heads / inspectors) check ROOMS only; areas are confirmed by 5S admins.
-- 7.4: any issue (dirty, light, fan, ac, tv) needs both photos, not only "dirty".
-- 4 / 10: the last-period teacher of a room comes from THK-Academic's timetable (public.tt_slots, read only) unless a name was entered /
--   imported in 5S settings for that room and day (manual wins). Room = where the period is taught (tt_slots.place). Breaks, PLC and
--   periods without a teacher are skipped. Wednesday: when ชุมนุม comes after the room's last taught period, the room's owner teacher is responsible.
-- 3: fs_feed takes a search text (room / area code, building or a responsible teacher's name).
-- 9: fs_report type 'summary' = 9.1 days each building did not report (a Mon–Fri day on which another building reported),
--   9.2 times each teacher was reported per role, 9.3 rooms / areas reported with their responsible teacher.

-- ---------- last-period teachers (manual first, else timetable) ----------
create or replace function private.fs_tt_last(p_places uuid[])
returns table (place_id uuid, dow int, user_id uuid, name text, src text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  return query select l.place_id, l.dow, l.user_id, l.name, 'manual'::text from public.fs_last_teachers l where l.place_id = any (p_places);
  begin
    return query
    with pl as (
      select p.id, p.code, t.year, t.term, regexp_replace(p.code, '\D', '', 'g') dg, regexp_replace(p.code, '[0-9.[:space:]]', '', 'g') lt
      from public.fs_places p join public.fs_terms t on t.id = p.term_id where p.id = any (p_places) and p.kind = 'room'),
    s as (
      select pl.id pid, pl.year, pl.term, x.day, x.period, x.teacher
      from pl join public.tt_slots x on x.year = pl.year and x.term = pl.term
      where x.day between 1 and 5 and coalesce(x.teacher, '') <> '' and x.kind is distinct from 'break' and coalesce(x.subject, '') !~* 'plc' and coalesce(x.place, '') <> ''
        and (x.place = pl.code or (pl.dg <> '' and regexp_replace(x.place, '\D', '', 'g') = pl.dg
          and ((pl.lt = '' and regexp_replace(x.place, '[0-9.[:space:]]', '', 'g') = '')
            or (pl.lt <> '' and left(regexp_replace(x.place, '[0-9.[:space:]]', '', 'g'), 1) = left(pl.lt, 1)))))),
    m as (select s.pid, s.year, s.term, s.day, max(s.period) mp from s group by 1, 2, 3, 4),
    hand as (select distinct l.place_id pid, l.dow from public.fs_last_teachers l where l.place_id = any (p_places)),
    club as (select m.pid, m.day from m where m.day = 3 and exists (select 1 from public.tt_slots c where c.year = m.year and c.term = m.term and c.day = 3 and c.subject = 'ชุมนุม' and c.period > m.mp))
    select d.pid, d.day, (select t.user_id from public.tt_teachers t where t.year = d.year and t.term = d.term and t.name = d.teacher and t.user_id is not null limit 1), d.teacher, 'tt'::text
    from (select distinct s.pid, s.year, s.term, s.day, s.teacher from s join m on m.pid = s.pid and m.day = s.day and s.period = m.mp) d
    where not exists (select 1 from hand h where h.pid = d.pid and h.dow = d.day) and not exists (select 1 from club c where c.pid = d.pid and c.day = d.day)
    union all
    select c.pid, c.day, (array_agg(k.user_id) filter (where k.user_id is not null))[1], k.name, 'club'::text
    from club c join public.fs_keepers k on k.place_id = c.pid
    where not exists (select 1 from hand h where h.pid = c.pid and h.dow = c.day) group by c.pid, c.day, k.name;
  exception when others then
    return;   -- THK-Academic's tables are another site's: if they change, 5S keeps working with the names entered here
  end;
end $$;
revoke all on function private.fs_tt_last(uuid[]) from public, anon, authenticated;

create or replace function public.fs_board(p_kind text, p_grp text, p_day date)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
declare v_term uuid := private.fs_term(); v_ids uuid[];
begin
if not private.fs_on() or not coalesce(private.fs_can_grp(v_term, p_kind, p_grp, 'inspector'), false) then raise exception 'คุณไม่ได้ดูแลส่วนนี้' using errcode = '42501'; end if;
v_ids := array(select p.id from public.fs_places p where p.term_id = v_term and p.kind = p_kind and p.grp = p_grp and p.active);
return coalesce((with lt as (select * from private.fs_tt_last(v_ids) x where x.dow = extract(isodow from p_day)::int)
select jsonb_agg(jsonb_build_object('place_id', p.id, 'code', p.code, 'detail', p.detail,
'keepers', coalesce((select jsonb_agg(distinct k.name) from public.fs_keepers k where k.place_id = p.id), '[]'),
'last', coalesce((select jsonb_agg(distinct l.name) from lt l where l.place_id = p.id), '[]'),
'report', (select jsonb_build_object('id', r.id, 'version', r.version, 'issues', r.issues, 'photo_wide', r.photo_wide, 'photo_close', r.photo_close, 'note', r.note, 'status', r.status,
'by_name', r.by_name, 'mine', r.by_user = auth.uid(), 'reason', case when r.status in ('returned', 'cancelled') then r.log -> -1 ->> 'reason' end)
from public.fs_reports r where r.place_id = p.id and r.day = p_day)) order by p.code)
from public.fs_places p where p.id = any (v_ids)), '[]');
end $function$;

create or replace function private.fs_copy_people(p_report uuid)
returns void language sql security definer set search_path = '' as $function$
insert into public.fs_report_people (report_id, as_role, user_id, name)
select r.id, case pl.kind when 'area' then 'advisor' else 'keeper' end, (array_agg(k.user_id) filter (where k.user_id is not null))[1], k.name
from public.fs_reports r join public.fs_places pl on pl.id = r.place_id join public.fs_keepers k on k.place_id = r.place_id where r.id = p_report group by r.id, pl.kind, k.name
union all
select r.id, 'last', (array_agg(l.user_id) filter (where l.user_id is not null))[1], l.name
from public.fs_reports r cross join lateral private.fs_tt_last(array[r.place_id]) l
where r.id = p_report and l.dow = extract(isodow from r.day)::int group by r.id, l.name
on conflict do nothing $function$;

-- setup page: which days of each room the timetable covers (shown beside the names entered by hand)
create or replace function public.fs_tt_cover(p_term uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.fs_need_admin();
  return coalesce((select jsonb_object_agg(z.place_id, z.days) from (
    select x.place_id, jsonb_agg(distinct x.dow) days from private.fs_tt_last(array(select p.id from public.fs_places p where p.term_id = p_term and p.kind = 'room')) x
    where x.src <> 'manual' group by x.place_id) z), '{}');
end $$;
revoke all on function public.fs_tt_cover(uuid) from public, anon;
grant execute on function public.fs_tt_cover(uuid) to authenticated;

-- ---------- 7.4: photos for every issue ----------
create or replace function private.fs_check(p_place public.fs_places, p_day date, p_issues jsonb, p_note text, p_wide text, p_close text, p_old text[])
returns text[] language plpgsql stable security definer set search_path = '' as $function$
declare v_out text[]; v_path text; v_kind text; v_lbl text := private.fs_place_th(p_place.kind, p_place.code);
begin
if jsonb_typeof(coalesce(p_issues, '[]')) <> 'array' then raise exception 'รายการตรวจไม่ถูกต้อง'; end if;
if exists (select 1 from jsonb_array_elements_text(coalesce(p_issues, '[]')) e where e.value not in ('dirty', 'light', 'fan', 'ac', 'tv')) then raise exception 'รายการตรวจไม่ถูกต้อง'; end if;
v_out := array(select k.v from unnest(array['dirty', 'light', 'fan', 'ac', 'tv']) with ordinality k(v, n) where p_issues ? k.v order by k.n);
if p_place.kind = 'area' and not (v_out <@ array['dirty']) then raise exception 'เขตพื้นที่มีเฉพาะรายการ ไม่สะอาด'; end if;
if char_length(coalesce(p_note, '')) > 500 then raise exception '%: หมายเหตุยาวเกินไป', v_lbl; end if;
if v_out <> '{}' and (p_wide is null or p_close is null) then raise exception '%: พบปัญหาต้องมีรูป 2 รูป (มุมกว้างและมุมแคบ)', v_lbl; end if;
if p_wide = p_close then raise exception '%: รูปมุมกว้างและมุมแคบต้องเป็นคนละรูป', v_lbl; end if;
foreach v_kind in array array['wide', 'close'] loop
v_path := case v_kind when 'wide' then p_wide else p_close end;
continue when v_path is null or v_path = any (coalesce(p_old, '{}'));
if v_path !~ ('^' || p_place.id || '/' || to_char(p_day, 'YYYYMMDD') || '-' || v_kind || '-[0-9]{1,16}\.jpg$')
or not exists (select 1 from storage.objects o where o.bucket_id = 'fives-files' and o.name = v_path and o.owner = auth.uid()) then
raise exception '%: ไม่พบรูปที่แนบ กรุณาถ่ายใหม่', v_lbl; end if;
end loop;
return v_out;
end $function$;

-- ---------- 7.1 / 7.2: who checks what ----------
create or replace function public.fs_team_save(p_term uuid, p_user uuid, p_rows jsonb)
returns void language plpgsql security definer set search_path = '' as $function$
declare v_role text; v_name text; v_el record; v_adm boolean; v_was boolean; v_n int := 0;
begin
perform private.fs_need_admin(); perform private.fs_need_open(p_term);
if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 40 then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
select pr.role, pr.name into v_role, v_name from public.profiles pr where pr.id = p_user;
if v_role = 'parent' then
v_name := (select concat_ws(' ', concat(s.prefix, s.first_name), s.last_name) from public.parent_links l join public.students s on s.id = l.student_id where l.user_id = p_user order by s.id limit 1);
end if;
v_adm := exists (select 1 from jsonb_array_elements(p_rows) x where x ->> 'role' = 'admin');
v_was := exists (select 1 from public.fs_team m where m.user_id = p_user and m.role = 'admin');
if jsonb_array_length(p_rows) > 0 and (v_name is null or v_role is null or v_role not in ('parent', 'teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')) then
raise exception 'บัญชีนี้เป็นทีมงานไม่ได้'; end if;
if v_adm <> v_was then
if not private.repair_has('admin') then raise exception 'ตั้งหรือถอนผู้ดูแล 5ส. ได้เฉพาะผู้ดูแล TK ONE SERVICES' using errcode = '42501'; end if;
if v_adm and v_role in ('parent', 'executive') then raise exception 'บัญชีนี้เป็นผู้ดูแล 5ส. ไม่ได้'; end if;
if v_adm then insert into public.fs_team (user_id, name, role) values (p_user, v_name, 'admin');
else delete from public.fs_team where user_id = p_user and role = 'admin'; end if;
end if;
delete from public.fs_team where user_id = p_user and term_id = p_term;
for v_el in select distinct x.role rl, x.kind kd, x.grp gp from jsonb_to_recordset(p_rows) x(role text, kind text, grp text) where x.role is distinct from 'admin' loop
if v_el.rl is null or v_el.rl not in ('inspector', 'head') then raise exception 'บทบาทไม่ถูกต้อง'; end if;
if v_role = 'executive' then raise exception 'บัญชีผู้บริหารดูได้อย่างเดียว'; end if;
if v_el.rl = 'head' and v_role = 'parent' then raise exception 'หัวหน้าต้องเป็นบัญชีครู'; end if;
if v_role = 'parent' and v_el.kd is distinct from 'area' then raise exception 'นักเรียนทีมงานตรวจได้เฉพาะเขตพื้นที่'; end if;
if v_role <> 'parent' and v_el.kd is distinct from 'room' then raise exception 'บุคลากรตรวจได้เฉพาะห้องเรียน (เขตพื้นที่ให้นักเรียนทีมงานตรวจ และผู้ดูแล 5ส. ยืนยัน)'; end if;
if not exists (select 1 from public.fs_places e where e.term_id = p_term and e.kind = v_el.kd and e.grp = v_el.gp) then raise exception 'ไม่พบอาคารหรือระดับชั้นที่เลือก'; end if;
insert into public.fs_team (term_id, user_id, name, role, kind, grp) values (p_term, p_user, v_name, v_el.rl, v_el.kd, v_el.gp);
v_n := v_n + 1;
end loop;
perform private.fs_log('ตั้งทีมงาน', v_n || ' หน้าที่' || case when v_adm then ' · ผู้ดูแล 5ส.' else '' end || ' · ' || case when v_role = 'parent' then 'บัญชีนักเรียน' else coalesce(v_name, '-') end);
end $function$;

do $$
declare v_old text := pg_get_functiondef('public.fs_submit(jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old,
    $a$v_head := private.fs_can_grp(v_term.id, v_kind, v_grp, 'head');$a$,
    $b$if not private.fs_admin() and ((coalesce(private.my_role(), '') = 'parent') <> (v_kind = 'area')) then
raise exception '%', case when v_kind = 'area' then 'เขตพื้นที่ให้นักเรียนทีมงานตรวจ' else 'นักเรียนทีมงานตรวจได้เฉพาะเขตพื้นที่' end using errcode = '42501'; end if;
v_head := private.fs_can_grp(v_term.id, v_kind, v_grp, 'head');$b$);
  if v_new = v_old then raise exception 'fs_submit: anchor not found'; end if;
  execute v_new;
end $$;

-- ---------- 3: results search ----------
drop function if exists public.fs_feed(text, text, date, date, integer);
create or replace function public.fs_feed(p_kind text default null, p_grp text default null, p_from date default null, p_to date default null, p_offset integer default 0, p_q text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
declare v_total int; v_rows jsonb; v_term uuid := private.fs_term();
v_q text := nullif(replace(replace(replace(left(btrim(coalesce(p_q, '')), 60), '\', '\\'), '%', '\%'), '_', '\_'), '');
begin
if not coalesce(private.fs_sees(), false) then raise exception 'ขณะนี้ยังไม่เปิดให้ดูผล' using errcode = '42501'; end if;
with h as (select r.id, r.day, r.issues, r.photo_wide, r.photo_close, pl.kind, pl.grp, pl.code from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
  where pl.term_id = v_term and r.status = 'confirmed' and r.issues <> '{}' and (p_kind is null or pl.kind = p_kind) and (p_grp is null or pl.grp = p_grp)
  and (p_from is null or r.day >= p_from) and (p_to is null or r.day <= p_to)
  and (v_q is null or pl.code ilike '%' || v_q || '%' or pl.grp ilike '%' || v_q || '%'
    or exists (select 1 from public.fs_report_people rp where rp.report_id = r.id and rp.name ilike '%' || v_q || '%')))
select (select count(*) from h), coalesce(jsonb_agg(jsonb_build_object('kind', z.kind, 'grp', z.grp, 'code', z.code, 'day', z.day, 'issues', z.issues, 'photo_wide', z.photo_wide, 'photo_close', z.photo_close,
'keepers', coalesce((select jsonb_agg(rp.name order by rp.name) from public.fs_report_people rp where rp.report_id = z.id and rp.as_role <> 'last'), '[]'),
'last', coalesce((select jsonb_agg(rp.name order by rp.name) from public.fs_report_people rp where rp.report_id = z.id and rp.as_role = 'last'), '[]')) order by z.day desc, z.kind desc, z.grp, z.code), '[]')
into v_total, v_rows
from (select * from h order by h.day desc, h.kind desc, h.grp, h.code limit 30 offset least(greatest(coalesce(p_offset, 0), 0), 100000)) z;
return jsonb_build_object('total', v_total, 'rows', v_rows);
end $function$;
revoke all on function public.fs_feed(text, text, date, date, integer, text) from public, anon;
grant execute on function public.fs_feed(text, text, date, date, integer, text) to authenticated;

-- ---------- 9: summary report ----------
create or replace function private.fs_rep_sum(p_kind text, p_grp text, p_from date, p_to date)
returns jsonb language sql stable security definer set search_path = '' as $function$
with rd as (select distinct pl.term_id, pl.kind, pl.grp, r.day from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
  where r.day between p_from and p_to and r.status <> 'cancelled' and extract(isodow from r.day) <= 5),
b as (select distinct p.term_id, p.grp from public.fs_places p join public.fs_terms t on t.id = p.term_id
  where p.kind = 'room' and p.active and (p_kind is null or p_kind = 'room') and (p_grp is null or p.grp = p_grp) and t.starts <= p_to and t.ends >= p_from),
od as (select b.term_id, b.grp, d.day from b join (select distinct x.term_id, x.day from rd x where x.kind = 'room') d on d.term_id = b.term_id
  where exists (select 1 from rd x where x.term_id = b.term_id and x.kind = 'room' and x.day = d.day and x.grp <> b.grp)),
hs as (select b.term_id, b.grp,
  (select count(*) from od where od.term_id = b.term_id and od.grp = b.grp) open_days,
  array(select od.day from od where od.term_id = b.term_id and od.grp = b.grp
    and not exists (select 1 from rd x where x.term_id = od.term_id and x.kind = 'room' and x.grp = od.grp and x.day = od.day) order by od.day) missed,
  coalesce((select jsonb_agg(distinct m.name) from public.fs_team m where m.term_id = b.term_id and m.role = 'head' and m.kind = 'room' and m.grp = b.grp), '[]') heads
  from b),
w as (select coalesce(rp.user_id::text, 'n:' || private.fs_name_key(rp.name)) who, rp.name, rp.as_role, r.day, r.issues
  from public.fs_report_people rp join public.fs_reports r on r.id = rp.report_id join public.fs_places pl on pl.id = r.place_id
  where r.status = 'confirmed' and r.issues <> '{}' and r.day between p_from and p_to and (p_kind is null or pl.kind = p_kind) and (p_grp is null or pl.grp = p_grp)),
pe as (select w.who, w.as_role, (array_agg(w.name order by w.day desc))[1] as name, count(*) times, count(*) filter (where 'dirty' = any (w.issues)) dirty,
  count(*) filter (where 'light' = any (w.issues)) light, count(*) filter (where 'fan' = any (w.issues)) fan, count(*) filter (where 'ac' = any (w.issues)) ac,
  count(*) filter (where 'tv' = any (w.issues)) tv from w group by w.who, w.as_role)
select jsonb_build_object(
  'heads', coalesce((select jsonb_agg(jsonb_build_object('grp', hs.grp, 'heads', hs.heads, 'open_days', hs.open_days, 'missed', cardinality(hs.missed), 'days', to_jsonb(hs.missed)) order by hs.grp) from hs), '[]'),
  'people', coalesce((select jsonb_agg(to_jsonb(pe) - 'who' order by pe.name, pe.as_role) from pe), '[]'),
  'places', private.fs_rep_places(p_kind, p_grp, null, p_from, p_to)) $function$;
revoke all on function private.fs_rep_sum(text, text, date, date) from public, anon, authenticated;

create or replace function public.fs_report(p_type text, p jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
declare v_all boolean; v_kind text := nullif(p ->> 'kind', ''); v_grp text := nullif(p ->> 'grp', ''); v_from date; v_to date; v_terms uuid[]; v_rows jsonb; v_head jsonb;
begin
v_all := private.fs_on() and (private.fs_admin() or coalesce(private.my_role() = 'executive', false));
if p_type in ('month', 'summary') then
if p_type = 'month' and (v_kind is null or v_kind not in ('room', 'area')) then raise exception 'เลือกห้องเรียนหรือเขตพื้นที่'; end if;
if v_kind is not null and v_kind not in ('room', 'area') then raise exception 'เลือกห้องเรียนหรือเขตพื้นที่'; end if;
if not v_all and not (v_kind is not null and v_grp is not null and private.fs_on() and coalesce(private.is_staff(), false) and exists (select 1 from public.fs_team m where m.user_id = auth.uid() and m.role = 'head' and m.term_id = private.fs_term() and m.kind = v_kind and m.grp = v_grp)) then
raise exception 'ดูรายงานได้เฉพาะส่วนที่คุณเป็นหัวหน้า' using errcode = '42501'; end if;
v_from := (p ->> 'from')::date; v_to := (p ->> 'to')::date;
if v_from is null or v_to is null or v_to < v_from or v_to - v_from > 366 then raise exception 'ช่วงวันที่ไม่ถูกต้อง'; end if;
v_rows := case when p_type = 'month' then private.fs_rep_places(v_kind, v_grp, null, v_from, v_to) else private.fs_rep_sum(v_kind, v_grp, v_from, v_to) end;
elsif p_type in ('person', 'year') then
if not v_all then raise exception 'รายงานนี้สำหรับผู้ดูแล 5ส. และผู้บริหาร' using errcode = '42501'; end if;
if p_type = 'person' then v_terms := array[coalesce(private.as_uuid(p ->> 'term'), private.fs_term())];
else v_terms := array(select t.id from public.fs_terms t where t.year = (p ->> 'year')::int); end if;
if p_type = 'person' then v_rows := private.fs_rep_people(v_terms, true);
else v_rows := jsonb_build_object('places', private.fs_rep_places(null, null, v_terms, null, null), 'people', private.fs_rep_people(v_terms, false)); end if;
else raise exception 'ชนิดรายงานไม่ถูกต้อง'; end if;
select jsonb_build_object('days', count(distinct r.day) filter (where r.status = 'confirmed'), 'confirmed', count(*) filter (where r.status = 'confirmed'), 'pending', count(*) filter (where r.status in ('pending', 'returned'))) into v_head
from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
where (v_terms is null or pl.term_id = any (v_terms)) and (p_type not in ('month', 'summary') or ((v_kind is null or pl.kind = v_kind) and (v_grp is null or pl.grp = v_grp) and r.day between v_from and v_to));
return jsonb_build_object('head', v_head, 'rows', v_rows,
'terms', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'year', t.year, 'term', t.term, 'starts', t.starts, 'ends', t.ends) order by t.year desc, t.term desc), '[]') from public.fs_terms t where t.status <> 'draft'));
end $function$;
