-- กิจกรรม 5ส. (1 of 3): tables, roles, service switch, term data. Spec: docs/specs/2026-12-20-five-s-design.md
-- Installed 20 Dec 2026 (owner approved). Order: fs_core, fs_inspect, fs_reports. The switch stays OFF after install.
-- Every table: RLS on, no policy, no grant; people reach the data only through the fs_* functions, which check the role themselves.
do $g$ begin
  if exists (select 1 from pg_class c where c.relname like 'fs\_%' and c.relkind in ('r', 'v') and c.relnamespace in ('public'::regnamespace, 'private'::regnamespace))
    or exists (select 1 from pg_proc p where p.proname like 'fs\_%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)) then
    raise exception 'the name fs_ is already used in this database: stop and ask the owner'; end if;
  if to_regprocedure('private.norm_name(text)') is null or to_regprocedure('private.as_uuid(text)') is null or to_regprocedure('private.repair_has(text)') is null
    or to_regprocedure('private.readonly_guard()') is null or to_regprocedure('private.push_notify(uuid[],text,text,text,text)') is null then
    raise exception 'a shared helper function is missing: patch by hand'; end if;
end $g$;

create table public.fs_settings (
  id int primary key default 1 check (id = 1),
  rooms boolean not null default true, areas boolean not null default true,
  notify boolean not null default true, students_view boolean not null default true
);
insert into public.fs_settings (id) values (1);

create table public.fs_terms (
  id uuid primary key default gen_random_uuid(),
  year int not null check (year between 2560 and 2700), term int not null check (term in (1, 2)),
  starts date not null, ends date not null, check (ends > starts and ends - starts <= 300),
  status text not null default 'draft' check (status in ('draft', 'active', 'closed')),
  created_at timestamptz not null default now(), unique (year, term)
);
create unique index fs_terms_one_active on public.fs_terms (status) where status = 'active';

create table public.fs_places (
  id uuid primary key default gen_random_uuid(),
  term_id uuid not null references public.fs_terms (id),
  kind text not null check (kind in ('room', 'area')),
  code text not null check (char_length(code) between 1 and 40), grp text not null check (char_length(grp) between 1 and 40),
  classes text[] not null default '{}', detail text check (char_length(detail) <= 300),
  active boolean not null default true, unique (term_id, kind, code)
);
create index fs_places_grp on public.fs_places (term_id, kind, grp);

-- the owners of a room / the advisors of an area; cls = the class the advisor belongs to ('' for rooms): one area may be shared by two classes
create table public.fs_keepers (
  id uuid primary key default gen_random_uuid(),
  place_id uuid not null references public.fs_places (id) on delete cascade,
  cls text not null default '', user_id uuid references public.profiles (id) on delete set null,
  name text not null check (char_length(name) between 2 and 120), unique (place_id, cls, name)
);
create index fs_keepers_user on public.fs_keepers (user_id);

create table public.fs_last_teachers (
  id uuid primary key default gen_random_uuid(),
  place_id uuid not null references public.fs_places (id) on delete cascade,
  dow int not null check (dow between 1 and 5), period int not null check (period between 1 and 15),
  user_id uuid references public.profiles (id) on delete set null,
  name text not null check (char_length(name) between 2 and 120), unique (place_id, dow, name)
);
create index fs_last_teachers_user on public.fs_last_teachers (user_id);

create table public.fs_team (
  id uuid primary key default gen_random_uuid(),
  term_id uuid references public.fs_terms (id), user_id uuid not null references public.profiles (id) on delete cascade,
  name text not null, role text not null check (role in ('inspector', 'head', 'admin')),
  kind text check (kind in ('room', 'area')), grp text,
  check ((role = 'admin' and term_id is null and kind is null and grp is null) or (role <> 'admin' and term_id is not null and kind is not null and grp is not null))
);
create unique index fs_team_one on public.fs_team (user_id, role, coalesce(term_id, '00000000-0000-0000-0000-000000000000'::uuid), coalesce(kind, ''), coalesce(grp, ''));
create index fs_team_term on public.fs_team (term_id, kind, grp);

do $t$ declare f text; begin
  foreach f in array array['fs_settings', 'fs_terms', 'fs_places', 'fs_keepers', 'fs_last_teachers', 'fs_team'] loop
    execute format('alter table public.%I enable row level security', f);
    execute format('revoke all on public.%I from public, anon, authenticated', f);
    execute format('create trigger zz_readonly_guard before insert or update or delete on public.%I for each statement execute function private.readonly_guard()', f);
  end loop;
end $t$;

-- ---------- service switch: tk_switch.fives (off until the owner says so) ----------
alter table private.tk_switch add column fives boolean not null default false;
do $p$ declare v_def text; v_new text; begin
  v_def := pg_get_functiondef('public.tk_status()'::regprocedure);
  v_new := replace(v_def, '''sec'', s.sec,', '''sec'', s.sec, ''fives'', s.fives,');
  if v_new = v_def then raise exception 'tk_status changed: patch by hand'; end if;
  execute v_new;
  v_def := pg_get_functiondef('public.tk_set_status(jsonb)'::regprocedure);
  v_new := replace(v_def, 'sec = coalesce((p ->> ''sec'')::boolean, sec),', 'sec = coalesce((p ->> ''sec'')::boolean, sec), fives = coalesce((p ->> ''fives'')::boolean, fives),');
  if v_new = v_def then raise exception 'tk_set_status changed: patch by hand'; end if;
  execute v_new;
  v_def := pg_get_functiondef('private.tk_admin_audit()'::regprocedure);
  v_new := replace(v_def, '|| '' · ความปลอดภัย '' ||', '|| '' · 5ส. '' || case when coalesce((v_row ->> ''fives'')::boolean, false) then ''เปิด'' else ''ปิด'' end || '' · ความปลอดภัย '' ||');
  if v_new = v_def then raise exception 'tk_admin_audit changed: patch by hand'; end if;
  execute v_new;
  v_def := pg_get_functiondef('public.tk_audit(date,date,text,text,integer)'::regprocedure);
  v_new := replace(v_def, '''inv'', ''sys'', ''sec'')', '''inv'', ''sys'', ''sec'', ''fives'')');
  if v_new = v_def then raise exception 'tk_audit changed: patch by hand'; end if;
  execute v_new;
end $p$;

-- ---------- helpers ----------
create function private.fs_today() returns date language sql stable security definer set search_path to '' as $$ select (now() at time zone 'Asia/Bangkok')::date $$;
-- the service is open for the caller: switch on, or the caller is a TK ONE admin (who may test while it is off)
create function private.fs_on() returns boolean language sql stable security definer set search_path to '' as $$
  select auth.uid() is not null and (coalesce((select s.fives from private.tk_switch s where s.id = 1), false) or private.repair_has('admin')) $$;
create function private.fs_admin() returns boolean language sql stable security definer set search_path to '' as $$
  select private.repair_has('admin') or (coalesce(private.is_staff(), false)
    and exists (select 1 from public.fs_team t where t.user_id = auth.uid() and t.role = 'admin')) $$;
-- staff and student accounts; pending, none, intern and the gate devices are nobody here
create function private.fs_viewer() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(private.is_staff(), false) or coalesce(private.my_role() = 'parent', false) $$;
create function private.fs_term() returns uuid language sql stable security definer set search_path to '' as $$ select t.id from public.fs_terms t where t.status = 'active' $$;
create function private.fs_can_grp(p_term uuid, p_kind text, p_grp text, p_role text) returns boolean language sql stable security definer set search_path to '' as $$
  select private.fs_admin() or (private.fs_viewer() and exists (select 1 from public.fs_team t where t.user_id = auth.uid() and t.term_id = p_term and t.kind = p_kind and t.grp = p_grp
    and (t.role = 'head' or t.role = p_role))) $$;
create function private.fs_can(p_place uuid, p_role text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select private.fs_can_grp(p.term_id, p.kind, p.grp, p_role) from public.fs_places p where p.id = p_place), false) $$;
create function private.fs_need_admin() returns void language plpgsql stable security definer set search_path to '' as $$
begin
  if not private.fs_on() or not private.fs_admin() then raise exception 'เฉพาะผู้ดูแล 5ส.' using errcode = '42501'; end if;
end $$;
create function private.fs_need_open(p_term uuid) returns void language plpgsql stable security definer set search_path to '' as $$
declare v_st text;
begin
  select t.status into v_st from public.fs_terms t where t.id = p_term;
  if v_st is null then raise exception 'ไม่พบเทอมนี้'; end if;
  if v_st = 'closed' then raise exception 'เทอมนี้ปิดแล้ว แก้ไขไม่ได้ ผู้ดูแลต้องเปิดเทอมก่อน'; end if;
end $$;
create function private.fs_log(p_action text, p_detail text) returns void language sql volatile security definer set search_path to '' as $$
  insert into private.tk_admin_log (by_user, by_name, service, action, detail)
  select auth.uid(), (select coalesce(nullif(p.name, ''), p.email) from public.profiles p where p.id = auth.uid()), 'fives', p_action, left(p_detail, 300) $$;
create function private.fs_text(p text) returns text language sql immutable security definer set search_path to '' as $$
  select trim(regexp_replace(translate(coalesce(p, ''), '๐๑๒๓๔๕๖๗๘๙', '0123456789'), '\s+', ' ', 'g')) $$;
create function private.fs_person(p text) returns text language sql immutable security definer set search_path to '' as $$
  select trim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g')) $$;
-- a name without title and spaces, only for comparing
create function private.fs_name_key(p text) returns text language sql stable security definer set search_path to '' as $$
  select regexp_replace(regexp_replace(trim(private.norm_name(private.fs_person(p))), '^(ว่าที่\s*(ร\.?ต\.?|ร้อยตรี)\s*(หญิง)?|นางสาว|น\.\s*ส\.|นาย|นาง|ดร\.)\s*', ''), '\s+', '', 'g') $$;
-- staff accounts by name key, only names that belong to exactly one account
create function private.fs_accounts() returns table (k text, uid uuid) language sql stable security definer set search_path to '' as $$
  select x.nk, (array_agg(x.id))[1] from (select private.fs_name_key(p.name) nk, p.id from public.profiles p
    where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')) x
  where char_length(x.nk) >= 4 group by x.nk having count(*) = 1 $$;
-- accounts already chosen in this term, by name key (a choice made by hand for a name that two accounts share stays valid for every room)
create function private.fs_choices(p_term uuid) returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_object_agg(z.nk, z.uid), '{}') from (
    select x.nk, (array_agg(x.user_id))[1] uid from (
      select private.fs_name_key(k.name) nk, k.user_id from public.fs_keepers k join public.fs_places p on p.id = k.place_id where p.term_id = p_term and k.user_id is not null
      union select private.fs_name_key(l.name), l.user_id from public.fs_last_teachers l join public.fs_places p on p.id = l.place_id where p.term_id = p_term and l.user_id is not null) x
    where x.nk <> '' group by x.nk having count(*) = 1) z $$;
-- of these names, the ones that belong to more than one account
create function private.fs_shared(p_names text[]) returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(u.nm order by u.nm), '[]') from (select distinct unnest(p_names) nm) u
    where private.fs_name_key(u.nm) in (select x.nk from (select private.fs_name_key(pr.name) nk from public.profiles pr
      where pr.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')) x where char_length(x.nk) >= 4 group by x.nk having count(*) > 1) $$;
-- fills the empty account links of one term: p_keep = choices read before an import replaced the rows
create function private.fs_link(p_term uuid, p_keep jsonb default '{}') returns int language plpgsql security definer set search_path to '' as $$
declare v_a int; v_b int; v_map jsonb;
begin
  v_map := coalesce((select jsonb_object_agg(a.k, a.uid) from private.fs_accounts() a), '{}') || coalesce(p_keep, '{}') || private.fs_choices(p_term);
  update public.fs_keepers k set user_id = (v_map ->> private.fs_name_key(k.name))::uuid
    where k.user_id is null and v_map ? private.fs_name_key(k.name) and k.place_id in (select p.id from public.fs_places p where p.term_id = p_term);
  get diagnostics v_a = row_count;
  update public.fs_last_teachers l set user_id = (v_map ->> private.fs_name_key(l.name))::uuid
    where l.user_id is null and v_map ? private.fs_name_key(l.name) and l.place_id in (select p.id from public.fs_places p where p.term_id = p_term);
  get diagnostics v_b = row_count;
  -- reports sent before the teacher had an account: only the empty link is filled, names and counts stay (the table comes with fs_inspect)
  if to_regclass('public.fs_report_people') is not null then
    update public.fs_report_people rp set user_id = (v_map ->> private.fs_name_key(rp.name))::uuid
      where rp.user_id is null and v_map ? private.fs_name_key(rp.name)
        and rp.report_id in (select r.id from public.fs_reports r join public.fs_places p on p.id = r.place_id where p.term_id = p_term);
  end if;
  return v_a + v_b;
end $$;
-- 'ม.2/24-25' -> {ม.2/24, ม.2/25}; null when the text is not a class
create function private.fs_classes(p text) returns text[] language plpgsql immutable security definer set search_path to '' as $$
declare v text := regexp_replace(private.fs_text(p), '\s', '', 'g'); v_part text; v_out text[] := '{}'; v_g text; v_a int; v_b int;
begin
  if v !~ '^ม\.?[1-6]/[0-9]{1,2}(-[0-9]{1,2})?(,[0-9]{1,2}(-[0-9]{1,2})?)*$' then return null; end if;
  v_g := substring(v from '[1-6]');
  foreach v_part in array string_to_array(split_part(v, '/', 2), ',') loop
    v_a := split_part(v_part, '-', 1)::int; v_b := coalesce(nullif(split_part(v_part, '-', 2), '')::int, v_a);
    if v_a < 1 or v_b < v_a or v_b - v_a > 10 then return null; end if;
    v_out := v_out || array(select 'ม.' || v_g || '/' || n from generate_series(v_a, v_b) n);
  end loop;
  return v_out;
end $$;

-- ---------- who am I ----------
create function public.fs_me() returns jsonb language sql stable security definer set search_path to '' as $$
  select case when not private.fs_on() or not private.fs_viewer() then jsonb_build_object('on', false, 'admin', false) else jsonb_build_object(
    'on', true, 'admin', private.fs_admin(), 'tk_admin', private.repair_has('admin'), 'staff', coalesce(private.is_staff(), false),
    'executive', coalesce(private.my_role() = 'executive', false), 'today', private.fs_today(),
    'settings', (select to_jsonb(s) - 'id' from public.fs_settings s where s.id = 1),
    'term', (select jsonb_build_object('id', t.id, 'year', t.year, 'term', t.term, 'starts', t.starts, 'ends', t.ends) from public.fs_terms t where t.status = 'active'),
    'roles', coalesce((select jsonb_agg(jsonb_build_object('role', m.role, 'kind', m.kind, 'grp', m.grp) order by m.kind desc, m.grp)
      from public.fs_team m where m.user_id = auth.uid() and (m.term_id is null or m.term_id = private.fs_term())), '[]'),
    'groups', coalesce((select jsonb_agg(jsonb_build_object('kind', g.kind, 'grp', g.grp, 'n', g.n) order by g.kind desc, g.grp)
      from (select p.kind, p.grp, count(*) n from public.fs_places p where p.term_id = private.fs_term() and p.active group by p.kind, p.grp) g), '[]')) end $$;

-- ---------- terms ----------
create function public.fs_term_save(p jsonb) returns uuid language plpgsql security definer set search_path to '' as $$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_from date; v_to date; v_year int; v_term int;
begin
  perform private.fs_need_admin();
  v_from := (p ->> 'starts')::date; v_to := (p ->> 'ends')::date; v_year := (p ->> 'year')::int; v_term := (p ->> 'term')::int;
  if v_year is null or v_year not between 2560 and 2700 or v_term is null or v_term not in (1, 2) then raise exception 'ปีการศึกษาหรือเทอมไม่ถูกต้อง'; end if;
  if v_from is null or v_to is null or v_to <= v_from or v_to - v_from > 300 then raise exception 'วันเริ่มและวันจบไม่ถูกต้อง'; end if;
  perform pg_advisory_xact_lock(hashtext('fs_terms'));
  if exists (select 1 from public.fs_terms t where t.year = v_year and t.term = v_term and t.id is distinct from v_id) then raise exception 'มีเทอม %/% อยู่แล้ว', v_term, v_year; end if;
  if exists (select 1 from public.fs_terms t where t.id is distinct from v_id and t.starts <= v_to and t.ends >= v_from) then raise exception 'ช่วงวันที่ซ้อนกับเทอมอื่น'; end if;
  if v_id is null then
    insert into public.fs_terms (year, term, starts, ends) values (v_year, v_term, v_from, v_to) returning id into v_id;
  else
    perform private.fs_need_open(v_id);
    update public.fs_terms set year = v_year, term = v_term, starts = v_from, ends = v_to where id = v_id;
  end if;
  perform private.fs_log('บันทึกเทอม', format('เทอม %s/%s (%s ถึง %s)', v_term, v_year, v_from, v_to));
  return v_id;
end $$;

-- rooms and areas only, never the teachers' names
create function public.fs_term_copy(p_from uuid, p_to uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_n int;
begin
  perform private.fs_need_admin(); perform private.fs_need_open(p_to);
  if p_from = p_to or not exists (select 1 from public.fs_terms t where t.id = p_from) then raise exception 'เลือกเทอมต้นทาง'; end if;
  insert into public.fs_places (term_id, kind, code, grp, classes, detail)
    select p_to, o.kind, o.code, o.grp, o.classes, o.detail from public.fs_places o where o.term_id = p_from and o.active
    on conflict (term_id, kind, code) do nothing;
  get diagnostics v_n = row_count;
  perform private.fs_log('คัดลอกห้องและเขต', v_n || ' รายการ');
  return jsonb_build_object('places', v_n);
end $$;

create function public.fs_term_status(p_id uuid, p_status text) returns void language plpgsql security definer set search_path to '' as $$
declare v_t public.fs_terms;
begin
  perform private.fs_need_admin();
  if p_status is null or p_status not in ('draft', 'active', 'closed') then raise exception 'สถานะไม่ถูกต้อง'; end if;
  perform pg_advisory_xact_lock(hashtext('fs_terms'));
  select * into v_t from public.fs_terms t where t.id = p_id for update;
  if v_t.id is null then raise exception 'ไม่พบเทอมนี้'; end if;
  if p_status = 'active' then update public.fs_terms set status = 'closed' where status = 'active' and id <> p_id; end if;
  update public.fs_terms set status = p_status where id = p_id;
  if p_status = 'active' then perform private.fs_link(p_id); end if;
  perform private.fs_log('เปลี่ยนสถานะเทอม', format('เทอม %s/%s: %s', v_t.term, v_t.year, case p_status when 'active' then 'ใช้งาน' when 'closed' then 'ปิด' else 'ร่าง' end));
end $$;

create function public.fs_setup(p_term uuid default null) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_t uuid;
begin
  perform private.fs_need_admin();
  select t.id into v_t from public.fs_terms t where p_term is null or t.id = p_term order by (t.status = 'active') desc, t.year desc, t.term desc limit 1;
  return jsonb_build_object(
    'terms', coalesce((select jsonb_agg(to_jsonb(t) - 'created_at' order by t.year desc, t.term desc) from public.fs_terms t), '[]'),
    'term', v_t, 'settings', (select to_jsonb(s) - 'id' from public.fs_settings s where s.id = 1),
    'places', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'code', p.code, 'grp', p.grp, 'classes', p.classes, 'detail', p.detail, 'active', p.active,
        'keepers', coalesce((select jsonb_agg(jsonb_build_object('name', k.name, 'cls', k.cls, 'user_id', k.user_id) order by k.cls, k.name) from public.fs_keepers k where k.place_id = p.id), '[]'),
        'last', coalesce((select jsonb_agg(jsonb_build_object('dow', l.dow, 'period', l.period, 'name', l.name, 'user_id', l.user_id) order by l.dow, l.name) from public.fs_last_teachers l where l.place_id = p.id), '[]'))
      order by p.kind desc, p.grp, p.code) from public.fs_places p where p.term_id = v_t), '[]'),
    'team', coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', m.name, 'role', m.role, 'kind', m.kind, 'grp', m.grp,
        'student', (select pr.role = 'parent' from public.profiles pr where pr.id = m.user_id)) order by m.name, m.role)
      from public.fs_team m where m.term_id = v_t or m.term_id is null), '[]'),
    'warn', jsonb_build_object(
      'no_keeper', coalesce((select jsonb_agg(p.code order by p.code) from public.fs_places p where p.term_id = v_t and p.active and p.kind = 'room' and not exists (select 1 from public.fs_keepers k where k.place_id = p.id)), '[]'),
      'no_advisor', coalesce((select jsonb_agg(p.code order by p.code) from public.fs_places p where p.term_id = v_t and p.active and p.kind = 'area' and not exists (select 1 from public.fs_keepers k where k.place_id = p.id)), '[]'),
      'unmatched', coalesce((select jsonb_agg(u.name order by u.name) from (
          select k.name from public.fs_keepers k join public.fs_places p on p.id = k.place_id where p.term_id = v_t and p.active and k.user_id is null
          union select l.name from public.fs_last_teachers l join public.fs_places p on p.id = l.place_id where p.term_id = v_t and p.active and l.user_id is null) u), '[]'),
      'shared', private.fs_shared(array(
          select k.name from public.fs_keepers k join public.fs_places p on p.id = k.place_id where p.term_id = v_t and p.active and k.user_id is null
          union select l.name from public.fs_last_teachers l join public.fs_places p on p.id = l.place_id where p.term_id = v_t and p.active and l.user_id is null)),
      'no_head', coalesce((select jsonb_agg(distinct p.grp) from public.fs_places p where p.term_id = v_t and p.active and p.kind = 'room'
          and not exists (select 1 from public.fs_team m where m.term_id = v_t and m.role = 'head' and m.kind = p.kind and m.grp = p.grp)), '[]')));
