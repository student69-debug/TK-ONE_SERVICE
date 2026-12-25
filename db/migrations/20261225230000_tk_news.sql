-- TK ONE SERVICES · ประกาศ / ข่าวสาร + แบบสำรวจ (owner, 25 Dec 2026: "การประกาศเพิ่มที่ sidebar ได้เลย และ toggle เปิดปิด";
-- design docs/specs/2026-12-25-tk-news-survey-design.md with the proposed answers: announcers = TK admins + role 'news',
-- every staff member receives, push on by default, anonymous surveys allowed, announcers see who has not read).
-- Also adds the switches news + saraban (default OFF: admins see and test first) and the roles news / clerk / director.
-- Everything goes through the RPCs below: tables have RLS on and no grants.

alter table private.tk_switch add column if not exists news boolean not null default false;
alter table private.tk_switch add column if not exists saraban boolean not null default false;

create or replace function public.tk_status()
 returns jsonb language sql stable security definer set search_path to '' as $function$
  select jsonb_build_object('repair', s.repair, 'svc', s.svc, 'veh', s.veh, 'sec', s.sec, 'fives', s.fives, 'news', s.news, 'saraban', s.saraban,
    'maintenance', s.maintenance, 'note', s.note, 'by_name', s.by_name, 'updated_at', s.updated_at, 'admin', private.repair_has('admin'))
  from private.tk_switch s where s.id = 1 and auth.uid() is not null $function$;

create or replace function public.tk_set_status(p jsonb)
 returns jsonb language plpgsql security definer set search_path to '' as $function$
begin
  if not private.repair_has('admin') then raise exception 'เฉพาะผู้ดูแลระบบ TK ONE SERVICES' using errcode = '42501'; end if;
  if char_length(coalesce(p ->> 'note', '')) > 300 then raise exception 'ข้อความยาวเกินไป'; end if;
  update private.tk_switch set
    repair = coalesce((p ->> 'repair')::boolean, repair), svc = coalesce((p ->> 'svc')::boolean, svc), veh = coalesce((p ->> 'veh')::boolean, veh),
    sec = coalesce((p ->> 'sec')::boolean, sec), fives = coalesce((p ->> 'fives')::boolean, fives),
    news = coalesce((p ->> 'news')::boolean, news), saraban = coalesce((p ->> 'saraban')::boolean, saraban),
    maintenance = coalesce((p ->> 'maintenance')::boolean, maintenance),
    note = case when p ? 'note' then nullif(trim(p ->> 'note'), '') else note end,
    by_name = (select coalesce(nullif(pr.name, ''), pr.email) from public.profiles pr where pr.id = auth.uid()), updated_at = now()
  where id = 1;
  return public.tk_status();
end $function$;

-- roles: news = ผู้ลงประกาศ, clerk = เจ้าหน้าที่ธุรการกลาง, director = ผู้อำนวยการ (สารบรรณ)
do $$
declare v_old text := pg_get_functiondef('public.repair_set_roles(uuid,text[])'::regprocedure); v_new text;
begin
  v_new := replace(v_old, $a$('approver', 'technician', 'admin', 'storekeeper', 'bhead')$a$, $b$('approver', 'technician', 'admin', 'storekeeper', 'bhead', 'news', 'clerk', 'director')$b$);
  v_new := replace(v_new, $a$when 'bhead' then 'หัวหน้าอาคาร/งาน'$a$, $b$when 'bhead' then 'หัวหน้าอาคาร/งาน' when 'news' then 'ผู้ลงประกาศ' when 'clerk' then 'ธุรการกลาง' when 'director' then 'ผู้อำนวยการ'$b$);
  if v_new = v_old or (length(v_new) - length(v_old)) < 100 then raise exception 'repair_set_roles: anchor not found'; end if;
  execute v_new;
end $$;

alter table public.repair_roles drop constraint repair_roles_role_check,
  add constraint repair_roles_role_check check (role in ('approver', 'technician', 'admin', 'storekeeper', 'bhead', 'news', 'clerk', 'director'));

