-- รับฝากพัสดุ (was พัสดุถึงโรงเรียน), owner, 30 Dec 2026:
--  * "ลงรอบพัสดุ" is the main mode: a logger (guard tablet / central clerk / security / TK admin = private.mail_logger) photographs the
--    parcel table 1–3 times per round and posts once; every active staff member gets ONE push "พัสดุรอบ HH.MI น. มาถึงแล้ว" and looks
--    at the pictures. No names, no tracking numbers.
--  * "แจ้งรอรับพัสดุสำคัญ": a teacher tells the gate about a parcel that needs care (urgent / official / fresh / fragile / picked up
--    for someone else); loggers see the open ones and press มาถึงแล้ว → the teacher is told.
--  * Automatic clean-up (owner: "ซ่อนหรือลบรูป/รายการที่เก่าเกิน 7–14 วัน"): after 14 days round rows go, the photos of closed parcels
--    are dropped, closed notices are deleted. Storage files cannot be deleted from SQL: their paths wait in private.tk_mail_purge and
--    the next logger's page removes them (storage delete policy allows exactly those paths).
--  Lists: tk_mail_list mine / all now return waiting parcels + the last 14 days (was 120 / 60).
create table public.tk_mail_rounds (
  id uuid primary key,
  label text not null check (char_length(label) between 1 and 40),
  photos text[] not null check (cardinality(photos) between 1 and 3),
  note text check (note is null or char_length(note) <= 300),
  by_user uuid references public.profiles (id) on delete set null,
  by_name text,
  created_at timestamptz not null default now());
create index tk_mail_rounds_at on public.tk_mail_rounds (created_at desc);
alter table public.tk_mail_rounds enable row level security;
revoke all on public.tk_mail_rounds from anon, authenticated;
create trigger zz_readonly_guard before insert or update or delete on public.tk_mail_rounds for each statement execute function private.readonly_guard();

