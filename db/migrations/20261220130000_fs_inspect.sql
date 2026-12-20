-- กิจกรรม 5ส. (2 of 3): reports of one room / area per day, photos, confirmation, corrections, notices, results. Installed 20 Dec 2026 (owner approved).
do $g$ begin if to_regclass('public.fs_places') is null then raise exception 'run fs_core first'; end if; end $g$;

create table public.fs_reports (
  id uuid primary key default gen_random_uuid(),
  place_id uuid not null references public.fs_places (id), day date not null check (extract(isodow from day) between 1 and 5),
  issues text[] not null default '{}' check (issues <@ array['dirty', 'light', 'fan', 'ac', 'tv']),   -- '{}' = in order
  photo_wide text, photo_close text, note text check (char_length(note) <= 500),
  status text not null default 'pending' check (status in ('pending', 'returned', 'confirmed', 'cancelled')),
  version int not null default 1,
  by_user uuid references public.profiles (id) on delete set null, by_name text, sent_at timestamptz not null default now(),
  ok_by uuid references public.profiles (id) on delete set null, ok_name text, ok_at timestamptz,
  log jsonb not null default '[]',
  unique (place_id, day),
  check (not ('dirty' = any (issues)) or (photo_wide is not null and photo_close is not null and photo_wide <> photo_close)),
  check (photo_wide is null or photo_wide like place_id::text || '/%'), check (photo_close is null or photo_close like place_id::text || '/%')
);
create index fs_reports_day on public.fs_reports (day desc, status);
create index fs_reports_open on public.fs_reports (status) where status in ('pending', 'returned');
create index fs_reports_by on public.fs_reports (by_user);
create index fs_reports_ok on public.fs_reports (ok_by);

-- who was responsible on that day: copied when the report is first sent, so a later change of the lists never changes old numbers
create table public.fs_report_people (
  report_id uuid not null references public.fs_reports (id) on delete cascade,
  as_role text not null check (as_role in ('keeper', 'last', 'advisor')),
  user_id uuid references public.profiles (id) on delete set null, name text not null, primary key (report_id, as_role, name)
);
create index fs_report_people_user on public.fs_report_people (user_id);

do $t$ declare f text; begin
  foreach f in array array['fs_reports', 'fs_report_people'] loop
    execute format('alter table public.%I enable row level security', f);
    execute format('revoke all on public.%I from public, anon, authenticated', f);
    execute format('create trigger zz_readonly_guard before insert or update or delete on public.%I for each statement execute function private.readonly_guard()', f);
  end loop;
end $t$;

-- service off = the table itself refuses every change by a signed-in person who is not a TK ONE admin (same rule as tk_gate of the other services)
create function private.fs_gate() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if auth.uid() is null or private.repair_has('admin') then return new; end if;
  if not private.fs_on() then raise exception 'งานกิจกรรม 5ส. ปิดให้บริการชั่วคราว' using errcode = '42501'; end if;
  if tg_op = 'INSERT' and coalesce((select s.maintenance from private.tk_switch s where s.id = 1), false) then raise exception 'ระบบปิดปรับปรุงชั่วคราว ยังไม่รับรายงาน'; end if;
  return new;
end $$;
create trigger fs_gate before insert or update on public.fs_reports for each row execute function private.fs_gate();

-- ---------- helpers ----------
create function private.fs_actor() returns text language sql stable security definer set search_path to '' as $$
  select coalesce((select t.name from public.fs_team t where t.user_id = auth.uid() order by t.term_id nulls last limit 1),
    (select coalesce(nullif(p.name, ''), p.email) from public.profiles p where p.id = auth.uid())) $$;
create function private.fs_issue_th(p text[]) returns text language sql immutable security definer set search_path to '' as $$
  select case when cardinality(p) = 0 then 'เรียบร้อย' else (select string_agg(m.th, ', ' order by m.n) from (values (1, 'dirty', 'ไม่สะอาด'), (2, 'light', 'ไม่ปิดไฟ'), (3, 'fan', 'ไม่ปิดพัดลม'), (4, 'ac', 'ไม่ปิดแอร์'), (5, 'tv', 'ไม่ปิดทีวี')) m(n, k, th) where m.k = any (p)) end $$;
