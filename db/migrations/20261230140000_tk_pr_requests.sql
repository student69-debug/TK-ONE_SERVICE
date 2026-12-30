-- ประกาศ / ข่าวสาร: ขอขึ้นจอ LED / เพจโรงเรียน (owner, 30 Dec 2026: "เพิ่มขาเข้า ให้ครูส่งเรื่องขอขึ้นจอ LED หรือเพจประชาสัมพันธ์ของโรงเรียนได้
-- ให้มีหัวหน้างาน และทีมงานเพื่อรับเรื่องเป็นส่วนกลาง"). Any staff member files a request (channel LED / page, text, 0–5 pictures, wanted dates);
-- the PR head + team (repair_roles pr_head / pr_team, set by a TK admin in ผู้ใช้และสิทธิ์; TK admins until someone has the role) get a push,
-- press รับเรื่อง → ขึ้นแล้ว (optional https link) or ไม่รับ with a reason; the requester is told each step.
alter table public.repair_roles drop constraint repair_roles_role_check;
alter table public.repair_roles add constraint repair_roles_role_check check (role = any (array['approver', 'technician', 'admin', 'storekeeper', 'bhead', 'news', 'clerk', 'director', 'calendar', 'pr_head', 'pr_team']));

do $$ declare d text; begin
  d := pg_get_functiondef('public.repair_set_roles(uuid,text[])'::regprocedure);
  if position('''director'', ''calendar''))' in d) = 0 or position('when ''calendar'' then ''ผู้จัดทำปฏิทินโรงเรียน''' in d) = 0 then raise exception 'repair_set_roles changed, patch by hand'; end if;
  d := replace(d, '''director'', ''calendar''))', '''director'', ''calendar'', ''pr_head'', ''pr_team''))');
  d := replace(d, 'when ''calendar'' then ''ผู้จัดทำปฏิทินโรงเรียน''', 'when ''calendar'' then ''ผู้จัดทำปฏิทินโรงเรียน'' when ''pr_head'' then ''หัวหน้างานประชาสัมพันธ์'' when ''pr_team'' then ''ทีมงานประชาสัมพันธ์''');
  execute d;
end $$;

create or replace function private.pr_staff() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.is_staff(), false) and (coalesce(private.repair_has('admin'), false)
    or exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role in ('pr_head', 'pr_team'))) $$;
revoke all on function private.pr_staff() from public, anon;
grant execute on function private.pr_staff() to authenticated;

create or replace function private.pr_people() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select case when cardinality(a) > 0 then a else private.repair_staff('admin') end
  from (select array(select distinct r.user_id from public.repair_roles r where r.role in ('pr_head', 'pr_team')) a) t $$;
revoke all on function private.pr_people() from public, anon, authenticated;

create table public.tk_pr_requests (
  id uuid primary key,
  channels text[] not null check (cardinality(channels) between 1 and 2 and channels <@ array['led', 'page']),
  title text not null check (char_length(title) between 3 and 120),
  body text not null check (char_length(body) between 3 and 3000),
  photos text[] not null default '{}' check (cardinality(photos) <= 5),
  want_from date not null, want_to date,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'posted', 'rejected', 'cancelled')),
  by_user uuid not null references public.profiles (id) on delete cascade,
  by_name text,
  handler_id uuid references public.profiles (id) on delete set null, handler_name text,
  accepted_at timestamptz, posted_at timestamptz,
  post_url text check (post_url is null or (post_url ~ '^https://' and char_length(post_url) <= 500)),
  reject_note text check (reject_note is null or char_length(reject_note) <= 500),
  log jsonb not null default '[]',
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index tk_pr_requests_by on public.tk_pr_requests (by_user);
create index tk_pr_requests_status on public.tk_pr_requests (status, created_at desc);
alter table public.tk_pr_requests enable row level security;
revoke all on public.tk_pr_requests from anon, authenticated;
grant select on public.tk_pr_requests to authenticated;
create policy "pr requests read" on public.tk_pr_requests for select to authenticated
  using ((select coalesce(private.is_staff(), false)) and (by_user = (select auth.uid()) or (select private.pr_staff())));
create trigger zz_readonly_guard before insert or update or delete on public.tk_pr_requests for each statement execute function private.readonly_guard();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('tk-pr', 'tk-pr', false, 5242880, array['image/jpeg']) on conflict (id) do nothing;