create table public.tk_mail_expect (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  user_name text,
  kind text not null check (kind in ('urgent', 'official', 'fresh', 'fragile', 'proxy')),
  detail text not null check (char_length(detail) between 2 and 300),
  for_name text check (for_name is null or char_length(for_name) <= 120),
  status text not null default 'open' check (status in ('open', 'arrived', 'done', 'cancelled')),
  arrived_at timestamptz, arrived_name text, done_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index tk_mail_expect_user on public.tk_mail_expect (user_id);
create index tk_mail_expect_status on public.tk_mail_expect (status);
alter table public.tk_mail_expect enable row level security;
revoke all on public.tk_mail_expect from anon, authenticated;
create trigger zz_readonly_guard before insert or update or delete on public.tk_mail_expect for each statement execute function private.readonly_guard();

create table private.tk_mail_purge (path text primary key, at timestamptz not null default now());
alter table private.tk_mail_purge enable row level security;
revoke all on private.tk_mail_purge from public, anon, authenticated;

create or replace function private.mail_all_staff() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array(select p.id from public.profiles p where p.staff_status = 'active'
    and p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')), '{}') $$;
revoke all on function private.mail_all_staff() from public, anon, authenticated;

create or replace function private.mail_name() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(p.name, ''), p.email, '') from public.profiles p where p.id = auth.uid() $$;
revoke all on function private.mail_name() from public, anon, authenticated;

-- round photos: readable by staff; a new upload folder may not be a round either
create or replace function private.mail_file_ok(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.mail_logger()
    or exists (select 1 from public.tk_mail m where m.id = private.as_uuid(split_part(p_name, '/', 1)) and m.photo = p_name
       and (m.to_user = auth.uid() or m.claim_user = auth.uid() or (m.to_user is null and m.status = 'waiting' and private.mail_staff())))
    or (private.mail_staff() and exists (select 1 from public.tk_mail_rounds r where r.id = private.as_uuid(split_part(p_name, '/', 1)) and p_name = any (r.photos))), false) $$;

create or replace function private.mail_upload_ok(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(p_name ~ '^[0-9a-f-]{36}/[a-z0-9-]{1,40}\.jpg$'
    and private.as_uuid(split_part(p_name, '/', 1)) is not null
    and not exists (select 1 from public.tk_mail m where m.id = private.as_uuid(split_part(p_name, '/', 1)))
    and not exists (select 1 from public.tk_mail_rounds r where r.id = private.as_uuid(split_part(p_name, '/', 1)))
    and private.mail_logger()
    and (select count(*) from storage.objects o where o.bucket_id = 'tk-mail' and o.owner = auth.uid() and o.created_at > now() - interval '1 day') < 300, false) $$;

create or replace function private.mail_purge_ok(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.mail_logger() and exists (select 1 from private.tk_mail_purge q where q.path = p_name), false) $$;
revoke all on function private.mail_purge_ok(text) from public, anon;
grant execute on function private.mail_purge_ok(text) to authenticated;
create policy "tk mail purge delete" on storage.objects for delete to authenticated
  using (bucket_id = 'tk-mail' and private.mail_purge_ok(name));

-- post a round
create or replace function public.tk_mail_round_save(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid := private.as_uuid(p ->> 'id'); v_ph text[]; v_note text := nullif(btrim(coalesce(p ->> 'note', '')), '');
  v_t timestamptz := now(); v_hm text; v_label text; x text;
begin
  if not private.mail_logger() then raise exception 'เฉพาะเจ้าหน้าที่ป้อมยาม / ธุรการ' using errcode = '42501'; end if;
  if v_id is null then raise exception 'ไม่พบรหัสรอบ' using errcode = '22023'; end if;
  if exists (select 1 from public.tk_mail_rounds r where r.id = v_id) then raise exception 'โพสต์รอบนี้ไปแล้ว' using errcode = 'PT409'; end if;
  select coalesce(array_agg(t), '{}') into v_ph from (select distinct jsonb_array_elements_text(coalesce(p -> 'photos', '[]')) t) s;
  if cardinality(v_ph) not between 1 and 3 then raise exception 'ถ่ายรูปโต๊ะวางของ 1–3 รูป' using errcode = '22023'; end if;
  foreach x in array v_ph loop
    if x !~ ('^' || v_id::text || '/round-[a-z0-9-]{1,30}\.jpg$')
       or not exists (select 1 from storage.objects o where o.bucket_id = 'tk-mail' and o.name = x and o.owner = auth.uid()) then
      raise exception 'รูปไม่ถูกต้อง ถ่ายใหม่อีกครั้ง' using errcode = '22023'; end if;
  end loop;
  if (select count(*) from public.tk_mail_rounds r where r.created_at > now() - interval '1 day') >= 12 then
    raise exception 'วันนี้โพสต์รอบพัสดุครบ 12 รอบแล้ว' using errcode = 'PT429'; end if;
  v_hm := to_char(v_t at time zone 'Asia/Bangkok', 'HH24.MI');
  v_label := case when (v_t at time zone 'Asia/Bangkok')::time < time '11:00' then 'รอบเช้า'
    when (v_t at time zone 'Asia/Bangkok')::time < time '13:30' then 'รอบเที่ยง' else 'รอบบ่าย' end || ' ' || v_hm || ' น.';
  insert into public.tk_mail_rounds (id, label, photos, note, by_user, by_name, created_at)
    values (v_id, v_label, v_ph, left(v_note, 300), auth.uid(), private.mail_name(), v_t);
  begin
    perform private.push_notify(array(select u from unnest(private.mail_all_staff()) u where u is distinct from auth.uid()),
      'รับฝากพัสดุ: พัสดุรอบ ' || v_hm || ' น. มาถึงแล้ว', 'เปิดดูรูปโต๊ะวางของว่ามีกล่องของคุณไหม' || coalesce(' · ' || left(v_note, 80), ''),
      '#/mail?box=rounds', 'mail-round');
  exception when others then null; end;
  return v_id;
end $$;

create or replace function public.tk_mail_rounds() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.mail_staff() or private.mail_logger()) then raise exception 'ไม่มีสิทธิ์ดูรายการนี้' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'label', r.label, 'photos', r.photos, 'note', r.note, 'by_name', r.by_name,
      'created_at', r.created_at, 'mine', r.by_user = auth.uid()) order by r.created_at desc)
    from public.tk_mail_rounds r where r.created_at > now() - interval '14 days'), '[]');
end $$;