create function private.fs_day_th(p date) returns text language sql immutable security definer set search_path to '' as $$
  select extract(day from p)::int || ' ' || (array['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'])[extract(month from p)::int] || ' ' || (extract(year from p)::int + 543) $$;
create function private.fs_place_th(p_kind text, p_code text) returns text language sql immutable security definer set search_path to '' as $$ select case p_kind when 'area' then 'เขต ' else 'ห้อง ' end || p_code $$;

-- tidy + check one result; raises a Thai message. p_old = the photo paths the report already has (they may belong to the first inspector)
create function private.fs_check(p_place public.fs_places, p_day date, p_issues jsonb, p_note text, p_wide text, p_close text, p_old text[]) returns text[]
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

create function private.fs_copy_people(p_report uuid) returns void language sql volatile security definer set search_path to '' as $$
  insert into public.fs_report_people (report_id, as_role, user_id, name)
  select r.id, case pl.kind when 'area' then 'advisor' else 'keeper' end, (array_agg(k.user_id) filter (where k.user_id is not null))[1], k.name
    from public.fs_reports r join public.fs_places pl on pl.id = r.place_id join public.fs_keepers k on k.place_id = r.place_id where r.id = p_report group by r.id, pl.kind, k.name
  union all
  select r.id, 'last', l.user_id, l.name from public.fs_reports r join public.fs_last_teachers l on l.place_id = r.place_id and l.dow = extract(isodow from r.day)::int where r.id = p_report
  on conflict do nothing $$;

-- one notice per teacher for all the rooms of one round; room numbers and findings only, no names
create function private.fs_tell_result(p_reports uuid[]) returns void language plpgsql security definer set search_path to '' as $$
declare v_el record;
begin
  if cardinality(coalesce(p_reports, '{}')) = 0 or not (select s.notify from public.fs_settings s where s.id = 1) then return; end if;
  for v_el in
    select z.user_id, string_agg(z.txt, ' · ' order by z.day, z.code) txt, min(z.day) d1, max(z.day) d2 from (
      select distinct rp.user_id, r.day, pl.code, private.fs_place_th(pl.kind, pl.code) || ' (' || private.fs_issue_th(r.issues) || ')' txt
        from public.fs_reports r join public.fs_places pl on pl.id = r.place_id join public.fs_report_people rp on rp.report_id = r.id
        where r.id = any (p_reports) and r.status = 'confirmed' and r.issues <> '{}' and rp.user_id is not null) z group by z.user_id
  loop
    perform private.push_notify(array[v_el.user_id], 'กิจกรรม 5ส.: ผลตรวจความสะอาด',
      left(private.fs_day_th(v_el.d1) || case when v_el.d2 > v_el.d1 then ' – ' || private.fs_day_th(v_el.d2) else '' end || ' · ' || v_el.txt, 380), '#/repair/5s/me', 'fives-result');
  end loop;
end $$;

create function private.fs_tell_wait(p_term uuid, p_kind text, p_grp text, p_day date) returns void language plpgsql security definer set search_path to '' as $$
declare v_to uuid[]; v_title text := 'กิจกรรม 5ส.: รอยืนยัน ' || case p_kind when 'area' then 'เขตพื้นที่ ' else '' end || p_grp; v_body text := 'มีผลตรวจวันที่ ' || private.fs_day_th(p_day) || ' รอคุณยืนยัน';
begin
  v_to := array(select distinct m.user_id from public.fs_team m where m.term_id = p_term and m.role = 'head' and m.kind = p_kind and m.grp = p_grp);
  if cardinality(v_to) = 0 then
    v_to := array(select m.user_id from public.fs_team m where m.role = 'admin' union select rr.user_id from public.repair_roles rr where rr.role = 'admin');
  end if;
  -- sending the same round again within half an hour does not ring twice
  v_to := array(select u from unnest(v_to) u where u is distinct from auth.uid() and not exists (select 1 from public.notices n
    where n.user_id = u and n.tag = 'fives-wait' and n.title = v_title and n.body = v_body and n.at > now() - interval '30 minutes'));
  if cardinality(v_to) > 0 then perform private.push_notify(v_to, v_title, v_body, '#/repair/5s/confirm', 'fives-wait'); end if;