create or replace function private.pr_upload_ok(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(p_name ~ '^[0-9a-f-]{36}/pr-[a-z0-9-]{1,40}\.jpg$'
    and private.as_uuid(split_part(p_name, '/', 1)) is not null
    and not exists (select 1 from public.tk_pr_requests r where r.id = private.as_uuid(split_part(p_name, '/', 1)))
    and private.is_staff()
    and (select count(*) from storage.objects o where o.bucket_id = 'tk-pr' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 40, false) $$;
revoke all on function private.pr_upload_ok(text) from public, anon;
grant execute on function private.pr_upload_ok(text) to authenticated;
create policy "tk pr upload" on storage.objects for insert to authenticated with check (bucket_id = 'tk-pr' and private.pr_upload_ok(name));
-- read: the uploader, or anyone who may read the request (checked under tk_pr_requests' own RLS)
create policy "tk pr read" on storage.objects for select to authenticated using (bucket_id = 'tk-pr' and (owner_id = (select auth.uid())::text
  or exists (select 1 from public.tk_pr_requests r where r.id = private.as_uuid(split_part(name, '/', 1)) and name = any (r.photos))));

create or replace function public.tk_pr_save(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_ch text[]; v_ph text[]; v_t text := btrim(coalesce(p ->> 'title', '')); v_b text := btrim(coalesce(p ->> 'body', ''));
  v_from date; v_to date; v_today date := (now() at time zone 'Asia/Bangkok')::date; x text; v_name text;
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  if v_id is null then raise exception 'ไม่พบรหัสคำขอ' using errcode = '22023'; end if;
  if exists (select 1 from public.tk_pr_requests r where r.id = v_id) then raise exception 'ส่งคำขอนี้ไปแล้ว' using errcode = 'PT409'; end if;
  select coalesce(array_agg(distinct c), '{}') into v_ch from jsonb_array_elements_text(coalesce(p -> 'channels', '[]')) c where c in ('led', 'page');
  if cardinality(v_ch) = 0 then raise exception 'เลือกช่องทาง: จอ LED หรือเพจโรงเรียน' using errcode = '22023'; end if;
  if char_length(v_t) < 3 or char_length(v_t) > 120 then raise exception 'ใส่หัวข้อ 3–120 ตัวอักษร' using errcode = '22023'; end if;
  if char_length(v_b) < 3 or char_length(v_b) > 3000 then raise exception 'ใส่ข้อความที่ต้องการให้ขึ้น 3–3000 ตัวอักษร' using errcode = '22023'; end if;
  begin v_from := (p ->> 'want_from')::date; v_to := nullif(p ->> 'want_to', '')::date; exception when others then raise exception 'วันที่ไม่ถูกต้อง' using errcode = '22023'; end;
  if v_from is null or v_from < v_today or v_from > v_today + 90 then raise exception 'วันที่ต้องการให้ขึ้น ตั้งแต่วันนี้ถึง 90 วันข้างหน้า' using errcode = '22023'; end if;
  if v_to is not null and (v_to < v_from or v_to > v_from + 90) then raise exception 'วันสิ้นสุดไม่ถูกต้อง' using errcode = '22023'; end if;
  select coalesce(array_agg(t), '{}') into v_ph from (select distinct jsonb_array_elements_text(coalesce(p -> 'photos', '[]')) t) s;
  if cardinality(v_ph) > 5 then raise exception 'แนบรูปได้ไม่เกิน 5 รูป' using errcode = '22023'; end if;
  foreach x in array v_ph loop
    if x !~ ('^' || v_id::text || '/pr-[a-z0-9-]{1,40}\.jpg$')
       or not exists (select 1 from storage.objects o where o.bucket_id = 'tk-pr' and o.name = x and o.owner = auth.uid()) then
      raise exception 'รูปไม่ถูกต้อง แนบใหม่อีกครั้ง' using errcode = '22023'; end if;
  end loop;
  if (select count(*) from public.tk_pr_requests r where r.by_user = auth.uid() and r.created_at > now() - interval '1 day') >= 5 then
    raise exception 'ส่งคำขอได้ไม่เกินวันละ 5 เรื่อง' using errcode = 'PT429'; end if;
  select coalesce(nullif(pr.name, ''), pr.email, '') into v_name from public.profiles pr where pr.id = auth.uid();
  insert into public.tk_pr_requests (id, channels, title, body, photos, want_from, want_to, by_user, by_name, log)
    values (v_id, v_ch, v_t, v_b, v_ph, v_from, v_to, auth.uid(), v_name, jsonb_build_array(jsonb_build_object('at', now(), 'action', 'send', 'by', v_name)));
  begin
    perform private.push_notify(array(select u from unnest(private.pr_people()) u where u is distinct from auth.uid()),
      'ประชาสัมพันธ์: มีคำขอขึ้น' || case when v_ch = array['led'] then 'จอ LED' when v_ch = array['page'] then 'เพจโรงเรียน' else 'จอ LED / เพจ' end,
      left(v_t, 80) || ' · ' || to_char(v_from, 'DD/MM/YYYY') || ' · จาก ' || coalesce(v_name, ''), '#/news/pr?t=wait', 'news-pr');
  exception when others then null; end;
  return v_id;
end $$;

create or replace function public.tk_pr_action(p_id uuid, p_action text, p jsonb default '{}') returns void
language plpgsql security definer set search_path = '' as $$
declare v public.tk_pr_requests; v_name text; v_note text := btrim(coalesce(p ->> 'note', '')); v_url text := nullif(btrim(coalesce(p ->> 'url', '')), ''); v_msg text;
begin
  select * into v from public.tk_pr_requests r where r.id = p_id for update;
  if not found then raise exception 'ไม่พบคำขอ' using errcode = 'P0002'; end if;
  select coalesce(nullif(pr.name, ''), pr.email, '') into v_name from public.profiles pr where pr.id = auth.uid();
  if p_action = 'cancel' then
    if v.by_user <> auth.uid() then raise exception 'ยกเลิกได้เฉพาะผู้ส่งคำขอ' using errcode = '42501'; end if;
    if v.status <> 'pending' then raise exception 'ยกเลิกได้เฉพาะคำขอที่ยังไม่รับเรื่อง' using errcode = 'PT409'; end if;
    update public.tk_pr_requests r set status = 'cancelled', updated_at = now(),
      log = r.log || jsonb_build_array(jsonb_build_object('at', now(), 'action', 'cancel', 'by', v_name)) where r.id = p_id;
    return;
  end if;
  if not private.pr_staff() then raise exception 'เฉพาะหัวหน้างานและทีมงานประชาสัมพันธ์' using errcode = '42501'; end if;
  if p_action = 'accept' then
    if v.status <> 'pending' then raise exception 'คำขอนี้ไม่ได้รอรับเรื่อง' using errcode = 'PT409'; end if;
    update public.tk_pr_requests r set status = 'accepted', handler_id = auth.uid(), handler_name = v_name, accepted_at = now(), updated_at = now(),
      log = r.log || jsonb_build_array(jsonb_build_object('at', now(), 'action', 'accept', 'by', v_name)) where r.id = p_id;
    v_msg := 'รับเรื่องแล้ว · ' || v_name;
  elsif p_action = 'post' then
    if v.status not in ('pending', 'accepted') then raise exception 'คำขอนี้ปิดไปแล้ว' using errcode = 'PT409'; end if;
    if v_url is not null and (v_url !~ '^https://' or char_length(v_url) > 500) then raise exception 'ลิงก์ต้องขึ้นต้นด้วย https://' using errcode = '22023'; end if;
    update public.tk_pr_requests r set status = 'posted', posted_at = now(), post_url = v_url, updated_at = now(),
      handler_id = coalesce(r.handler_id, auth.uid()), handler_name = coalesce(r.handler_name, v_name), accepted_at = coalesce(r.accepted_at, now()),
      log = r.log || jsonb_build_array(jsonb_build_object('at', now(), 'action', 'post', 'by', v_name)) where r.id = p_id;
    v_msg := 'ขึ้นแล้ว' || case when v_url is not null then ' · มีลิงก์โพสต์' else '' end;
  elsif p_action = 'reject' then
    if v.status not in ('pending', 'accepted') then raise exception 'คำขอนี้ปิดไปแล้ว' using errcode = 'PT409'; end if;
    if char_length(v_note) < 3 then raise exception 'ใส่เหตุผลที่ไม่รับ' using errcode = '22023'; end if;
    update public.tk_pr_requests r set status = 'rejected', reject_note = left(v_note, 500), updated_at = now(),
      handler_id = coalesce(r.handler_id, auth.uid()), handler_name = coalesce(r.handler_name, v_name),
      log = r.log || jsonb_build_array(jsonb_build_object('at', now(), 'action', 'reject', 'by', v_name, 'note', left(v_note, 500))) where r.id = p_id;
    v_msg := 'ไม่รับ · ' || left(v_note, 100);
  else raise exception 'คำสั่งไม่ถูกต้อง' using errcode = '22023'; end if;
  begin
    perform private.push_notify(array[v.by_user], 'ประชาสัมพันธ์: ' || left(v.title, 60), v_msg, '#/news/pr', 'news-pr-' || p_action);
  exception when others then null; end;
end $$;

create or replace function public.tk_pr_me() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not coalesce(private.is_staff(), false) then return jsonb_build_object('on', false); end if;
  return jsonb_build_object('on', true, 'staff', private.pr_staff(),
    'waiting', case when private.pr_staff() then (select count(*) from public.tk_pr_requests r where r.status = 'pending') end);
end $$;

do $$ declare f text; begin
  foreach f in array array['tk_pr_save(jsonb)', 'tk_pr_action(uuid,text,jsonb)', 'tk_pr_me()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