create or replace function public.tk_mail_round_delete(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.tk_mail_rounds;
begin
  select * into v from public.tk_mail_rounds r where r.id = p_id for update;
  if not found then raise exception 'ไม่พบรอบนี้' using errcode = 'P0002'; end if;
  if not ((v.by_user = auth.uid() and private.mail_logger() and v.created_at > now() - interval '1 day') or private.repair_has('admin')) then
    raise exception 'ลบได้เฉพาะผู้โพสต์ภายใน 1 วัน หรือผู้ดูแลระบบ' using errcode = '42501'; end if;
  insert into private.tk_mail_purge (path) select unnest(v.photos) on conflict do nothing;
  delete from public.tk_mail_rounds r where r.id = p_id;
end $$;

-- important parcels
create or replace function public.tk_mail_expect_save(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_kind text := p ->> 'kind'; v_det text := btrim(coalesce(p ->> 'detail', '')); v_for text := nullif(btrim(coalesce(p ->> 'for_name', '')), ''); v_id uuid;
begin
  if not private.mail_staff() then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  if v_kind is null or v_kind not in ('urgent', 'official', 'fresh', 'fragile', 'proxy') then raise exception 'เลือกประเภทพัสดุ' using errcode = '22023'; end if;
  if char_length(v_det) < 2 then raise exception 'ใส่รายละเอียดพัสดุ' using errcode = '22023'; end if;
  if v_kind = 'proxy' and v_for is null then raise exception 'ใส่ชื่อผู้ที่ฝากรับแทน' using errcode = '22023'; end if;
  if (select count(*) from public.tk_mail_expect e where e.user_id = auth.uid() and e.status in ('open', 'arrived')) >= 5 then
    raise exception 'แจ้งรอรับได้พร้อมกันไม่เกิน 5 รายการ' using errcode = 'PT429'; end if;
  insert into public.tk_mail_expect (user_id, user_name, kind, detail, for_name)
    values (auth.uid(), private.mail_name(), v_kind, left(v_det, 300), left(v_for, 120)) returning id into v_id;
  begin
    perform private.push_notify(array(select u from unnest(private.mail_loggers()) u where u is distinct from auth.uid()),
      'รับฝากพัสดุ: ครูแจ้งรอรับพัสดุสำคัญ',
      case v_kind when 'urgent' then 'ของด่วน' when 'official' then 'พัสดุราชการ' when 'fresh' then 'ของสด' when 'fragile' then 'ของแตกง่าย' else 'ฝากรับแทน' end
        || ' · ' || left(v_det, 120), '#/mail?box=expect', 'mail-expect');
  exception when others then null; end;
  return v_id;
end $$;

create or replace function public.tk_mail_expect_action(p_id uuid, p_action text) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.tk_mail_expect;
begin
  select * into v from public.tk_mail_expect e where e.id = p_id for update;
  if not found then raise exception 'ไม่พบรายการ' using errcode = 'P0002'; end if;
  if p_action = 'arrived' then
    if not private.mail_logger() then raise exception 'เฉพาะเจ้าหน้าที่ป้อมยาม / ธุรการ' using errcode = '42501'; end if;
    if v.status <> 'open' then raise exception 'รายการนี้ไม่ได้รออยู่' using errcode = 'PT409'; end if;
    update public.tk_mail_expect e set status = 'arrived', arrived_at = now(), arrived_name = private.mail_name(), updated_at = now() where e.id = p_id;
    begin
      perform private.push_notify(array[v.user_id], 'รับฝากพัสดุ: พัสดุสำคัญของคุณมาถึงแล้ว', left(v.detail, 120), '#/mail?box=expect', 'mail-expect-arrived');
    exception when others then null; end;
  elsif p_action = 'done' then
    if not (v.user_id = auth.uid() or private.mail_logger()) then raise exception 'ไม่มีสิทธิ์' using errcode = '42501'; end if;
    if v.status not in ('open', 'arrived') then raise exception 'รายการนี้ปิดแล้ว' using errcode = 'PT409'; end if;
    update public.tk_mail_expect e set status = 'done', done_at = now(), updated_at = now() where e.id = p_id;
  elsif p_action = 'cancel' then
    if v.user_id <> auth.uid() then raise exception 'ยกเลิกได้เฉพาะผู้แจ้ง' using errcode = '42501'; end if;
    if v.status <> 'open' then raise exception 'ยกเลิกได้เฉพาะรายการที่ยังรออยู่' using errcode = 'PT409'; end if;
    update public.tk_mail_expect e set status = 'cancelled', done_at = now(), updated_at = now() where e.id = p_id;
  else raise exception 'คำสั่งไม่ถูกต้อง' using errcode = '22023'; end if;
end $$;

create or replace function public.tk_mail_expect_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_log boolean := private.mail_logger();
begin
  if not (private.mail_staff() or v_log) then raise exception 'ไม่มีสิทธิ์ดูรายการนี้' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'detail', e.detail, 'for_name', e.for_name, 'status', e.status,
      'user_name', e.user_name, 'created_at', e.created_at, 'arrived_at', e.arrived_at, 'arrived_name', e.arrived_name, 'done_at', e.done_at,
      'mine', e.user_id = auth.uid()) order by e.status not in ('open', 'arrived'), e.created_at desc)
    from public.tk_mail_expect e
    where (v_log or e.user_id = auth.uid()) and (e.status in ('open', 'arrived') or e.updated_at > now() - interval '14 days')), '[]');
end $$;