end $$;

-- ---------- inspect ----------
create function public.fs_board(p_kind text, p_grp text, p_day date) returns jsonb language plpgsql stable security definer set search_path to '' as $$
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

-- p {kind, grp, day, items:[{place_id, version|null, issues, note, photo_wide, photo_close}]}. Sending the same set again changes nothing.
-- conflicts = rooms somebody else changed since the page was read; locked = rooms already confirmed (or cancelled): both are left as they are.
create function public.fs_submit(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_kind text := p ->> 'kind'; v_grp text := p ->> 'grp'; v_day date; v_term public.fs_terms; v_head boolean; v_today date := private.fs_today(); v_el record; v_pl public.fs_places; v_old public.fs_reports;
  v_iss text[]; v_note text; v_id uuid; v_saved int := 0; v_wait int := 0; v_conf text[] := '{}'; v_lock text[] := '{}'; v_new uuid[] := '{}'; v_name text := private.fs_actor(); v_st text;
begin
  if not private.fs_on() or not private.fs_viewer() then raise exception 'งานกิจกรรม 5ส. ปิดให้บริการชั่วคราว หรือบัญชีนี้ไม่มีสิทธิ์' using errcode = '42501'; end if;
  if v_kind is null or v_kind not in ('room', 'area') then raise exception 'ชนิดการตรวจไม่ถูกต้อง'; end if;
  v_day := (p ->> 'day')::date;
  select * into v_term from public.fs_terms t where t.status = 'active' for share;
  if v_term.id is null then raise exception 'ยังไม่มีเทอมที่เปิดใช้งาน'; end if;
  if not coalesce(private.fs_can_grp(v_term.id, v_kind, v_grp, 'inspector'), false) then raise exception 'คุณไม่ได้รับมอบหมายให้ตรวจ %', coalesce(v_grp, '-') using errcode = '42501'; end if;
  v_head := private.fs_can_grp(v_term.id, v_kind, v_grp, 'head'); v_st := case when v_head then 'confirmed' else 'pending' end;
  if not (select case v_kind when 'room' then s.rooms else s.areas end from public.fs_settings s where s.id = 1) then
    raise exception 'ขณะนี้ปิดรับรายงาน%', case v_kind when 'room' then 'ห้องเรียน' else 'เขตพื้นที่' end; end if;
  if v_day is null or v_day > v_today then raise exception 'ส่งผลของวันที่ยังไม่ถึงไม่ได้'; end if;
  if extract(isodow from v_day) > 5 then raise exception 'ตรวจเฉพาะวันจันทร์ถึงวันศุกร์ (วันที่เลือกเป็นวันหยุดสุดสัปดาห์)'; end if;
  if v_day < v_term.starts or v_day > v_term.ends then raise exception 'วันที่เลือกอยู่นอกช่วงเทอม %/%', v_term.term, v_term.year; end if;
  if jsonb_typeof(p -> 'items') is distinct from 'array' or jsonb_array_length(p -> 'items') not between 1 and 200 then raise exception 'ไม่มีห้องที่จะส่ง'; end if;

  -- always in the same order, so two people sending the same building never wait for each other in a ring
  for v_el in select distinct on (x.place_id) x.* from jsonb_to_recordset(p -> 'items') x(place_id uuid, version int, issues jsonb, note text, photo_wide text, photo_close text) order by x.place_id loop
    select * into v_pl from public.fs_places e where e.id = v_el.place_id and e.term_id = v_term.id and e.kind = v_kind and e.grp = v_grp and e.active;
    if v_pl.id is null then raise exception 'มีห้องที่ไม่อยู่ใน %', v_grp; end if;
    select * into v_old from public.fs_reports r where r.place_id = v_pl.id and r.day = v_day for update;
    if not v_head and v_day <> v_today and v_old.status is distinct from 'returned' then raise exception 'ส่งหรือแก้ผลย้อนหลังได้เฉพาะหัวหน้าหรือผู้ดูแล 5ส.'; end if;
    v_note := nullif(private.fs_person(v_el.note), '');
    v_iss := private.fs_check(v_pl, v_day, v_el.issues, v_note, v_el.photo_wide, v_el.photo_close, array[v_old.photo_wide, v_old.photo_close]);

    if v_old.id is null then
      insert into public.fs_reports (place_id, day, issues, note, photo_wide, photo_close, status, by_user, by_name, ok_by, ok_name, ok_at, log)
        values (v_pl.id, v_day, v_iss, v_note, v_el.photo_wide, v_el.photo_close, v_st, auth.uid(), v_name, case when v_head then auth.uid() end, case when v_head then v_name end, case when v_head then now() end,
          jsonb_build_array(jsonb_build_object('at', now(), 'by', v_name, 'act', 'send', 'status', v_st)))
        on conflict (place_id, day) do nothing returning id into v_id;
      if v_id is null then v_conf := array_append(v_conf, v_pl.code); continue; end if;   -- somebody else sent it in this very moment
      perform private.fs_copy_people(v_id);
    elsif v_old.issues = v_iss and v_old.note is not distinct from v_note and v_old.photo_wide is not distinct from v_el.photo_wide and v_old.photo_close is not distinct from v_el.photo_close
      and (v_old.status = 'confirmed' or (v_old.status = 'pending' and not v_head)) then
      v_saved := v_saved + 1; continue;   -- the same set again (the first answer got lost on the way)
    elsif v_old.status = 'confirmed' or (v_old.status = 'cancelled' and not v_head) then v_lock := array_append(v_lock, v_pl.code); continue;
    elsif v_el.version is distinct from v_old.version then v_conf := array_append(v_conf, v_pl.code); continue;
    else
      v_id := v_old.id;
      update public.fs_reports set issues = v_iss, note = v_note, photo_wide = v_el.photo_wide, photo_close = v_el.photo_close, status = v_st, version = version + 1, by_user = auth.uid(), by_name = v_name, sent_at = now(),
          ok_by = case when v_head then auth.uid() end, ok_name = case when v_head then v_name end, ok_at = case when v_head then now() end,
          log = log || jsonb_build_object('at', now(), 'by', v_name, 'act', 'send', 'status', v_st,
            'before', jsonb_build_object('issues', v_old.issues, 'note', v_old.note, 'photo_wide', v_old.photo_wide, 'photo_close', v_old.photo_close, 'status', v_old.status))
        where id = v_id;
    end if;
    v_saved := v_saved + 1;
    if v_head then v_new := array_append(v_new, v_id); else v_wait := v_wait + 1; end if;
  end loop;

  if v_head then perform private.fs_tell_result(v_new);
  elsif v_wait > 0 then perform private.fs_tell_wait(v_term.id, v_kind, v_grp, v_day); end if;
  return jsonb_build_object('saved', v_saved, 'conflicts', to_jsonb(v_conf), 'locked', to_jsonb(v_lock), 'status', v_st);
end $$;

-- ---------- confirm, return, cancel, correct ----------
create function private.fs_report_json(r public.fs_reports, p_log boolean) returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', r.id, 'place_id', pl.id, 'kind', pl.kind, 'grp', pl.grp, 'code', pl.code, 'day', r.day, 'issues', r.issues, 'note', r.note, 'photo_wide', r.photo_wide, 'photo_close', r.photo_close,
      'status', r.status, 'version', r.version, 'by_name', r.by_name, 'sent_at', r.sent_at, 'ok_name', r.ok_name, 'ok_at', r.ok_at,
      'keepers', coalesce((select jsonb_agg(rp.name order by rp.name) from public.fs_report_people rp where rp.report_id = r.id and rp.as_role <> 'last'), '[]'),
      'last', coalesce((select jsonb_agg(rp.name order by rp.name) from public.fs_report_people rp where rp.report_id = r.id and rp.as_role = 'last'), '[]'))
    || case when p_log then jsonb_build_object('log', r.log) else '{}' end
  from public.fs_places pl where pl.id = r.place_id $$;