end $$;

-- ---------- Excel import: p_rows = [{row, grp, code, detail, names[], dow, period, name}] (the page reads the file) ----------
-- Nothing is saved when a row is wrong. keepers / advisors / last: only the rooms in the file change. rooms / areas: a room missing from the file
-- is switched off, but only in the buildings / grades the file contains.
create function public.fs_import(p_term uuid, p_what text, p_rows jsonb, p_save boolean default false) returns jsonb
 language plpgsql security definer set search_path to '' as $$
declare v_row jsonb; v_no int; v_code text; v_grp text; v_cls text[]; v_one text; v_names text[]; v_nm text; v_dow int; v_per int; v_pid uuid; v_hit boolean;
  v_kind text := case when p_what in ('areas', 'advisors') then 'area' else 'room' end;
  v_err jsonb := '[]'; v_acc jsonb[] := '{}'; v_ok jsonb; v_seen jsonb := '{}'; v_add int := 0; v_chg int := 0; v_same int := 0; v_gone text[] := '{}'; v_un jsonb := '[]'; v_keep jsonb := '{}'; v_done boolean := false;
begin
  perform private.fs_need_admin(); perform private.fs_need_open(p_term);
  if p_what is null or p_what not in ('rooms', 'areas', 'keepers', 'advisors', 'last') then raise exception 'ชนิดไฟล์ไม่ถูกต้อง'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'ไม่มีข้อมูลในไฟล์'; end if;
  if jsonb_array_length(p_rows) > 5000 then raise exception 'ไฟล์ใหญ่เกินไป (ไม่เกิน 5,000 แถว)'; end if;
  perform pg_advisory_xact_lock(hashtext('fs_import'));

  for v_row in select j.value from jsonb_array_elements(p_rows) j loop
    v_no := coalesce((v_row ->> 'row')::int, 0); v_code := private.fs_text(v_row ->> 'code'); v_grp := private.fs_text(v_row ->> 'grp');
    if v_kind = 'area' then
      v_code := regexp_replace(v_code, '\s', '', 'g'); v_cls := private.fs_classes(v_code);
      if v_cls is null then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ห้องเรียนต้องเขียนแบบ ม.2/1 หรือ ม.2/24-25: ' || left(v_code, 30)); continue; end if;
      v_code := regexp_replace(v_code, '^ม\.?', 'ม.');
    end if;
    if v_code = '' or char_length(v_code) > 40 then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ไม่มีเลขห้อง หรือยาวเกินไป'); continue; end if;

    if p_what in ('rooms', 'areas') then
      if v_kind = 'area' then v_grp := split_part(v_code, '/', 1);
      elsif v_grp ~ '^[0-9]+$' then v_grp := 'อาคาร ' || v_grp; end if;
      if v_grp = '' or char_length(v_grp) > 40 then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ห้อง ' || v_code || ' ไม่มีชื่ออาคาร'); continue; end if;
      if char_length(coalesce(v_row ->> 'detail', '')) > 300 then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'รายละเอียดยาวเกิน 300 ตัวอักษร'); continue; end if;
      if v_seen ? v_code then v_err := v_err || jsonb_build_object('row', v_no, 'msg', v_code || ' ซ้ำกับแถว ' || (v_seen ->> v_code)); continue; end if;
      v_seen := v_seen || jsonb_build_object(v_code, v_no);
      v_acc := array_append(v_acc, jsonb_build_object('code', v_code, 'grp', v_grp, 'classes', to_jsonb(coalesce(v_cls, '{}')), 'detail', nullif(private.fs_person(v_row ->> 'detail'), '')));

    elsif p_what in ('keepers', 'advisors') then
      select coalesce(array_agg(distinct private.fs_person(n.value)), '{}') into v_names from jsonb_array_elements_text(coalesce(v_row -> 'names', '[]')) n where private.fs_person(n.value) <> '';
      if cardinality(v_names) = 0 then v_err := v_err || jsonb_build_object('row', v_no, 'msg', v_code || ' ไม่มีชื่อครู'); continue; end if;
      if exists (select 1 from unnest(v_names) u where char_length(u) not between 2 and 120) then v_err := v_err || jsonb_build_object('row', v_no, 'msg', v_code || ' ชื่อครูสั้นหรือยาวเกินไป'); continue; end if;
      foreach v_one in array case when v_kind = 'area' then v_cls else array[v_code] end loop
        if v_seen ? v_one then v_err := v_err || jsonb_build_object('row', v_no, 'msg', v_one || ' ซ้ำกับแถว ' || (v_seen ->> v_one)); continue; end if;
        v_seen := v_seen || jsonb_build_object(v_one, v_no); v_hit := false;
        for v_pid in select p.id from public.fs_places p where p.term_id = p_term and p.kind = v_kind and case when v_kind = 'area' then v_one = any (p.classes) else p.code = v_one end loop
          v_hit := true;
          v_acc := array_append(v_acc, jsonb_build_object('place', v_pid, 'cls', case when v_kind = 'area' then v_one else '' end, 'names', to_jsonb(v_names)));
        end loop;
        if not v_hit then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ไม่รู้จัก ' || case v_kind when 'area' then 'เขตของ ' else 'ห้อง ' end || v_one || ' (นำเข้าห้อง / เขตก่อน)'); end if;
      end loop;

    else
      v_one := regexp_replace(private.fs_text(v_row ->> 'dow'), '^วัน|\.$', '', 'g');
      v_dow := case when v_one in ('1', 'จ', 'จันทร์') then 1 when v_one in ('2', 'อ', 'อังคาร') then 2 when v_one in ('3', 'พ', 'พุธ') then 3 when v_one in ('4', 'พฤ', 'พฤหัส', 'พฤหัสบดี') then 4 when v_one in ('5', 'ศ', 'ศุกร์') then 5 end;
      v_one := private.fs_text(v_row ->> 'period'); v_per := case when v_one ~ '^[0-9]{1,2}$' then v_one::int end; v_nm := private.fs_person(v_row ->> 'name');
      if v_dow is null then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ห้อง ' || v_code || ' วันไม่ถูกต้อง (จันทร์–ศุกร์)'); continue; end if;
      if v_per is null or v_per not between 1 and 15 then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ห้อง ' || v_code || ' คาบไม่ถูกต้อง (1–15)'); continue; end if;
      if char_length(v_nm) not between 2 and 120 then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ห้อง ' || v_code || ' ไม่มีชื่อครู'); continue; end if;
      v_pid := (select p.id from public.fs_places p where p.term_id = p_term and p.kind = 'room' and p.code = v_code);
      if v_pid is null then v_err := v_err || jsonb_build_object('row', v_no, 'msg', 'ไม่รู้จักห้อง ' || v_code || ' (นำเข้าห้องก่อน)'); continue; end if;
      v_acc := array_append(v_acc, jsonb_build_object('place', v_pid, 'dow', v_dow, 'period', v_per, 'name', v_nm));
    end if;
  end loop;
  v_ok := to_jsonb(v_acc);

  if p_what in ('rooms', 'areas') then
    with n as (select x.code, x.grp, array(select jsonb_array_elements_text(x.classes)) cl, x.detail from jsonb_to_recordset(v_ok) x(code text, grp text, classes jsonb, detail text)),
         j as (select e.id, (e.active and e.grp = n.grp and e.classes = n.cl and e.detail is not distinct from n.detail) eq from n left join public.fs_places e on e.term_id = p_term and e.kind = v_kind and e.code = n.code)
    select count(*) filter (where j.id is null), count(*) filter (where j.id is not null and not j.eq), count(*) filter (where j.eq) into v_add, v_chg, v_same from j;
    select coalesce(array_agg(e.code order by e.code), '{}') into v_gone from public.fs_places e
      where e.term_id = p_term and e.kind = v_kind and e.active and e.grp in (select x ->> 'grp' from jsonb_array_elements(v_ok) x) and e.code not in (select x ->> 'code' from jsonb_array_elements(v_ok) x);
  elsif p_what in ('keepers', 'advisors') then
    with n as (select x.place, x.cls, array(select nn.value from jsonb_array_elements_text(x.names) nn order by nn.value) nm from jsonb_to_recordset(v_ok) x(place uuid, cls text, names jsonb)),
         j as (select n.nm, (select array_agg(k.name order by k.name) from public.fs_keepers k where k.place_id = n.place and k.cls = n.cls) om from n)
    select count(*) filter (where j.om is null), count(*) filter (where j.om <> j.nm), count(*) filter (where j.om = j.nm) into v_add, v_chg, v_same from j;
    select coalesce(array_agg(e.code order by e.code), '{}') into v_gone from public.fs_places e
      where e.term_id = p_term and e.kind = v_kind and e.active and exists (select 1 from public.fs_keepers k where k.place_id = e.id) and e.id not in (select (x ->> 'place')::uuid from jsonb_array_elements(v_ok) x);
  else
    -- of every room and day only the latest period counts
    select coalesce(jsonb_agg(distinct jsonb_build_object('place', y.place, 'dow', y.dow, 'period', y.period, 'name', y.name)), '[]') into v_ok
      from (select x.*, max(x.period) over (partition by x.place, x.dow) mx from jsonb_to_recordset(v_ok) x(place uuid, dow int, period int, name text)) y where y.period = y.mx;
    with n as (select x.place, array_agg(x.dow || ':' || x.period || ':' || x.name order by x.dow, x.name) nm from jsonb_to_recordset(v_ok) x(place uuid, dow int, period int, name text) group by x.place),
         j as (select n.nm, (select array_agg(l.dow || ':' || l.period || ':' || l.name order by l.dow, l.name) from public.fs_last_teachers l where l.place_id = n.place) om from n)
    select count(*) filter (where j.om is null), count(*) filter (where j.om <> j.nm), count(*) filter (where j.om = j.nm) into v_add, v_chg, v_same from j;
    select coalesce(array_agg(e.code order by e.code), '{}') into v_gone from public.fs_places e
      where e.term_id = p_term and e.kind = 'room' and e.active and exists (select 1 from public.fs_last_teachers l where l.place_id = e.id) and e.id not in (select (x ->> 'place')::uuid from jsonb_array_elements(v_ok) x);
  end if;

  if p_what in ('keepers', 'advisors', 'last') then
    v_keep := private.fs_choices(p_term);   -- read before the rows are replaced
    select coalesce(jsonb_agg(z.nm order by z.nm), '[]') into v_un from (
      select u.nm from (select x ->> 'name' nm from jsonb_array_elements(v_ok) x where p_what = 'last'
        union select nn.value from jsonb_array_elements(v_ok) x, jsonb_array_elements_text(x -> 'names') nn where p_what <> 'last') u
      where not v_keep ? private.fs_name_key(u.nm) and not exists (select 1 from private.fs_accounts() a where a.k = private.fs_name_key(u.nm))) z;
  end if;

  if p_save and jsonb_array_length(v_err) = 0 then
    if p_what in ('rooms', 'areas') then
      insert into public.fs_places (term_id, kind, code, grp, classes, detail)
        select p_term, v_kind, x.code, x.grp, array(select jsonb_array_elements_text(x.classes)), x.detail from jsonb_to_recordset(v_ok) x(code text, grp text, classes jsonb, detail text)
        on conflict (term_id, kind, code) do update set grp = excluded.grp, classes = excluded.classes, detail = excluded.detail, active = true;
      update public.fs_places set active = false where term_id = p_term and kind = v_kind and code = any (v_gone);
    elsif p_what in ('keepers', 'advisors') then
      delete from public.fs_keepers k using jsonb_to_recordset(v_ok) x(place uuid, cls text) where k.place_id = x.place and k.cls in (x.cls, '');
      insert into public.fs_keepers (place_id, cls, name)
        select x.place, x.cls, nn.value from jsonb_to_recordset(v_ok) x(place uuid, cls text, names jsonb), jsonb_array_elements_text(x.names) nn
        on conflict (place_id, cls, name) do nothing;
    else
      delete from public.fs_last_teachers l where l.place_id in (select (x ->> 'place')::uuid from jsonb_array_elements(v_ok) x);
      insert into public.fs_last_teachers (place_id, dow, period, name)
        select x.place, x.dow, x.period, x.name from jsonb_to_recordset(v_ok) x(place uuid, dow int, period int, name text)
        on conflict (place_id, dow, name) do nothing;
    end if;
    perform private.fs_link(p_term, v_keep);
    perform private.fs_log('นำเข้า Excel', format('%s: เพิ่ม %s เปลี่ยน %s', case p_what when 'rooms' then 'ห้อง' when 'areas' then 'เขตพื้นที่' when 'keepers' then 'ครูเจ้าของห้อง' when 'advisors' then 'ครูที่ปรึกษา' else 'ครูคาบสุดท้าย' end, v_add, v_chg));
    v_done := true;
  end if;
  return jsonb_build_object('add', v_add, 'change', v_chg, 'same', v_same, 'gone', cardinality(v_gone), 'gone_codes', to_jsonb(v_gone[1:50]), 'errors', v_err, 'unmatched', v_un, 'shared', private.fs_shared(array(select jsonb_array_elements_text(v_un))), 'saved', v_done);