-- counts for the menu / bell: + expect (logger: open; staff: own arrived)
create or replace function public.tk_mail_me() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.mail_staff() or private.mail_logger()) then return jsonb_build_object('on', false); end if;
  return jsonb_build_object('on', true, 'logger', private.mail_logger(), 'staff', private.mail_staff(),
    'mine', (select count(*) from public.tk_mail m where m.to_user = auth.uid() and m.status = 'waiting'),
    'unknown', (select count(*) from public.tk_mail m where m.to_user is null and m.status = 'waiting'),
    'claims', case when private.mail_logger() then (select count(*) from public.tk_mail m where m.to_user is null and m.claim_user is not null and m.status = 'waiting') end,
    'waiting', case when private.mail_logger() then (select count(*) from public.tk_mail m where m.status = 'waiting') end,
    'expect', case when private.mail_logger() then (select count(*) from public.tk_mail_expect e where e.status = 'open') end,
    'my_arrived', (select count(*) from public.tk_mail_expect e where e.user_id = auth.uid() and e.status = 'arrived'),
    'round_at', (select max(r.created_at) from public.tk_mail_rounds r));
end $$;

-- lists: waiting + the last 14 days
create or replace function public.tk_mail_list(p_box text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_box = 'mine' and private.mail_staff() then
    return coalesce((select jsonb_agg(private.mail_row(m) order by m.status <> 'waiting', m.created_at desc) from public.tk_mail m
      where (m.to_user = auth.uid() or m.claim_user = auth.uid()) and (m.status = 'waiting' or m.created_at > now() - interval '14 days')), '[]');
  elsif p_box = 'unknown' and (private.mail_staff() or private.mail_logger()) then
    return coalesce((select jsonb_agg(private.mail_row(m) order by m.created_at desc) from public.tk_mail m
      where m.to_user is null and m.status = 'waiting'), '[]');
  elsif p_box = 'all' and private.mail_logger() then
    return coalesce((select jsonb_agg(private.mail_row(m) order by m.status <> 'waiting', m.created_at desc) from public.tk_mail m
      where m.status = 'waiting' or m.created_at > now() - interval '14 days'), '[]');
  end if;
  raise exception 'ไม่มีสิทธิ์ดูรายการนี้' using errcode = '42501';
end $$;

-- clean-up after 14 days + the browser purge queue
create or replace function private.tk_mail_cleanup() returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into private.tk_mail_purge (path) select unnest(r.photos) from public.tk_mail_rounds r where r.created_at < now() - interval '14 days' on conflict do nothing;
  delete from public.tk_mail_rounds r where r.created_at < now() - interval '14 days';
  insert into private.tk_mail_purge (path) select m.photo from public.tk_mail m
    where m.status <> 'waiting' and m.photo is not null and m.photo <> '' and coalesce(m.done_at, m.created_at) < now() - interval '14 days' on conflict do nothing;
  update public.tk_mail m set photo = null where m.status <> 'waiting' and m.photo is not null and m.photo <> '' and coalesce(m.done_at, m.created_at) < now() - interval '14 days';
  delete from public.tk_mail_expect e where e.status in ('done', 'cancelled') and e.updated_at < now() - interval '14 days';
  delete from private.tk_mail_purge q where q.at < now() - interval '60 days';
end $$;
revoke all on function private.tk_mail_cleanup() from public, anon, authenticated;
select cron.schedule('tk-mail-cleanup', '40 19 * * *', 'select private.tk_mail_cleanup()');

create or replace function public.tk_mail_purge_take() returns text[]
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.mail_logger() then return '{}'; end if;
  return coalesce(array(select q.path from private.tk_mail_purge q order by q.at limit 200), '{}');
end $$;

create or replace function public.tk_mail_purge_done(p_paths text[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if not private.mail_logger() then return 0; end if;
  delete from private.tk_mail_purge q where q.path = any (coalesce(p_paths, '{}'))
    and not exists (select 1 from storage.objects o where o.bucket_id = 'tk-mail' and o.name = q.path);
  get diagnostics n = row_count; return n;
end $$;

do $$ declare f text; begin
  foreach f in array array['tk_mail_round_save(jsonb)', 'tk_mail_rounds()', 'tk_mail_round_delete(uuid)', 'tk_mail_expect_save(jsonb)',
    'tk_mail_expect_action(uuid,text)', 'tk_mail_expect_list()', 'tk_mail_purge_take()', 'tk_mail_purge_done(text[])'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- the old texts said "พัสดุถึงโรงเรียน"
do $$ declare r record; d text; begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'private') and p.prosrc like '%พัสดุถึงโรงเรียน%' loop
    d := replace(pg_get_functiondef(r.oid), 'พัสดุถึงโรงเรียน', 'รับฝากพัสดุ');
    execute d;
  end loop;
end $$;