create function public.fs_pending() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.fs_on() or not private.fs_viewer() then raise exception 'ไม่มีสิทธิ์' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.fs_report_json(r, false) order by r.day, pl.grp, pl.code)
    from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
    where r.status = 'pending' and pl.term_id = private.fs_term()
      and (private.fs_admin() or exists (select 1 from public.fs_team m where m.user_id = auth.uid() and m.term_id = pl.term_id and m.role = 'head' and m.kind = pl.kind and m.grp = pl.grp))), '[]');
end $$;

-- what waits on the caller when the 5S page opens: number to confirm + own reports sent back
create function public.fs_todo() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.fs_on() or not private.fs_viewer() then raise exception 'ไม่มีสิทธิ์' using errcode = '42501'; end if;
  return jsonb_build_object('pending', jsonb_array_length(public.fs_pending()),
    'returned', coalesce((select jsonb_agg(jsonb_build_object('kind', pl.kind, 'grp', pl.grp, 'code', pl.code, 'day', r.day, 'reason', r.log -> -1 ->> 'reason') order by r.day, pl.code)
      from public.fs_reports r join public.fs_places pl on pl.id = r.place_id where r.status = 'returned' and r.by_user = auth.uid() and pl.term_id = private.fs_term()), '[]'));
end $$;