end $$;

create function public.fs_place_save(p jsonb) returns uuid language plpgsql security definer set search_path to '' as $$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_term uuid := private.as_uuid(p ->> 'term_id'); v_kind text := p ->> 'kind'; v_code text := private.fs_text(p ->> 'code'); v_grp text := private.fs_text(p ->> 'grp');
  v_cls text[] := '{}'; v_old public.fs_places;
begin
  perform private.fs_need_admin();
  if v_id is not null then
    select * into v_old from public.fs_places e where e.id = v_id for update;
    if v_old.id is null then raise exception 'ไม่พบห้อง / เขตนี้'; end if;
    v_term := v_old.term_id; v_kind := v_old.kind;
  end if;
  perform private.fs_need_open(v_term);
  if v_kind is null or v_kind not in ('room', 'area') then raise exception 'ชนิดไม่ถูกต้อง'; end if;
  if v_kind = 'area' then
    v_cls := private.fs_classes(v_code);
    if v_cls is null then raise exception 'ห้องเรียนต้องเขียนแบบ ม.2/1 หรือ ม.2/24-25'; end if;
    v_code := regexp_replace(regexp_replace(v_code, '\s', '', 'g'), '^ม\.?', 'ม.'); v_grp := split_part(v_code, '/', 1);
  elsif v_grp ~ '^[0-9]+$' then v_grp := 'อาคาร ' || v_grp; end if;
  if v_code = '' or v_grp = '' or char_length(v_code) > 40 or char_length(v_grp) > 40 or char_length(coalesce(p ->> 'detail', '')) > 300 then raise exception 'กรอกเลขห้องและอาคารให้ถูกต้อง'; end if;
  if exists (select 1 from public.fs_places e where e.term_id = v_term and e.kind = v_kind and e.code = v_code and e.id is distinct from v_id) then raise exception 'มี % อยู่แล้ว', v_code; end if;
  if v_id is null then
    insert into public.fs_places (term_id, kind, code, grp, classes, detail) values (v_term, v_kind, v_code, v_grp, v_cls, nullif(private.fs_person(p ->> 'detail'), '')) returning id into v_id;
  else
    update public.fs_places set code = v_code, grp = v_grp, classes = v_cls, detail = nullif(private.fs_person(p ->> 'detail'), ''), active = coalesce((p ->> 'active')::boolean, active) where id = v_id;
    -- advisors of a class that is no longer part of this area stay on the area (cls '') instead of vanishing from the form
    insert into public.fs_keepers (place_id, cls, name, user_id) select k.place_id, '', k.name, k.user_id from public.fs_keepers k where k.place_id = v_id and k.cls <> '' and k.cls <> all (v_cls)
      on conflict (place_id, cls, name) do nothing;
    delete from public.fs_keepers where place_id = v_id and cls <> '' and cls <> all (v_cls);
  end if;
  perform private.fs_log('บันทึกห้อง / เขต', v_grp || ' ' || v_code || case when coalesce((p ->> 'active')::boolean, true) then '' else ' (ปิดใช้)' end);
  return v_id;