create table public.tk_news (
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'news' check (kind in ('news', 'survey')),
  title text not null check (char_length(title) between 3 and 200),
  body text not null default '' check (char_length(body) <= 10000),
  category text not null default 'normal' check (category in ('normal', 'urgent', 'event')),
  pinned boolean not null default false,
  ends_at timestamptz,
  files jsonb not null default '[]' check (jsonb_typeof(files) = 'array' and jsonb_array_length(files) <= 8),
  questions jsonb not null default '[]' check (jsonb_typeof(questions) = 'array' and jsonb_array_length(questions) <= 20),
  anonymous boolean not null default false,
  show_results boolean not null default true,
  closes_at timestamptz,
  status text not null default 'draft' check (status in ('draft', 'published', 'hidden')),
  pushed boolean not null default false,
  by_user uuid references public.profiles (id) on delete set null,
  by_name text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now());
create index tk_news_status_pub on public.tk_news (status, published_at desc);
create index tk_news_by_user on public.tk_news (by_user);

create table public.tk_survey_answers (
  id uuid primary key default gen_random_uuid(),
  news_id uuid not null references public.tk_news (id) on delete cascade,
  user_id uuid references public.profiles (id) on delete set null,   -- null = anonymous survey
  user_name text,
  answers jsonb not null check (jsonb_typeof(answers) = 'object'),
  at timestamptz not null default now(),
  updated_at timestamptz);
create unique index tk_survey_one on public.tk_survey_answers (news_id, user_id) where user_id is not null;
create index tk_survey_news on public.tk_survey_answers (news_id);

-- private: who has read, and who has answered an anonymous survey (never joined to the answers)
create table private.tk_news_reads (
  news_id uuid not null references public.tk_news (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  at timestamptz not null default now(),
  primary key (news_id, user_id));
create index tk_news_reads_user on private.tk_news_reads (user_id);
create table private.tk_survey_done (
  news_id uuid not null references public.tk_news (id) on delete cascade,
  user_id uuid not null,
  primary key (news_id, user_id));

alter table public.tk_news enable row level security;
alter table public.tk_survey_answers enable row level security;
alter table private.tk_news_reads enable row level security;
alter table private.tk_survey_done enable row level security;
revoke all on public.tk_news, public.tk_survey_answers from anon, authenticated;
revoke all on private.tk_news_reads, private.tk_survey_done from anon, authenticated;
create trigger zz_readonly_guard before insert or update or delete on public.tk_news for each statement execute function private.readonly_guard();
create trigger zz_readonly_guard before insert or update or delete on public.tk_survey_answers for each statement execute function private.readonly_guard();

-- staff roles that receive announcements
create or replace function private.tk_news_people() returns uuid[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(p.id), '{}') from public.profiles p where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive') $$;
revoke all on function private.tk_news_people() from public, anon, authenticated;

create or replace function private.tk_news_edit_ok(p_by uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select private.repair_has('admin') or (private.repair_has('news') and p_by = auth.uid()) $$;
revoke all on function private.tk_news_edit_ok(uuid) from public, anon, authenticated;

-- files: <news id>/<file>; a folder that belongs to someone else's announcement is refused
create or replace function private.tk_news_folder_ok(p_name text) returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_f text := split_part(p_name, '/', 1); v_by uuid;
begin
  if v_f !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or split_part(p_name, '/', 2) !~ '^[A-Za-z0-9._-]{1,120}$' or split_part(p_name, '/', 3) <> '' then return false; end if;
  if not private.repair_has('news') then return false; end if;
  select n.by_user into v_by from public.tk_news n where n.id = v_f::uuid;
  return not found or private.repair_has('admin') or v_by = auth.uid();
end $$;
revoke all on function private.tk_news_folder_ok(text) from public, anon;
grant execute on function private.tk_news_folder_ok(text) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('tk-news', 'tk-news', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do nothing;
create policy "tk news files read" on storage.objects for select to authenticated using (bucket_id = 'tk-news' and (select private.is_staff()));
create policy "tk news files upload" on storage.objects for insert to authenticated with check (bucket_id = 'tk-news' and private.tk_news_folder_ok(name));
create policy "tk news files delete" on storage.objects for delete to authenticated using (bucket_id = 'tk-news' and owner_id = (select auth.uid())::text);

create or replace function public.tk_news_list(p_manage boolean default false) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v_adm boolean := private.repair_has('admin'); v_ed boolean := private.repair_has('news');
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(x) - 'sort' order by x.pinned desc, x.sort desc) from (
    select n.id, n.kind, n.title, n.body, n.category, (n.pinned and n.status = 'published') as pinned, n.ends_at, n.files, n.questions, n.anonymous,
      n.show_results, n.closes_at, n.status, n.by_name, n.published_at, n.updated_at, coalesce(n.published_at, n.updated_at) as sort,
      exists (select 1 from private.tk_news_reads r where r.news_id = n.id and r.user_id = v_uid) as is_read,
      (exists (select 1 from private.tk_survey_done d where d.news_id = n.id and d.user_id = v_uid)
        or exists (select 1 from public.tk_survey_answers a where a.news_id = n.id and a.user_id = v_uid)) as answered,
      (select a.answers from public.tk_survey_answers a where a.news_id = n.id and a.user_id = v_uid) as my_answers,
      (v_adm or (v_ed and n.by_user = v_uid)) as can_edit,
      case when v_adm or n.by_user = v_uid then (select count(*) from private.tk_news_reads r where r.news_id = n.id) end as reads,
      (select count(*) from public.tk_survey_answers a where a.news_id = n.id) as answer_count
    from public.tk_news n
    where (n.status = 'published' and (n.ends_at is null or n.ends_at > now()))
       or (p_manage and (v_adm or (v_ed and n.by_user = v_uid)))
    order by coalesce(n.published_at, n.updated_at) desc limit 300) x), '[]'::jsonb);