create function public.fs_one(p_id uuid) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_r public.fs_reports;
begin
  select * into v_r from public.fs_reports r where r.id = p_id;
  if not private.fs_on() or v_r.id is null or not private.fs_can(v_r.place_id, 'head') then raise exception 'ไม่มีสิทธิ์ดูรายงานนี้' using errcode = '42501'; end if;
  return private.fs_report_json(v_r, true);
end $$;

create function public.fs_review(p_ids uuid[], p_action text, p_reason text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_r public.fs_reports; v_pl public.fs_places; v_el record; v_reason text := nullif(private.fs_person(p_reason), ''); v_done int := 0; v_ok uuid[] := '{}'; v_back uuid[] := '{}'; v_drop uuid[] := '{}'; v_name text := private.fs_actor();
begin
  if not private.fs_on() then raise exception 'งานกิจกรรม 5ส. ปิดให้บริการชั่วคราว' using errcode = '42501'; end if;
  if p_action is null or p_action not in ('confirm', 'return', 'cancel') then raise exception 'คำสั่งไม่ถูกต้อง'; end if;
  if cardinality(coalesce(p_ids, '{}')) not between 1 and 300 then raise exception 'เลือกรายการ 1–300 รายการ'; end if;
  if p_action <> 'confirm' and char_length(coalesce(v_reason, '')) not between 3 and 300 then raise exception 'กรอกเหตุผล 3–300 ตัวอักษร'; end if;
  for v_r in select r.* from public.fs_reports r where r.id = any (p_ids) order by r.place_id, r.day for update loop
    select * into v_pl from public.fs_places e where e.id = v_r.place_id;
    if not private.fs_can(v_r.place_id, 'head') then raise exception 'คุณไม่ได้ดูแล %', v_pl.grp using errcode = '42501'; end if;
    perform private.fs_need_open(v_pl.term_id);
    continue when p_action in ('confirm', 'return') and v_r.status <> 'pending';
    continue when p_action = 'cancel' and v_r.status = 'cancelled';
    update public.fs_reports set status = case p_action when 'confirm' then 'confirmed' when 'return' then 'returned' else 'cancelled' end, version = version + 1,
        ok_by = case when p_action = 'confirm' then auth.uid() else ok_by end, ok_name = case when p_action = 'confirm' then v_name else ok_name end, ok_at = case when p_action = 'confirm' then now() else ok_at end,
        log = log || jsonb_strip_nulls(jsonb_build_object('at', now(), 'by', v_name, 'act', p_action, 'reason', v_reason, 'before', jsonb_build_object('status', v_r.status)))
      where id = v_r.id;
    v_done := v_done + 1;
    if p_action = 'confirm' then v_ok := array_append(v_ok, v_r.id);
    elsif p_action = 'return' then v_back := array_append(v_back, v_r.id);
    elsif v_r.status = 'confirmed' and v_r.issues <> '{}' then v_drop := array_append(v_drop, v_r.id); end if;
  end loop;
  perform private.fs_tell_result(v_ok);
  for v_el in select r.by_user u, string_agg(private.fs_place_th(pl.kind, pl.code), ', ' order by pl.code) txt from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
      where r.id = any (v_back) and r.by_user is not null group by r.by_user loop
    perform private.push_notify(array[v_el.u], 'กิจกรรม 5ส.: ส่งกลับให้แก้ไข', left(v_el.txt || ' · เหตุผล: ' || v_reason, 380), '#/repair/5s', 'fives-return');
  end loop;
  if cardinality(v_drop) > 0 and (select s.notify from public.fs_settings s where s.id = 1) then
    for v_el in select z.u, string_agg(z.txt, ', ' order by z.txt) txt from (select distinct rp.user_id u, private.fs_place_th(pl.kind, pl.code) || ' ' || private.fs_day_th(r.day) txt
        from public.fs_reports r join public.fs_places pl on pl.id = r.place_id join public.fs_report_people rp on rp.report_id = r.id where r.id = any (v_drop) and rp.user_id is not null) z group by z.u loop
      perform private.push_notify(array[v_el.u], 'กิจกรรม 5ส.: แก้ไขผลตรวจ', left('ยกเลิกผลตรวจ ' || v_el.txt, 380), '#/repair/5s/me', 'fives-edit');
    end loop;
  end if;
  return jsonb_build_object('done', v_done);
end $$;

-- p {issues, note?, photo_wide?, photo_close?, last?: [names]}; a key left out keeps the old value
create function public.fs_edit(p_id uuid, p_version int, p jsonb, p_reason text) returns void language plpgsql security definer set search_path to '' as $$
declare v_r public.fs_reports; v_pl public.fs_places; v_iss text[]; v_note text; v_w text; v_c text; v_reason text := nullif(private.fs_person(p_reason), ''); v_name text := private.fs_actor();
  v_last0 text[]; v_last text[]; v_to uuid[] := '{}';
begin
  if not private.fs_on() then raise exception 'งานกิจกรรม 5ส. ปิดให้บริการชั่วคราว' using errcode = '42501'; end if;
  select * into v_r from public.fs_reports r where r.id = p_id for update;
  if v_r.id is null or not private.fs_can(v_r.place_id, 'head') then raise exception 'แก้ไขได้เฉพาะหัวหน้าหรือผู้ดูแล 5ส.' using errcode = '42501'; end if;
  select * into v_pl from public.fs_places e where e.id = v_r.place_id;
  perform private.fs_need_open(v_pl.term_id);
  if char_length(coalesce(v_reason, '')) not between 3 and 300 then raise exception 'กรอกเหตุผล 3–300 ตัวอักษร'; end if;
  if v_r.status = 'cancelled' then raise exception 'รายงานนี้ถูกยกเลิกแล้ว'; end if;
  if p_version is distinct from v_r.version then raise exception 'มีคนแก้รายงานนี้ก่อนแล้ว กรุณาเปิดใหม่' using errcode = 'PT409'; end if;
  v_note := case when p ? 'note' then nullif(private.fs_person(p ->> 'note'), '') else v_r.note end;
  v_w := case when p ? 'photo_wide' then p ->> 'photo_wide' else v_r.photo_wide end; v_c := case when p ? 'photo_close' then p ->> 'photo_close' else v_r.photo_close end;
  v_iss := private.fs_check(v_pl, v_r.day, case when p ? 'issues' then p -> 'issues' else to_jsonb(v_r.issues) end, v_note, v_w, v_c, array[v_r.photo_wide, v_r.photo_close]);
  v_last0 := array(select rp.name from public.fs_report_people rp where rp.report_id = p_id and rp.as_role = 'last' order by rp.name); v_last := v_last0;
  if v_pl.kind = 'room' and jsonb_typeof(p -> 'last') = 'array' then
    v_last := array(select distinct private.fs_person(n.value) nm from jsonb_array_elements_text(p -> 'last') n where private.fs_person(n.value) <> '' order by nm);
    if cardinality(v_last) > 5 or exists (select 1 from unnest(v_last) u where char_length(u) not between 2 and 120) then raise exception 'ชื่อครูคาบสุดท้ายไม่ถูกต้อง'; end if;
  end if;
  if v_iss = v_r.issues and v_note is not distinct from v_r.note and v_w is not distinct from v_r.photo_wide and v_c is not distinct from v_r.photo_close and v_last = v_last0 then raise exception 'ไม่มีอะไรเปลี่ยน'; end if;
  -- everybody who was or becomes responsible hears about a changed result
  v_to := array(select rp.user_id from public.fs_report_people rp where rp.report_id = p_id and rp.user_id is not null);
  if v_last <> v_last0 then
    delete from public.fs_report_people where report_id = p_id and as_role = 'last' and not (name = any (v_last));
    insert into public.fs_report_people (report_id, as_role, user_id, name) select p_id, 'last', (select a.uid from private.fs_accounts() a where a.k = private.fs_name_key(u)), u from unnest(v_last) u on conflict do nothing;
    v_to := v_to || array(select rp.user_id from public.fs_report_people rp where rp.report_id = p_id and rp.user_id is not null);
  end if;
  update public.fs_reports set issues = v_iss, note = v_note, photo_wide = v_w, photo_close = v_c, version = version + 1,
      log = log || jsonb_build_object('at', now(), 'by', v_name, 'act', 'edit', 'reason', v_reason,
        'before', jsonb_build_object('issues', v_r.issues, 'note', v_r.note, 'photo_wide', v_r.photo_wide, 'photo_close', v_r.photo_close, 'last', v_last0),
        'after', jsonb_build_object('issues', v_iss, 'note', v_note, 'photo_wide', v_w, 'photo_close', v_c, 'last', v_last))
    where id = p_id;
  if v_r.status = 'confirmed' and (v_iss <> v_r.issues or v_last <> v_last0) and (v_iss <> '{}' or v_r.issues <> '{}') and cardinality(v_to) > 0 and (select s.notify from public.fs_settings s where s.id = 1) then
    perform private.push_notify(array(select distinct u from unnest(v_to) u), 'กิจกรรม 5ส.: แก้ไขผลตรวจ',
      private.fs_day_th(v_r.day) || ' · ' || private.fs_place_th(v_pl.kind, v_pl.code) || ' แก้เป็น: ' || private.fs_issue_th(v_iss), '#/repair/5s/me', 'fives-edit');
  end if;
end $$;

-- ---------- results ----------
-- may the caller see the general results page: staff always; students when the switch allows it or they are on the team of this term
create function private.fs_sees() returns boolean language sql stable security definer set search_path to '' as $$
  select private.fs_on() and (coalesce(private.is_staff(), false) or private.fs_admin() or (private.fs_viewer()
    and ((select s.students_view from public.fs_settings s where s.id = 1) or exists (select 1 from public.fs_team m where m.user_id = auth.uid() and m.term_id = private.fs_term())))) $$;

-- confirmed findings of the running term; no inspector, no note, no history
create function public.fs_feed(p_kind text default null, p_grp text default null, p_from date default null, p_to date default null, p_offset int default 0) returns jsonb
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

-- own numbers only; owner, last period and advisor stay apart
create function public.fs_mine(p_term uuid default null) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_t uuid := coalesce(p_term, private.fs_term());
begin
  if not private.fs_on() or not coalesce(private.is_staff(), false) then raise exception 'หน้านี้สำหรับบุคลากร' using errcode = '42501'; end if;
  return (with w as (select rp.as_role, r.day, pl.code, pl.kind, r.issues, r.photo_wide, r.photo_close from public.fs_report_people rp join public.fs_reports r on r.id = rp.report_id join public.fs_places pl on pl.id = r.place_id
        where rp.user_id = auth.uid() and pl.term_id = v_t and r.status = 'confirmed' and r.issues <> '{}'),
      c as (select a.as_role, jsonb_build_object('times', count(w.day), 'dirty', count(*) filter (where 'dirty' = any (w.issues)), 'light', count(*) filter (where 'light' = any (w.issues)), 'fan', count(*) filter (where 'fan' = any (w.issues)),
          'ac', count(*) filter (where 'ac' = any (w.issues)), 'tv', count(*) filter (where 'tv' = any (w.issues))) j from (values ('keeper'), ('last'), ('advisor')) a(as_role) left join w on w.as_role = a.as_role group by a.as_role)
    select (select jsonb_object_agg(c.as_role, c.j) from c) || jsonb_build_object('term', v_t,
      'terms', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'year', t.year, 'term', t.term) order by t.year desc, t.term desc) from public.fs_terms t where t.status <> 'draft'), '[]'),
      'rows', coalesce((select jsonb_agg(to_jsonb(q) order by q.day desc, q.code) from (select * from w order by w.day desc, w.code limit 300) q), '[]')));