end $$;

-- [{name, cls?, user_id?}] and [{dow, period, name, user_id?}]: user_id is optional (the form sends back the link a name already has)
create function public.fs_people_save(p_place uuid, p_keepers jsonb, p_last jsonb) returns void language plpgsql security definer set search_path to '' as $$
declare v_p public.fs_places;
begin
  perform private.fs_need_admin();
  select * into v_p from public.fs_places e where e.id = p_place for update;
  if v_p.id is null then raise exception 'ไม่พบห้อง / เขตนี้'; end if;
  perform private.fs_need_open(v_p.term_id);
  if jsonb_array_length(coalesce(p_keepers, '[]')) > 12 or jsonb_array_length(coalesce(p_last, '[]')) > 25 then raise exception 'รายชื่อมากเกินไป'; end if;
  delete from public.fs_keepers where place_id = p_place;
  insert into public.fs_keepers (place_id, cls, name, user_id)
    select p_place, case when x.cls = any (v_p.classes) then x.cls else '' end, private.fs_person(x.name),
        (select pr.id from public.profiles pr where pr.id = x.user_id and pr.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive'))
      from jsonb_to_recordset(coalesce(p_keepers, '[]')) x(name text, cls text, user_id uuid) where private.fs_person(x.name) <> ''
    on conflict (place_id, cls, name) do nothing;
  if v_p.kind = 'room' then
    delete from public.fs_last_teachers where place_id = p_place;
    insert into public.fs_last_teachers (place_id, dow, period, name, user_id)
      select p_place, x.dow, x.period, private.fs_person(x.name),
          (select pr.id from public.profiles pr where pr.id = x.user_id and pr.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive'))
        from jsonb_to_recordset(coalesce(p_last, '[]')) x(dow int, period int, name text, user_id uuid) where private.fs_person(x.name) <> ''
      on conflict (place_id, dow, name) do nothing;
  end if;
  perform private.fs_link(v_p.term_id);
  perform private.fs_log('แก้รายชื่อครู', v_p.grp || ' ' || v_p.code);
end $$;

-- teachers who got an account after the import
create function public.fs_relink(p_term uuid) returns int language plpgsql security definer set search_path to '' as $$
begin
  perform private.fs_need_admin(); perform private.fs_need_open(p_term);
  return private.fs_link(p_term);
end $$;

-- the admin says which account a name in the lists belongs to (two accounts with one name, or a name written differently): every room of the term
create function public.fs_person_set(p_term uuid, p_name text, p_user uuid) returns int language plpgsql security definer set search_path to '' as $$
declare v_k text := private.fs_name_key(p_name); v_who text; v_a int; v_b int;
begin
  perform private.fs_need_admin(); perform private.fs_need_open(p_term);
  if v_k = '' then raise exception 'ไม่มีชื่อ'; end if;
  v_who := (select coalesce(nullif(pr.name, ''), '-') from public.profiles pr where pr.id = p_user and pr.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive'));
  if v_who is null then raise exception 'ต้องเลือกบัญชีบุคลากร'; end if;
  update public.fs_keepers k set user_id = p_user where private.fs_name_key(k.name) = v_k and k.place_id in (select p.id from public.fs_places p where p.term_id = p_term);
  get diagnostics v_a = row_count;
  update public.fs_last_teachers l set user_id = p_user where private.fs_name_key(l.name) = v_k and l.place_id in (select p.id from public.fs_places p where p.term_id = p_term);
  get diagnostics v_b = row_count;
  if v_a + v_b = 0 then raise exception 'ไม่พบชื่อนี้ในรายชื่อของเทอม'; end if;
  if to_regclass('public.fs_report_people') is not null then
    update public.fs_report_people rp set user_id = p_user where private.fs_name_key(rp.name) = v_k and rp.user_id is distinct from p_user
      and rp.report_id in (select r.id from public.fs_reports r join public.fs_places p on p.id = r.place_id where p.term_id = p_term);
  end if;
  perform private.fs_log('ผูกชื่อครูกับบัญชี', private.fs_person(p_name) || ' → ' || v_who);
  return v_a + v_b;
end $$;

-- ---------- team ----------
-- staff by name (at least 2 letters); a student only by the full 5-digit id, so the student list cannot be browsed here
create function public.fs_find(p_q text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_q text := private.fs_person(p_q); v_id text := private.fs_text(p_q);
begin
  perform private.fs_need_admin();
  if v_id ~ '^[0-9]{5}$' then
    return coalesce((select jsonb_agg(jsonb_build_object('user_id', l.user_id, 'name', concat_ws(' ', concat(s.prefix, s.first_name), s.last_name), 'kind', 'student',
        'hint', 'ม.' || s.grade || '/' || s.room || case when l.user_id is null then ' · ยังไม่เคยเข้าระบบ' else '' end))
      from public.students s left join public.parent_links l on l.student_id = s.id where s.id = v_id), '[]');
  end if;
  if char_length(v_q) < 2 or v_q ~ '^[0-9]+$' then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', z.id, 'name', z.name, 'kind', 'staff', 'hint', z.email) order by z.name)
    from (select pr.id, pr.name, pr.email from public.profiles pr where pr.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')
      and strpos(lower(coalesce(pr.name, '')), lower(v_q)) > 0 order by pr.name limit 20) z), '[]');
end $$;

-- the whole set of one person in one term: [{role inspector|head|admin, kind, grp}]
create function public.fs_team_save(p_term uuid, p_user uuid, p_rows jsonb) returns void language plpgsql security definer set search_path to '' as $$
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
  -- an account that lost its role may still be taken off the team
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
    if not exists (select 1 from public.fs_places e where e.term_id = p_term and e.kind = v_el.kd and e.grp = v_el.gp) then raise exception 'ไม่พบอาคารหรือระดับชั้นที่เลือก'; end if;
    insert into public.fs_team (term_id, user_id, name, role, kind, grp) values (p_term, p_user, v_name, v_el.rl, v_el.kd, v_el.gp);
    v_n := v_n + 1;
  end loop;
  perform private.fs_log('ตั้งทีมงาน', v_n || ' หน้าที่' || case when v_adm then ' · ผู้ดูแล 5ส.' else '' end || ' · ' || case when v_role = 'parent' then 'บัญชีนักเรียน' else coalesce(v_name, '-') end);
end $$;

create function public.fs_settings_save(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_s public.fs_settings;
begin
  perform private.fs_need_admin();
  update public.fs_settings set rooms = coalesce((p ->> 'rooms')::boolean, rooms), areas = coalesce((p ->> 'areas')::boolean, areas),
    notify = coalesce((p ->> 'notify')::boolean, notify), students_view = coalesce((p ->> 'students_view')::boolean, students_view) where id = 1 returning * into v_s;
  perform private.fs_log('ตั้งค่า 5ส.', concat('รับห้อง ', case when v_s.rooms then 'เปิด' else 'ปิด' end, ' · รับเขต ', case when v_s.areas then 'เปิด' else 'ปิด' end,
    ' · แจ้งครู ', case when v_s.notify then 'เปิด' else 'ปิด' end, ' · นักเรียนดูผล ', case when v_s.students_view then 'เปิด' else 'ปิด' end));
  return to_jsonb(v_s) - 'id';
end $$;

-- ---------- rights of every function ----------
do $r$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.pronamespace = 'public'::regnamespace pub from pg_proc p where p.proname like 'fs\_%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.pub then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $r$;