end $$;

create or replace function public.tk_news_unread() returns int
language sql stable security definer set search_path = '' as $$
  select case when coalesce(private.is_staff(), false) then (select count(*)::int from public.tk_news n
    where n.status = 'published' and (n.ends_at is null or n.ends_at > now())
      and not exists (select 1 from private.tk_news_reads r where r.news_id = n.id and r.user_id = auth.uid())) else 0 end $$;

create or replace function public.tk_news_save(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_old public.tk_news; v_new boolean; v_kind text := coalesce(p ->> 'kind', 'news'); v_q jsonb := coalesce(p -> 'questions', '[]');
  v_files jsonb := coalesce(p -> 'files', '[]'); v_el jsonb; v_ids text[] := '{}'; v_by text;
begin
  if not private.repair_has('news') then raise exception 'เฉพาะผู้ลงประกาศ (ผู้ดูแลตั้งได้ที่ ผู้ใช้และสิทธิ์)' using errcode = '42501'; end if;
  begin v_id := (p ->> 'id')::uuid; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_id is null then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  select * into v_old from public.tk_news n where n.id = v_id for update;
  v_new := not found;
  if not v_new and not private.tk_news_edit_ok(v_old.by_user) then raise exception 'แก้ไขได้เฉพาะผู้ลงประกาศคนนั้นหรือผู้ดูแล' using errcode = '42501'; end if;
  if v_kind not in ('news', 'survey') or coalesce(p ->> 'category', 'normal') not in ('normal', 'urgent', 'event') then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  if char_length(trim(coalesce(p ->> 'title', ''))) not between 3 and 200 then raise exception 'หัวข้อ 3–200 ตัวอักษร'; end if;
  if char_length(coalesce(p ->> 'body', '')) > 10000 then raise exception 'เนื้อหายาวเกิน 10,000 ตัวอักษร'; end if;
  if jsonb_typeof(v_q) is distinct from 'array' or (v_kind = 'news' and jsonb_array_length(v_q) > 0)
     or (v_kind = 'survey' and jsonb_array_length(v_q) not between 1 and 20) then raise exception 'แบบสำรวจต้องมีคำถาม 1–20 ข้อ'; end if;
  for v_el in select * from jsonb_array_elements(v_q) loop
    if jsonb_typeof(v_el) is distinct from 'object' or coalesce(v_el ->> 'type', '') not in ('single', 'multi', 'text', 'scale')
       or char_length(trim(coalesce(v_el ->> 'label', ''))) not between 1 and 300 or coalesce(v_el ->> 'id', '') !~ '^q[0-9]{1,3}$'
       or (v_el ->> 'id') = any (v_ids) then raise exception 'คำถามไม่ถูกต้อง'; end if;
    v_ids := v_ids || (v_el ->> 'id');
    if v_el ->> 'type' in ('single', 'multi') and (jsonb_typeof(v_el -> 'options') is distinct from 'array' or jsonb_array_length(v_el -> 'options') not between 2 and 12
       or exists (select 1 from jsonb_array_elements(v_el -> 'options') o where jsonb_typeof(o) <> 'string' or char_length(trim(o #>> '{}')) not between 1 and 100)
       or (select count(distinct o) from jsonb_array_elements_text(v_el -> 'options') o) <> jsonb_array_length(v_el -> 'options'))
      then raise exception 'ตัวเลือกต้องมี 2–12 ข้อ ไม่ซ้ำกัน'; end if;
  end loop;
  if not v_new and v_old.questions is distinct from v_q and exists (select 1 from public.tk_survey_answers a where a.news_id = v_id) then
    raise exception 'มีคนตอบแบบสำรวจแล้ว แก้คำถามไม่ได้ (แก้หัวข้อ เนื้อหา และวันปิดรับได้)'; end if;
  if jsonb_typeof(v_files) is distinct from 'array' or jsonb_array_length(v_files) > 8 then raise exception 'ไฟล์แนบได้ไม่เกิน 8 ไฟล์'; end if;
  for v_el in select * from jsonb_array_elements(v_files) loop
    if coalesce(v_el ->> 'path', '') not like v_id::text || '/%' or char_length(coalesce(v_el ->> 'name', '')) not between 1 and 200
       or not exists (select 1 from storage.objects o where o.bucket_id = 'tk-news' and o.name = v_el ->> 'path') then raise exception 'ไฟล์แนบไม่ถูกต้อง'; end if;
  end loop;
  select coalesce(nullif(pr.name, ''), pr.email) into v_by from public.profiles pr where pr.id = auth.uid();
  if v_new then
    insert into public.tk_news (id, kind, title, body, category, pinned, ends_at, files, questions, anonymous, show_results, closes_at, by_user, by_name)
    values (v_id, v_kind, trim(p ->> 'title'), coalesce(p ->> 'body', ''), coalesce(p ->> 'category', 'normal'), coalesce((p ->> 'pinned')::boolean, false),
      nullif(p ->> 'ends_at', '')::timestamptz, v_files, v_q, coalesce((p ->> 'anonymous')::boolean, false), coalesce((p ->> 'show_results')::boolean, true),
      nullif(p ->> 'closes_at', '')::timestamptz, auth.uid(), v_by);
  else
    if v_old.kind <> v_kind then raise exception 'เปลี่ยนประเภทประกาศไม่ได้'; end if;
    if v_old.anonymous <> coalesce((p ->> 'anonymous')::boolean, false) and exists (select 1 from public.tk_survey_answers a where a.news_id = v_id) then
      raise exception 'มีคนตอบแล้ว เปลี่ยนการเก็บชื่อผู้ตอบไม่ได้'; end if;
    update public.tk_news n set title = trim(p ->> 'title'), body = coalesce(p ->> 'body', ''), category = coalesce(p ->> 'category', 'normal'),
      pinned = coalesce((p ->> 'pinned')::boolean, false), ends_at = nullif(p ->> 'ends_at', '')::timestamptz, files = v_files, questions = v_q,
      anonymous = coalesce((p ->> 'anonymous')::boolean, false), show_results = coalesce((p ->> 'show_results')::boolean, true),
      closes_at = nullif(p ->> 'closes_at', '')::timestamptz, updated_at = now()
    where n.id = v_id;
  end if;
  return v_id;
end $$;

-- publish (or show again after hiding): the push goes once per announcement
create or replace function public.tk_news_publish(p_id uuid, p_push boolean default true) returns int
language plpgsql security definer set search_path = '' as $$
declare v_n public.tk_news; v_to uuid[]; v_cnt int := 0;
begin
  select * into v_n from public.tk_news n where n.id = p_id for update;
  if not found then raise exception 'ไม่พบประกาศ'; end if;
  if not private.tk_news_edit_ok(v_n.by_user) then raise exception 'เฉพาะผู้ลงประกาศคนนั้นหรือผู้ดูแล' using errcode = '42501'; end if;
  if v_n.status = 'published' then raise exception 'ประกาศนี้เผยแพร่อยู่แล้ว'; end if;
  update public.tk_news n set status = 'published', published_at = coalesce(n.published_at, now()), updated_at = now(),
    pushed = n.pushed or coalesce(p_push, false) where n.id = p_id;
  if coalesce(p_push, false) and not v_n.pushed then
    v_to := array(select u from unnest(private.tk_news_people()) u where u is distinct from auth.uid());
    v_cnt := coalesce(array_length(v_to, 1), 0);
    if v_cnt > 0 then
      perform private.push_notify(v_to,
        case when v_n.category = 'urgent' then 'ประกาศด่วน: ' when v_n.kind = 'survey' then 'แบบสำรวจ: ' else 'ประกาศ: ' end || left(v_n.title, 100),
        case when v_n.kind = 'survey' then 'แตะเพื่อตอบแบบสำรวจ' else 'แตะเพื่ออ่านประกาศ' end, '#/repair/news?id=' || p_id, 'news');
    end if;
  end if;
  insert into public.registry_history (student_id, action, detail, by_name)
  values (null, 'ประกาศ TK ONE', 'เผยแพร่ · ' || left(v_n.title, 120) || case when v_cnt > 0 then ' · แจ้งเตือน ' || v_cnt || ' คน' else '' end,
    (select coalesce(nullif(pr.name, ''), pr.email) from public.profiles pr where pr.id = auth.uid()));
  return v_cnt;
end $$;

create or replace function public.tk_news_hide(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_n public.tk_news;
begin
  select * into v_n from public.tk_news n where n.id = p_id for update;
  if not found then raise exception 'ไม่พบประกาศ'; end if;
  if not private.tk_news_edit_ok(v_n.by_user) then raise exception 'เฉพาะผู้ลงประกาศคนนั้นหรือผู้ดูแล' using errcode = '42501'; end if;
  if v_n.status <> 'published' then raise exception 'ซ่อนได้เฉพาะประกาศที่เผยแพร่อยู่'; end if;
  update public.tk_news n set status = 'hidden', updated_at = now() where n.id = p_id;
end $$;

-- only drafts can be deleted (published ones are hidden instead, nothing is lost)
create or replace function public.tk_news_delete(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_n public.tk_news;
begin
  select * into v_n from public.tk_news n where n.id = p_id for update;
  if not found then raise exception 'ไม่พบประกาศ'; end if;
  if not private.tk_news_edit_ok(v_n.by_user) then raise exception 'เฉพาะผู้ลงประกาศคนนั้นหรือผู้ดูแล' using errcode = '42501'; end if;
  if v_n.status <> 'draft' then raise exception 'ลบได้เฉพาะร่าง (ประกาศที่เผยแพร่แล้วให้กดซ่อน)'; end if;
  delete from public.tk_news n where n.id = p_id;
end $$;

create or replace function public.tk_news_read(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  insert into private.tk_news_reads (news_id, user_id)
  select n.id, auth.uid() from public.tk_news n where n.id = p_id and n.status = 'published'
  on conflict do nothing;
end $$;

create or replace function public.tk_survey_answer(p_id uuid, p_answers jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare v_n public.tk_news; v_q jsonb; v_v jsonb; v_t text; v_name text;
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  select * into v_n from public.tk_news n where n.id = p_id;
  if not found or v_n.kind <> 'survey' or v_n.status <> 'published' or (v_n.ends_at is not null and v_n.ends_at <= now()) then raise exception 'ไม่พบแบบสำรวจ'; end if;
  if v_n.closes_at is not null and v_n.closes_at <= now() then raise exception 'แบบสำรวจนี้ปิดรับคำตอบแล้ว'; end if;
  if jsonb_typeof(p_answers) is distinct from 'object' or length(p_answers::text) > 30000 then raise exception 'คำตอบไม่ถูกต้อง'; end if;
  if exists (select 1 from jsonb_object_keys(p_answers) k where not exists (select 1 from jsonb_array_elements(v_n.questions) q where q ->> 'id' = k)) then raise exception 'คำตอบไม่ถูกต้อง'; end if;
  for v_q in select * from jsonb_array_elements(v_n.questions) loop
    v_v := p_answers -> (v_q ->> 'id');
    if v_v is null or v_v = 'null'::jsonb or v_v = '""'::jsonb or v_v = '[]'::jsonb then
      if coalesce((v_q ->> 'required')::boolean, false) then raise exception 'กรุณาตอบข้อ "%"', left(v_q ->> 'label', 60); end if;
      continue;
    end if;
    v_t := v_q ->> 'type';
    if v_t = 'single' and not (jsonb_typeof(v_v) = 'string' and (v_q -> 'options') ? (v_v #>> '{}')) then raise exception 'คำตอบไม่ถูกต้อง'; end if;
    if v_t = 'multi' and not (jsonb_typeof(v_v) = 'array' and not exists (select 1 from jsonb_array_elements(v_v) e where jsonb_typeof(e) <> 'string' or not (v_q -> 'options') ? (e #>> '{}'))
       and (select count(distinct e) from jsonb_array_elements_text(v_v) e) = jsonb_array_length(v_v)) then raise exception 'คำตอบไม่ถูกต้อง'; end if;
    if v_t = 'text' and not (jsonb_typeof(v_v) = 'string' and char_length(v_v #>> '{}') <= 1000) then raise exception 'คำตอบยาวเกิน 1,000 ตัวอักษร'; end if;
    if v_t = 'scale' and not (jsonb_typeof(v_v) = 'number' and (v_v #>> '{}') in ('1', '2', '3', '4', '5')) then raise exception 'คำตอบไม่ถูกต้อง'; end if;
  end loop;
  if v_n.anonymous then
    insert into private.tk_survey_done (news_id, user_id) values (p_id, auth.uid()) on conflict do nothing;
    if not found then raise exception 'คุณตอบแบบสำรวจนี้แล้ว (ไม่เก็บชื่อผู้ตอบ จึงแก้คำตอบไม่ได้)'; end if;
    insert into public.tk_survey_answers (news_id, answers, at) values (p_id, p_answers, date_trunc('day', now()));
  else
    select coalesce(nullif(pr.name, ''), pr.email) into v_name from public.profiles pr where pr.id = auth.uid();
    insert into public.tk_survey_answers (news_id, user_id, user_name, answers) values (p_id, auth.uid(), v_name, p_answers)
    on conflict (news_id, user_id) where user_id is not null do update set answers = excluded.answers, updated_at = now();
  end if;
  insert into private.tk_news_reads (news_id, user_id) values (p_id, auth.uid()) on conflict do nothing;
  return 'ok';
end $$;

-- results: the announcer / admins always; others only when allowed and after answering. Text answers, rows and the
-- not-read list only for the announcer / admins.
create or replace function public.tk_survey_results(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_n public.tk_news; v_own boolean; v_q jsonb; v_out jsonb := '[]'; v_id text; v_c jsonb;
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  select * into v_n from public.tk_news n where n.id = p_id;
  if not found then raise exception 'ไม่พบประกาศ'; end if;
  v_own := private.repair_has('admin') or v_n.by_user = auth.uid();
  if not v_own and not (v_n.status = 'published' and v_n.show_results and v_n.kind = 'survey'
     and (exists (select 1 from private.tk_survey_done d where d.news_id = p_id and d.user_id = auth.uid())
       or exists (select 1 from public.tk_survey_answers a where a.news_id = p_id and a.user_id = auth.uid()))) then
    raise exception 'ดูผลได้หลังตอบแบบสำรวจ' using errcode = '42501'; end if;
  for v_q in select * from jsonb_array_elements(v_n.questions) loop
    v_id := v_q ->> 'id';
    if v_q ->> 'type' = 'single' then
      v_c := (select jsonb_object_agg(o, (select count(*) from public.tk_survey_answers a where a.news_id = p_id and a.answers ->> v_id = o)) from jsonb_array_elements_text(v_q -> 'options') o);
    elsif v_q ->> 'type' = 'multi' then
      v_c := (select jsonb_object_agg(o, (select count(*) from public.tk_survey_answers a where a.news_id = p_id and jsonb_typeof(a.answers -> v_id) = 'array' and (a.answers -> v_id) ? o)) from jsonb_array_elements_text(v_q -> 'options') o);
    elsif v_q ->> 'type' = 'scale' then
      v_c := (select jsonb_object_agg(s::text, (select count(*) from public.tk_survey_answers a where a.news_id = p_id and a.answers ->> v_id = s::text)) from generate_series(1, 5) s);
    else
      v_c := null;
    end if;
    v_out := v_out || jsonb_build_object('id', v_id, 'type', v_q ->> 'type', 'label', v_q ->> 'label', 'counts', v_c,
      'answered', (select count(*) from public.tk_survey_answers a where a.news_id = p_id and coalesce(a.answers ->> v_id, '') not in ('', '[]')),
      'avg', case when v_q ->> 'type' = 'scale' then (select round(avg((a.answers ->> v_id)::numeric), 2) from public.tk_survey_answers a where a.news_id = p_id and a.answers ->> v_id ~ '^[1-5]$') end,
      'texts', case when v_own and v_q ->> 'type' = 'text' then (select coalesce(jsonb_agg(t.v), '[]') from (select a.answers ->> v_id v from public.tk_survey_answers a
        where a.news_id = p_id and coalesce(a.answers ->> v_id, '') <> '' order by a.id limit 500) t) end);
  end loop;
  return jsonb_build_object('total', (select count(*) from public.tk_survey_answers a where a.news_id = p_id), 'questions', v_out, 'own', v_own,
    'anonymous', v_n.anonymous,
    'rows', case when v_own then (select coalesce(jsonb_agg(jsonb_build_object('name', a.user_name, 'answers', a.answers, 'at', a.at) order by case when v_n.anonymous then a.id::text else a.at::text end), '[]')
      from public.tk_survey_answers a where a.news_id = p_id) end,
    'reads', case when v_own then (select count(*) from private.tk_news_reads r where r.news_id = p_id) end,
    'people', case when v_own then coalesce(array_length(private.tk_news_people(), 1), 0) end,
    'unread', case when v_own then (select coalesce(jsonb_agg(coalesce(nullif(p.name, ''), p.email) order by p.name), '[]') from public.profiles p
      where p.id = any (private.tk_news_people()) and not exists (select 1 from private.tk_news_reads r where r.news_id = p_id and r.user_id = p.id)) end);
end $$;

do $$
declare f text;
begin
  foreach f in array array['tk_news_list(boolean)', 'tk_news_unread()', 'tk_news_save(jsonb)', 'tk_news_publish(uuid,boolean)', 'tk_news_hide(uuid)',
    'tk_news_delete(uuid)', 'tk_news_read(uuid)', 'tk_survey_answer(uuid,jsonb)', 'tk_survey_results(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