end $$;

-- ---------- photos: private bucket, <place>/<yyyymmdd>-<wide|close>-<ms>.jpg ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fives-files', 'fives-files', false, 5242880, array['image/jpeg']) on conflict (id) do nothing;
create function private.fs_upload_ok(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(p_name ~ '^[0-9a-f-]{36}/[0-9]{8}-(wide|close)-[0-9]{1,16}\.jpg$' and private.fs_on()
    and private.fs_can(private.as_uuid(split_part(p_name, '/', 1)), 'inspector')
    and (select count(*) from storage.objects o where o.bucket_id = 'fives-files' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 120, false) $$;
-- one indexed lookup per file: own team, or the photo of a confirmed report of the running term
create function private.fs_photo_ok(p_name text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.fs_on() and (private.fs_can(private.as_uuid(split_part(p_name, '/', 1)), 'inspector') or coalesce(private.my_role() = 'executive', false)
    or (private.fs_sees() and exists (select 1 from public.fs_reports r join public.fs_places pl on pl.id = r.place_id
      where r.place_id = private.as_uuid(split_part(p_name, '/', 1)) and r.status = 'confirmed' and p_name in (r.photo_wide, r.photo_close)
        and (pl.term_id = private.fs_term() or exists (select 1 from public.fs_report_people rp where rp.report_id = r.id and rp.user_id = auth.uid()))))), false) $$;
create policy "fives files upload" on storage.objects for insert to authenticated with check (bucket_id = 'fives-files' and private.fs_upload_ok(name));
create policy "fives files read" on storage.objects for select to authenticated using (bucket_id = 'fives-files' and (owner = (select auth.uid()) or private.fs_photo_ok(name)));

-- ---------- rights of every function ----------
do $r$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.pronamespace = 'public'::regnamespace pub, p.proname nm from pg_proc p where p.proname like 'fs\_%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.pub or f.nm in ('fs_upload_ok', 'fs_photo_ok') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $r$;
