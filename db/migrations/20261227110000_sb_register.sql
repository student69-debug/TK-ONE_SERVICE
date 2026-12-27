-- งานสารบรรณ = ทะเบียนเลขหนังสือกลางของโรงเรียน (owner, 27 Dec 2026). Design: docs/specs/2026-12-27-saraban-register-design.md
-- One register used by TK ONE SERVICES, TK HR, Student Life and THK-Academic through the same page js/saraban.js.
-- Teachers ask for a number with the finished document attached; ธุรการกลาง approves → the database issues the number.
-- Incoming letters: registered (number at once) → wait for ผอ. (on paper) → clerk routes to one or more departments.
-- Undo: 20261227110000_sb_register.rollback.sql

-- ---------- tables ----------
create table public.sb_entries (
  id uuid primary key default gen_random_uuid(),
  reg text not null check (reg in ('in', 'out', 'order', 'memo', 'ann', 'cert')),
  year int check (year between 2500 and 2700),
  seq int check (seq between 1 and 999999),
  seq_end int,
  sub int not null default 0 check (sub between 0 and 99),
  circular boolean not null default false,
  doc_no text check (length(doc_no) <= 80),
  status text not null default 'draft' check (status in ('draft', 'pending', 'returned', 'numbered', 'wait_dir', 'routed', 'cancelled', 'withdrawn')),
  dept text check (dept in ('hr', 'gen', 'acad', 'life', 'budget')),
  site text not null default 'onestop' check (site in ('onestop', 'hr', 'life', 'acad')),
  doc_date date,
  from_text text check (length(from_text) <= 300),
  to_text text check (length(to_text) <= 300),
  subject text not null check (length(btrim(subject)) between 1 and 500),
  urgency text not null default 'normal' check (urgency in ('normal', 'urgent', 'very', 'most')),
  secret boolean not null default false,
  signer text check (length(signer) <= 200),
  qty int check (qty between 1 and 2000),
  ext_no text check (length(ext_no) <= 120),
  ext_date date,
  recv_at timestamptz,
  dir_note text check (length(dir_note) <= 2000),
  action_note text check (length(action_note) <= 500),
  note text check (length(note) <= 2000),
  files text[] not null default '{}' check (cardinality(files) <= 20),
  dir_files text[] not null default '{}' check (cardinality(dir_files) <= 10),
  requester_id uuid references public.profiles (id) on delete set null,
  requester_name text check (length(requester_name) <= 200),
  numbered_by uuid,
  numbered_name text,
  numbered_at timestamptz,
  return_note text check (length(return_note) <= 1000),
  cancel_note text check (length(cancel_note) <= 1000),
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (seq_end is null or (seq is not null and seq_end >= seq)),
  check (seq is null or year is not null),
  constraint sb_entries_no_overlap exclude using gist (
    reg extensions.gist_text_ops with =, year extensions.gist_int4_ops with =, sub extensions.gist_int4_ops with =,
    (int4range(seq, coalesce(seq_end, seq), '[]')) with &&) where (seq is not null and status <> 'cancelled')
);
create index sb_entries_requester on public.sb_entries (requester_id);
create index sb_entries_status on public.sb_entries (status);
create index sb_entries_reg_year on public.sb_entries (reg, year, seq);
create index sb_entries_dept on public.sb_entries (dept);

create table public.sb_routes (
  entry_id uuid not null references public.sb_entries (id) on delete cascade,
  dept text not null check (dept in ('hr', 'gen', 'acad', 'life', 'budget')),
  at timestamptz not null default now(),
  by_name text,
  primary key (entry_id, dept)
);
create index sb_routes_dept on public.sb_routes (dept);

create table public.sb_history (
  id bigserial primary key,
  entry_id uuid references public.sb_entries (id) on delete cascade,
  at timestamptz not null default now(),
  by_user uuid,
  by_name text,
  action text not null,
  changes jsonb not null default '{}'
);
create index sb_history_entry on public.sb_history (entry_id);

create table public.sb_people (
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null check (role in ('main', 'clerk', 'dept_clerk', 'dept_head', 'dept_deputy')),
  dept text check (dept in ('hr', 'gen', 'acad', 'life', 'budget')),
  by_name text,
  at timestamptz not null default now(),
  check ((role like 'dept_%') = (dept is not null))
);
create unique index sb_people_one on public.sb_people (user_id, role, coalesce(dept, ''));
create index sb_people_dept on public.sb_people (dept, role);

create table public.sb_settings (
  id int primary key check (id = 1),
  formats jsonb not null default '{"in":"{n}","out":"ศธ 04314.11/{n}","circ":"ศธ 04314.11/ว{n}","order":"{n}/{y}","memo":"{n}","ann":"{n}/{y}","cert":"{n}-{m}/{y}"}',
  starts jsonb not null default '{}',
  updated_at timestamptz not null default now(),
  by_name text
);
insert into public.sb_settings (id) values (1);

alter table public.sb_entries enable row level security;
alter table public.sb_routes enable row level security;
alter table public.sb_history enable row level security;
alter table public.sb_people enable row level security;
alter table public.sb_settings enable row level security;
revoke all on public.sb_entries, public.sb_routes, public.sb_history, public.sb_people, public.sb_settings from anon, authenticated;
revoke all on sequence public.sb_history_id_seq from anon, authenticated;
grant select on public.sb_entries, public.sb_routes, public.sb_history, public.sb_settings to authenticated;

create trigger zz_readonly_guard before insert or update or delete on public.sb_entries for each statement execute function private.readonly_guard();
create trigger zz_readonly_guard before insert or update or delete on public.sb_routes for each statement execute function private.readonly_guard();
create trigger zz_readonly_guard before insert or update or delete on public.sb_history for each statement execute function private.readonly_guard();
create trigger zz_readonly_guard before insert or update or delete on public.sb_people for each statement execute function private.readonly_guard();
create trigger zz_readonly_guard before insert or update or delete on public.sb_settings for each statement execute function private.readonly_guard();

-- ---------- helpers ----------
create function private.sb_has(p_roles text[], p_dept text default null) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.is_staff(), false) and exists (
    select 1 from public.sb_people x where x.user_id = auth.uid() and x.role = any (p_roles) and (p_dept is null or x.dept = p_dept))
$$;
create function private.sb_clerk() returns boolean language sql stable security definer set search_path = '' as $$ select private.sb_has(array['main', 'clerk']) $$;
create function private.sb_main() returns boolean language sql stable security definer set search_path = '' as $$ select private.sb_has(array['main']) $$;
create function private.sb_admin() returns boolean language sql stable security definer set search_path = '' as $$ select coalesce(private.is_staff(), false) and coalesce(private.repair_has('admin'), false) $$;
-- departments the caller belongs to with one of the roles (set; used inside policies)
create function private.sb_my_depts(p_roles text[]) returns setof text language sql stable security definer set search_path = '' as $$
  select x.dept from public.sb_people x where x.user_id = auth.uid() and x.role = any (p_roles) and x.dept is not null
$$;
-- incoming letters routed to a department the caller works in (definer: sb_routes' own policy reads sb_entries, so the policy must not read sb_routes directly)
create function private.sb_routed_ids() returns setof uuid language sql stable security definer set search_path = '' as $$
  select r.entry_id from public.sb_routes r where r.dept in (
    select x.dept from public.sb_people x where x.user_id = auth.uid() and x.role in ('dept_clerk', 'dept_head', 'dept_deputy'))
$$;
revoke all on function private.sb_has(text[], text), private.sb_clerk(), private.sb_main(), private.sb_admin(), private.sb_my_depts(text[]), private.sb_routed_ids() from public, anon;
grant execute on function private.sb_routed_ids() to authenticated;
grant execute on function private.sb_has(text[], text), private.sb_clerk(), private.sb_main(), private.sb_admin(), private.sb_my_depts(text[]) to authenticated;

create function private.sb_year() returns int language sql stable set search_path = '' as $$
  select (extract(year from (now() at time zone 'Asia/Bangkok'))::int + 543)
$$;
create function private.sb_reg_th(p text) returns text language sql immutable set search_path = '' as $$
  select case p when 'in' then 'หนังสือรับ' when 'out' then 'หนังสือส่ง' when 'order' then 'คำสั่ง' when 'memo' then 'บันทึกข้อความ'
    when 'ann' then 'ประกาศ' when 'cert' then 'เกียรติบัตร' else p end
$$;
create function private.sb_fmt(p_reg text, p_circ boolean, p_year int, p_seq int, p_end int, p_sub int) returns text
language sql stable security definer set search_path = '' as $$
  select replace(replace(replace(
    coalesce((select s.formats ->> (case when p_reg = 'out' and p_circ then 'circ' else p_reg end) from public.sb_settings s where s.id = 1), '{n}'),
    '{n}', p_seq::text || case when coalesce(p_sub, 0) > 0 then '/' || p_sub else '' end),
    '{m}', coalesce(p_end, p_seq)::text), '{y}', p_year::text)
$$;
-- next number of a register in a year; the caller must hold the advisory lock (sb_lock)
create function private.sb_lock(p_reg text, p_year int) returns void language sql security definer set search_path = '' as $$
  select pg_advisory_xact_lock(hashtext('sb:' || p_reg || ':' || p_year))
$$;
create function private.sb_next(p_reg text, p_year int) returns int language sql stable security definer set search_path = '' as $$
  select greatest(
    coalesce((select max(coalesce(e.seq_end, e.seq)) from public.sb_entries e where e.reg = p_reg and e.year = p_year and e.seq is not null), 0),
    coalesce(((select s.starts ->> (p_reg || ':' || p_year) from public.sb_settings s where s.id = 1))::int - 1, 0)) + 1
$$;
create function private.sb_name() returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select p.name from public.profiles p where p.id = auth.uid()), '')
$$;
create function private.sb_hist(p_entry uuid, p_action text, p_changes jsonb) returns void language sql security definer set search_path = '' as $$
  insert into public.sb_history (entry_id, by_user, by_name, action, changes) values (p_entry, auth.uid(), private.sb_name(), p_action, coalesce(p_changes, '{}'))
$$;
-- notice to people on one site (tag / url per site so it lands in that site's bell); errors never block the step
create function private.sb_notify(p_users uuid[], p_site text, p_title text, p_body text, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_users uuid[] := array(select distinct u from unnest(p_users) u where u is not null and u is distinct from auth.uid());
begin
  if cardinality(v_users) = 0 then return; end if;
  perform private.push_notify(v_users, p_title, left(coalesce(p_body, ''), 300),
    case p_site when 'onestop' then '#/repair/sb?id=' else '#/sb?id=' end || p_id::text,
    case p_site when 'hr' then 'hr-saraban' when 'acad' then 'acad-saraban' when 'life' then 'sb' else 'saraban' end);
exception when others then null;
end $$;
create function private.sb_dept_site(p_dept text) returns text language sql immutable set search_path = '' as $$
  select case p_dept when 'hr' then 'hr' when 'acad' then 'acad' when 'life' then 'life' else 'onestop' end
$$;
create function private.sb_clerks() returns uuid[] language sql stable security definer set search_path = '' as $$
  select array(select distinct x.user_id from public.sb_people x where x.role in ('main', 'clerk'))
$$;
-- files listed for an entry must be in bucket sb-files under "<id>/" and uploaded by the caller (or already on the row)
create function private.sb_files_ok(p_id uuid, p_files text[], p_old text[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(bool_and(
    split_part(f, '/', 1) = p_id::text and split_part(f, '/', 3) = ''
    and (f = any (coalesce(p_old, '{}')) or exists (select 1 from storage.objects o where o.bucket_id = 'sb-files' and o.name = f and o.owner_id = auth.uid()::text))), true)
  from unnest(coalesce(p_files, '{}')) f
$$;
revoke all on function private.sb_year(), private.sb_reg_th(text), private.sb_fmt(text, boolean, int, int, int, int), private.sb_lock(text, int),
  private.sb_next(text, int), private.sb_name(), private.sb_hist(uuid, text, jsonb), private.sb_notify(uuid[], text, text, text, uuid),
  private.sb_dept_site(text), private.sb_clerks(), private.sb_files_ok(uuid, text[], text[]) from public, anon, authenticated;

-- ---------- read policies ----------
create policy "sb entries read" on public.sb_entries for select to authenticated using (
  (select coalesce(private.is_staff(), false)) and (
    requester_id = (select auth.uid())
    or (select private.sb_clerk())
    or (select private.my_role()) = 'executive'
    or dept in (select private.sb_my_depts(array['dept_clerk']))
    or (reg = 'in' and id in (select private.sb_routed_ids()))));
create policy "sb routes read" on public.sb_routes for select to authenticated using (entry_id in (select e.id from public.sb_entries e));
create policy "sb history read" on public.sb_history for select to authenticated using (
  (entry_id is not null and entry_id in (select e.id from public.sb_entries e))
  or (entry_id is null and ((select private.sb_main()) or (select private.sb_admin()))));
create policy "sb settings read" on public.sb_settings for select to authenticated using ((select coalesce(private.is_staff(), false)));

-- ---------- files (bucket sb-files, kept from the old system) ----------
create function private.sb_upload_ok(p_name text) returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.as_uuid(split_part(p_name, '/', 1)); v_e public.sb_entries;
begin
  if v_id is null or split_part(p_name, '/', 3) <> '' or split_part(p_name, '/', 2) !~ '^[A-Za-z0-9._-]{1,120}$' then return false; end if;
  if not coalesce(private.is_staff(), false) then return false; end if;
  if (select count(*) from storage.objects o where o.bucket_id = 'sb-files' and o.owner_id = auth.uid()::text and o.created_at > now() - interval '1 day') >= 60 then return false; end if;
  select * into v_e from public.sb_entries e where e.id = v_id;
  if not found then return true; end if;               -- a new entry: the id is not used yet
  if private.sb_clerk() then return v_e.status <> 'withdrawn'; end if;
  return v_e.requester_id = auth.uid() and v_e.status in ('draft', 'returned');
end $$;
revoke all on function private.sb_upload_ok(text) from public, anon;
grant execute on function private.sb_upload_ok(text) to authenticated;
create policy "sb files upload" on storage.objects for insert to authenticated with check (bucket_id = 'sb-files' and private.sb_upload_ok(name));
create policy "sb files read" on storage.objects for select to authenticated using (
  bucket_id = 'sb-files' and (owner_id = (select auth.uid())::text
    or exists (select 1 from public.sb_entries e where e.id = private.as_uuid(split_part(name, '/', 1)))));

-- ---------- RPCs ----------
create function public.sb_me() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_on boolean; v_clerk boolean := private.sb_clerk();
begin
  if not coalesce(private.is_staff(), false) then return null; end if;
  select t.saraban into v_on from private.tk_switch t where t.id = 1;
  return jsonb_build_object(
    'on', coalesce(v_on, false),
    'admin', private.sb_admin(),
    'main', private.sb_main(),
    'clerk', v_clerk,
    'exec', private.my_role() = 'executive',
    'depts', coalesce((select jsonb_agg(jsonb_build_object('dept', x.dept, 'role', x.role)) from public.sb_people x where x.user_id = auth.uid() and x.dept is not null), '[]'),
    'waiting', case when v_clerk then (select count(*) from public.sb_entries e where e.status in ('pending', 'wait_dir')) else 0 end
      + (select count(*) from public.sb_entries e where e.requester_id = auth.uid() and e.status = 'returned'),
    'formats', (select s.formats from public.sb_settings s where s.id = 1));
end $$;

-- teacher: save a draft or send a number request (any register but 'in' unless forwarding an incoming letter)
create function public.sb_save(p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid := coalesce(private.as_uuid(p ->> 'id'), gen_random_uuid()); v_old public.sb_entries; v_new boolean;
  v_reg text := p ->> 'reg'; v_send boolean := coalesce((p ->> 'send')::boolean, false); v_files text[];
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะบุคลากรของโรงเรียน' using errcode = '42501'; end if;
  if v_reg not in ('in', 'out', 'order', 'memo', 'ann', 'cert') then raise exception 'เลือกทะเบียนก่อน' using errcode = '22023'; end if;
  if coalesce(p ->> 'dept', '') not in ('hr', 'gen', 'acad', 'life', 'budget') then raise exception 'เลือกฝ่ายก่อน' using errcode = '22023'; end if;
  if coalesce(p ->> 'site', '') not in ('onestop', 'hr', 'life', 'acad') then raise exception 'ไม่รู้จักเว็บที่ยื่น' using errcode = '22023'; end if;
  if length(btrim(coalesce(p ->> 'subject', ''))) = 0 then raise exception 'กรอกเรื่องก่อน' using errcode = '22023'; end if;
  select * into v_old from public.sb_entries e where e.id = v_id for update;
  v_new := not found;
  if not v_new and (v_old.requester_id is distinct from auth.uid() or v_old.status not in ('draft', 'returned')) then
    raise exception 'แก้ได้เฉพาะคำขอของคุณที่ยังไม่ส่ง หรือที่ถูกส่งกลับ' using errcode = 'PT409';
  end if;
  v_files := array(select jsonb_array_elements_text(coalesce(p -> 'files', '[]')));
  if not private.sb_files_ok(v_id, v_files, case when v_new then '{}' else v_old.files end) then
    raise exception 'ไฟล์แนบไม่ถูกต้อง' using errcode = '22023';
  end if;
  if v_send then
    if cardinality(v_files) = 0 then raise exception 'ต้องแนบไฟล์เอกสารอย่างน้อย 1 ไฟล์ก่อนขอเลข' using errcode = '22023'; end if;
    if v_reg = 'cert' and coalesce((p ->> 'qty')::int, 0) not between 1 and 2000 then raise exception 'กรอกจำนวนเกียรติบัตร (1–2000 ใบ)' using errcode = '22023'; end if;
    if (select count(*) from public.sb_entries e where e.requester_id = auth.uid() and e.sent_at > now() - interval '1 day') >= 30 then
      raise exception 'ส่งคำขอได้วันละ 30 รายการ' using errcode = '22023';
    end if;
  end if;
  if v_new then
    insert into public.sb_entries (id, reg, status, subject, requester_id, requester_name, dept, site)
    values (v_id, v_reg, 'draft', btrim(p ->> 'subject'), auth.uid(), private.sb_name(), p ->> 'dept', p ->> 'site');
  end if;
  update public.sb_entries e set
    reg = v_reg, dept = p ->> 'dept', site = p ->> 'site',
    circular = v_reg = 'out' and coalesce((p ->> 'circular')::boolean, false),
    subject = btrim(p ->> 'subject'),
    doc_date = nullif(p ->> 'doc_date', '')::date,
    from_text = nullif(btrim(coalesce(p ->> 'from_text', '')), ''), to_text = nullif(btrim(coalesce(p ->> 'to_text', '')), ''),
    urgency = coalesce(nullif(p ->> 'urgency', ''), 'normal'), secret = coalesce((p ->> 'secret')::boolean, false),
    signer = nullif(btrim(coalesce(p ->> 'signer', '')), ''), qty = case when v_reg = 'cert' then nullif(p ->> 'qty', '')::int end,
    ext_no = nullif(btrim(coalesce(p ->> 'ext_no', '')), ''), ext_date = nullif(p ->> 'ext_date', '')::date,
    action_note = nullif(btrim(coalesce(p ->> 'action_note', '')), ''), note = nullif(btrim(coalesce(p ->> 'note', '')), ''),
    files = v_files,
    status = case when v_send then 'pending' else e.status end,
    sent_at = case when v_send then now() else e.sent_at end,
    updated_at = now()
  where e.id = v_id;
  perform private.sb_hist(v_id, case when v_send then (case when v_old.status = 'returned' then 'resend' else 'send' end) else 'save' end, '{}');
  if v_send then
    perform private.sb_notify(private.sb_clerks(), 'onestop', 'งานสารบรรณ: มีคำขอเลข' || private.sb_reg_th(v_reg),
      private.sb_name() || ' · ' || left(btrim(p ->> 'subject'), 60), v_id);
  end if;
  return v_id;
end $$;

create function public.sb_withdraw(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.sb_entries e set status = 'withdrawn', updated_at = now()
  where e.id = p_id and e.requester_id = auth.uid() and e.status in ('draft', 'pending', 'returned');
  if not found then raise exception 'ยกเลิกได้เฉพาะคำขอของคุณที่ยังไม่ได้เลข' using errcode = 'PT409'; end if;
  perform private.sb_hist(p_id, 'withdraw', '{}');
end $$;

-- give a number (or a chosen number) to a row under the lock; raises a Thai message when it is taken
create function private.sb_give_number(p_id uuid, p_seq int, p_sub int) returns void language plpgsql security definer set search_path = '' as $$
declare v public.sb_entries; v_year int := private.sb_year(); v_seq int; v_end int;
begin
  select * into v from public.sb_entries e where e.id = p_id;
  perform private.sb_lock(v.reg, v_year);
  v_seq := coalesce(p_seq, private.sb_next(v.reg, v_year));
  v_end := case when v.reg = 'cert' then v_seq + coalesce(v.qty, 1) - 1 end;
  begin
    update public.sb_entries e set year = v_year, seq = v_seq, seq_end = v_end, sub = coalesce(p_sub, 0),
      doc_no = private.sb_fmt(v.reg, v.circular, v_year, v_seq, v_end, coalesce(p_sub, 0)),
      numbered_by = auth.uid(), numbered_name = private.sb_name(), numbered_at = now(), updated_at = now()
    where e.id = p_id;
  exception when exclusion_violation then
    raise exception 'เลขนี้ถูกใช้แล้วในทะเบียน% ปี %', private.sb_reg_th(v.reg), v_year using errcode = 'PT409';
  end;
end $$;
revoke all on function private.sb_give_number(uuid, int, int) from public, anon, authenticated;

create function public.sb_clerk(p_id uuid, p_action text, p jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v public.sb_entries; v_after public.sb_entries; v_note text := btrim(coalesce(p ->> 'note', '')); v_d text; v_new text[]; v_ch jsonb := '{}'; k text;
  v_keys text[] := array['reg', 'circular', 'year', 'seq', 'seq_end', 'sub', 'dept', 'doc_date', 'from_text', 'to_text', 'subject', 'urgency', 'secret', 'signer', 'qty',
    'ext_no', 'ext_date', 'recv_at', 'dir_note', 'action_note', 'note', 'files', 'dir_files', 'requester_name'];
  v_j jsonb;
begin
  if not private.sb_clerk() then raise exception 'เฉพาะธุรการกลาง' using errcode = '42501'; end if;
  select * into v from public.sb_entries e where e.id = p_id for update;
  if not found then raise exception 'ไม่พบรายการ' using errcode = 'P0002'; end if;

  if p_action = 'approve' then
    if v.status <> 'pending' then raise exception 'รายการนี้ไม่ได้รออนุมัติ' using errcode = 'PT409'; end if;
    perform private.sb_give_number(p_id, nullif(p ->> 'seq', '')::int, nullif(p ->> 'sub', '')::int);
    update public.sb_entries e set status = case when e.reg = 'in' then 'wait_dir' else 'numbered' end, return_note = null where e.id = p_id;
    select * into v_after from public.sb_entries e where e.id = p_id;
    perform private.sb_hist(p_id, 'approve', jsonb_build_object('doc_no', jsonb_build_array(null, v_after.doc_no)));
    perform private.sb_notify(array[v.requester_id], v.site, 'งานสารบรรณ: ได้เลขแล้ว ' || v_after.doc_no, private.sb_reg_th(v.reg) || ' · ' || left(v.subject, 60), p_id);

  elsif p_action = 'return' then
    if v.status <> 'pending' then raise exception 'รายการนี้ไม่ได้รออนุมัติ' using errcode = 'PT409'; end if;
    if length(v_note) < 3 then raise exception 'ใส่เหตุผลที่ส่งกลับ' using errcode = '22023'; end if;
    update public.sb_entries e set status = 'returned', return_note = left(v_note, 1000), updated_at = now() where e.id = p_id;
    perform private.sb_hist(p_id, 'return', jsonb_build_object('note', v_note));
    perform private.sb_notify(array[v.requester_id], v.site, 'งานสารบรรณ: คำขอเลขถูกส่งกลับ', left(v.subject, 60) || ' · ' || left(v_note, 120), p_id);

  elsif p_action = 'cancel' then
    if v.status in ('cancelled', 'withdrawn') then raise exception 'รายการนี้ยกเลิกไปแล้ว' using errcode = 'PT409'; end if;
    if length(v_note) < 3 then raise exception 'ใส่เหตุผลที่ยกเลิก' using errcode = '22023'; end if;
    update public.sb_entries e set status = 'cancelled', cancel_note = left(v_note, 1000), updated_at = now() where e.id = p_id;
    perform private.sb_hist(p_id, 'cancel', jsonb_build_object('note', v_note, 'status', jsonb_build_array(v.status, 'cancelled')));
    perform private.sb_notify(array[v.requester_id], v.site, 'งานสารบรรณ: ธุรการกลางยกเลิกเลข ' || coalesce(v.doc_no, ''), left(v.subject, 60) || ' · ' || left(v_note, 120), p_id);

  elsif p_action = 'restore' then        -- undo a cancel (the number must still be free)
    if v.status <> 'cancelled' then raise exception 'รายการนี้ไม่ได้ถูกยกเลิก' using errcode = 'PT409'; end if;
    begin
      update public.sb_entries e set status = case when e.seq is null then 'pending' when e.reg = 'in' then
          case when exists (select 1 from public.sb_routes r where r.entry_id = p_id) then 'routed' else 'wait_dir' end else 'numbered' end,
        cancel_note = null, updated_at = now() where e.id = p_id;
    exception when exclusion_violation then
      raise exception 'เลขเดิมถูกใช้ไปแล้ว แก้เลขก่อนเรียกคืน' using errcode = 'PT409';
    end;
    perform private.sb_hist(p_id, 'restore', '{}');

  elsif p_action = 'edit' then
    if v.status = 'withdrawn' then raise exception 'ผู้ขอยกเลิกรายการนี้แล้ว' using errcode = 'PT409'; end if;
    v_j := coalesce(p -> 'set', '{}');
    if (v_j ? 'files') and not private.sb_files_ok(p_id, array(select jsonb_array_elements_text(v_j -> 'files')), v.files || v.dir_files) then
      raise exception 'ไฟล์แนบไม่ถูกต้อง' using errcode = '22023';
    end if;
    if (v_j ? 'dir_files') and not private.sb_files_ok(p_id, array(select jsonb_array_elements_text(v_j -> 'dir_files')), v.files || v.dir_files) then
      raise exception 'ไฟล์แนบไม่ถูกต้อง' using errcode = '22023';
    end if;
    if (v_j ? 'seq') or (v_j ? 'year') or (v_j ? 'reg') then perform private.sb_lock(coalesce(v_j ->> 'reg', v.reg), coalesce((v_j ->> 'year')::int, v.year, private.sb_year())); end if;
    begin
      update public.sb_entries e set
        reg = case when v_j ? 'reg' then v_j ->> 'reg' else e.reg end,
        circular = case when v_j ? 'circular' then coalesce((v_j ->> 'circular')::boolean, false) else e.circular end,
        year = case when v_j ? 'year' then nullif(v_j ->> 'year', '')::int else e.year end,
        seq = case when v_j ? 'seq' then nullif(v_j ->> 'seq', '')::int else e.seq end,
        seq_end = case when v_j ? 'seq_end' then nullif(v_j ->> 'seq_end', '')::int else e.seq_end end,
        sub = case when v_j ? 'sub' then coalesce(nullif(v_j ->> 'sub', '')::int, 0) else e.sub end,
        dept = case when v_j ? 'dept' then nullif(v_j ->> 'dept', '') else e.dept end,
        doc_date = case when v_j ? 'doc_date' then nullif(v_j ->> 'doc_date', '')::date else e.doc_date end,
        from_text = case when v_j ? 'from_text' then nullif(btrim(v_j ->> 'from_text'), '') else e.from_text end,
        to_text = case when v_j ? 'to_text' then nullif(btrim(v_j ->> 'to_text'), '') else e.to_text end,
        subject = case when v_j ? 'subject' then btrim(v_j ->> 'subject') else e.subject end,
        urgency = case when v_j ? 'urgency' then coalesce(nullif(v_j ->> 'urgency', ''), 'normal') else e.urgency end,
        secret = case when v_j ? 'secret' then coalesce((v_j ->> 'secret')::boolean, false) else e.secret end,
        signer = case when v_j ? 'signer' then nullif(btrim(v_j ->> 'signer'), '') else e.signer end,
        qty = case when v_j ? 'qty' then nullif(v_j ->> 'qty', '')::int else e.qty end,
        ext_no = case when v_j ? 'ext_no' then nullif(btrim(v_j ->> 'ext_no'), '') else e.ext_no end,
        ext_date = case when v_j ? 'ext_date' then nullif(v_j ->> 'ext_date', '')::date else e.ext_date end,
        recv_at = case when v_j ? 'recv_at' then nullif(v_j ->> 'recv_at', '')::timestamptz else e.recv_at end,
        dir_note = case when v_j ? 'dir_note' then nullif(btrim(v_j ->> 'dir_note'), '') else e.dir_note end,
        action_note = case when v_j ? 'action_note' then nullif(btrim(v_j ->> 'action_note'), '') else e.action_note end,
        note = case when v_j ? 'note' then nullif(btrim(v_j ->> 'note'), '') else e.note end,
        files = case when v_j ? 'files' then array(select jsonb_array_elements_text(v_j -> 'files')) else e.files end,
        dir_files = case when v_j ? 'dir_files' then array(select jsonb_array_elements_text(v_j -> 'dir_files')) else e.dir_files end,
        requester_name = case when v_j ? 'requester_name' then nullif(btrim(v_j ->> 'requester_name'), '') else e.requester_name end,
        updated_at = now()
      where e.id = p_id;
      update public.sb_entries e set doc_no = case when e.seq is null then null else private.sb_fmt(e.reg, e.circular, e.year, e.seq, e.seq_end, e.sub) end where e.id = p_id;
    exception when exclusion_violation then
      raise exception 'เลขนี้ถูกใช้แล้ว (ซ้ำหรือทับช่วงเลขของรายการอื่น)' using errcode = 'PT409';
    when check_violation then
      raise exception 'ข้อมูลไม่ถูกต้อง (เช่น เลขสิ้นสุดน้อยกว่าเลขเริ่ม หรือช่องยาวเกินไป)' using errcode = '22023';
    end;
    select * into v_after from public.sb_entries e where e.id = p_id;
    foreach k in array v_keys || array['doc_no'] loop
      if to_jsonb(v) -> k is distinct from to_jsonb(v_after) -> k then v_ch := v_ch || jsonb_build_object(k, jsonb_build_array(to_jsonb(v) -> k, to_jsonb(v_after) -> k)); end if;
    end loop;
    if v_ch = '{}' then return to_jsonb(v_after); end if;
    perform private.sb_hist(p_id, 'edit', v_ch || case when v_note <> '' then jsonb_build_object('note', v_note) else '{}' end);

  elsif p_action = 'route' then
    if v.reg <> 'in' or v.status not in ('wait_dir', 'routed') then raise exception 'ส่งต่อได้เฉพาะหนังสือรับที่ลงเลขแล้ว' using errcode = 'PT409'; end if;
    v_new := array(select d from jsonb_array_elements_text(coalesce(p -> 'depts', '[]')) d where d in ('hr', 'gen', 'acad', 'life', 'budget')
      and not exists (select 1 from public.sb_routes r where r.entry_id = p_id and r.dept = d));
    if cardinality(v_new) = 0 and not exists (select 1 from public.sb_routes r where r.entry_id = p_id) then raise exception 'เลือกฝ่ายที่ต้องปฏิบัติอย่างน้อย 1 ฝ่าย' using errcode = '22023'; end if;
    if p ? 'dir_files' and not private.sb_files_ok(p_id, array(select jsonb_array_elements_text(p -> 'dir_files')), v.files || v.dir_files) then
      raise exception 'ไฟล์แนบไม่ถูกต้อง' using errcode = '22023';
    end if;
    update public.sb_entries e set status = 'routed',
      dir_note = case when p ? 'dir_note' then nullif(btrim(p ->> 'dir_note'), '') else e.dir_note end,
      dir_files = case when p ? 'dir_files' then array(select jsonb_array_elements_text(p -> 'dir_files')) else e.dir_files end,
      updated_at = now() where e.id = p_id;
    insert into public.sb_routes (entry_id, dept, by_name) select p_id, d, private.sb_name() from unnest(v_new) d;
    perform private.sb_hist(p_id, 'route', jsonb_build_object('depts', to_jsonb(v_new), 'dir_note', p ->> 'dir_note'));
    foreach v_d in array v_new loop
      perform private.sb_notify(array(select x.user_id from public.sb_people x where x.dept = v_d and x.role in ('dept_clerk', 'dept_head', 'dept_deputy')),
        private.sb_dept_site(v_d), 'งานสารบรรณ: หนังสือรับเลขที่ ' || coalesce(v.doc_no, '') || ' ส่งถึงฝ่าย',
        case when v.secret then 'หนังสือลับ' else left(v.subject, 60) end, p_id);
    end loop;

  elsif p_action = 'unroute' then
    delete from public.sb_routes r where r.entry_id = p_id and r.dept = p ->> 'dept';
    if not found then raise exception 'ไม่พบฝ่ายนี้ในรายการ' using errcode = 'P0002'; end if;
    update public.sb_entries e set status = case when exists (select 1 from public.sb_routes r where r.entry_id = p_id) then 'routed' else 'wait_dir' end, updated_at = now()
    where e.id = p_id and e.status in ('wait_dir', 'routed');
    perform private.sb_hist(p_id, 'unroute', jsonb_build_object('dept', p ->> 'dept'));

  else
    raise exception 'ไม่รู้จักคำสั่ง %', p_action using errcode = '22023';
  end if;
  select * into v_after from public.sb_entries e where e.id = p_id;
  return to_jsonb(v_after);
end $$;

-- clerk: enter a row with its number at once (incoming letter, or a number given by hand / back-filled)
create function public.sb_direct(p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid := coalesce(private.as_uuid(p ->> 'id'), gen_random_uuid()); v_reg text := p ->> 'reg'; v_files text[];
begin
  if not private.sb_clerk() then raise exception 'เฉพาะธุรการกลาง' using errcode = '42501'; end if;
  if v_reg not in ('in', 'out', 'order', 'memo', 'ann', 'cert') then raise exception 'เลือกทะเบียนก่อน' using errcode = '22023'; end if;
  if length(btrim(coalesce(p ->> 'subject', ''))) = 0 then raise exception 'กรอกเรื่องก่อน' using errcode = '22023'; end if;
  if exists (select 1 from public.sb_entries e where e.id = v_id) then raise exception 'รายการนี้มีอยู่แล้ว' using errcode = 'PT409'; end if;
  v_files := array(select jsonb_array_elements_text(coalesce(p -> 'files', '[]')));
  if not private.sb_files_ok(v_id, v_files, '{}') then raise exception 'ไฟล์แนบไม่ถูกต้อง' using errcode = '22023'; end if;
  if v_reg = 'in' and cardinality(v_files) = 0 then raise exception 'แนบไฟล์หนังสือที่ลงรับ' using errcode = '22023'; end if;
  if v_reg = 'cert' and coalesce((p ->> 'qty')::int, 0) not between 1 and 2000 then raise exception 'กรอกจำนวนเกียรติบัตร (1–2000 ใบ)' using errcode = '22023'; end if;
  insert into public.sb_entries (id, reg, status, subject, requester_id, requester_name, dept, site, circular, doc_date, from_text, to_text, urgency, secret,
    signer, qty, ext_no, ext_date, recv_at, action_note, note, files, sent_at)
  values (v_id, v_reg, 'pending', btrim(p ->> 'subject'), null, coalesce(nullif(btrim(p ->> 'requester_name'), ''), private.sb_name()),
    nullif(p ->> 'dept', ''), 'onestop', v_reg = 'out' and coalesce((p ->> 'circular')::boolean, false), nullif(p ->> 'doc_date', '')::date,
    nullif(btrim(coalesce(p ->> 'from_text', '')), ''), nullif(btrim(coalesce(p ->> 'to_text', '')), ''), coalesce(nullif(p ->> 'urgency', ''), 'normal'),
    coalesce((p ->> 'secret')::boolean, false), nullif(btrim(coalesce(p ->> 'signer', '')), ''), case when v_reg = 'cert' then (p ->> 'qty')::int end,
    nullif(btrim(coalesce(p ->> 'ext_no', '')), ''), nullif(p ->> 'ext_date', '')::date,
    case when v_reg = 'in' then coalesce(nullif(p ->> 'recv_at', '')::timestamptz, now()) end,
    nullif(btrim(coalesce(p ->> 'action_note', '')), ''), nullif(btrim(coalesce(p ->> 'note', '')), ''), v_files, now());
  perform private.sb_give_number(v_id, nullif(p ->> 'seq', '')::int, nullif(p ->> 'sub', '')::int);
  update public.sb_entries e set status = case when v_reg = 'in' then 'wait_dir' else 'numbered' end where e.id = v_id;
  perform private.sb_hist(v_id, 'direct', jsonb_build_object('doc_no', (select e.doc_no from public.sb_entries e where e.id = v_id)));
  return v_id;
end $$;

create function public.sb_people_list() returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.sb_main() or private.sb_admin() or private.sb_clerk() then coalesce((
    select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', p.name, 'role', x.role, 'dept', x.dept) order by x.role, x.dept, p.name)
    from public.sb_people x join public.profiles p on p.id = x.user_id), '[]') end
$$;

create function public.sb_people_set(p_user uuid, p_role text, p_dept text, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  if p_role not in ('main', 'clerk', 'dept_clerk', 'dept_head', 'dept_deputy') then raise exception 'ไม่รู้จักบทบาท' using errcode = '22023'; end if;
  if p_role = 'main' then
    if not private.sb_admin() then raise exception 'ธุรการกลางหลักตั้งได้เฉพาะผู้ดูแลระบบ TK ONE SERVICES' using errcode = '42501'; end if;
  elsif not (private.sb_main() or private.sb_admin()) then
    raise exception 'เฉพาะธุรการกลางหลักหรือผู้ดูแลระบบ' using errcode = '42501';
  end if;
  if (p_role like 'dept_%') <> (p_dept is not null) or (p_dept is not null and p_dept not in ('hr', 'gen', 'acad', 'life', 'budget')) then
    raise exception 'เลือกฝ่ายให้ถูกต้อง' using errcode = '22023';
  end if;
  select p.name into v_name from public.profiles p where p.id = p_user and p.role not in ('pending', 'parent', 'security', 'intern') and coalesce(p.staff_status, 'active') = 'active';
  if not found then raise exception 'ไม่พบบุคลากรคนนี้' using errcode = 'P0002'; end if;
  if p_on then
    insert into public.sb_people (user_id, role, dept, by_name) values (p_user, p_role, p_dept, private.sb_name()) on conflict do nothing;
  else
    delete from public.sb_people x where x.user_id = p_user and x.role = p_role and x.dept is not distinct from p_dept;
  end if;
  perform private.sb_hist(null, 'people', jsonb_build_object('name', v_name, 'role', p_role, 'dept', p_dept, 'on', p_on));
end $$;

create function public.sb_settings_set(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare k text; v text;
begin
  if not (private.sb_main() or private.sb_admin()) then raise exception 'เฉพาะธุรการกลางหลักหรือผู้ดูแลระบบ' using errcode = '42501'; end if;
  for k, v in select key, value from jsonb_each_text(coalesce(p -> 'formats', '{}')) loop
    if k not in ('in', 'out', 'circ', 'order', 'memo', 'ann', 'cert') or strpos(v, '{n}') = 0 or length(v) > 60 then
      raise exception 'รูปแบบเลขต้องมี {n} และยาวไม่เกิน 60 ตัว' using errcode = '22023';
    end if;
  end loop;
  for k, v in select key, value from jsonb_each_text(coalesce(p -> 'starts', '{}')) loop
    if k !~ '^(in|out|order|memo|ann|cert):2[5-6][0-9]{2}$' or v !~ '^[0-9]{1,6}$' or v::int < 1 then
      raise exception 'เลขเริ่มต้นไม่ถูกต้อง' using errcode = '22023';
    end if;
  end loop;
  update public.sb_settings s set formats = s.formats || coalesce(p -> 'formats', '{}'), starts = s.starts || coalesce(p -> 'starts', '{}'),
    updated_at = now(), by_name = private.sb_name() where s.id = 1;
  perform private.sb_hist(null, 'settings', coalesce(p, '{}'));
end $$;

create function public.sb_staff() returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.sb_main() or private.sb_admin() then coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name)
    from public.profiles p where p.role not in ('pending', 'parent', 'security', 'intern') and coalesce(p.staff_status, 'active') = 'active'), '[]') end
$$;

revoke all on function public.sb_me(), public.sb_save(jsonb), public.sb_withdraw(uuid), public.sb_clerk(uuid, text, jsonb), public.sb_direct(jsonb),
  public.sb_people_list(), public.sb_people_set(uuid, text, text, boolean), public.sb_settings_set(jsonb), public.sb_staff() from public, anon;
grant execute on function public.sb_me(), public.sb_save(jsonb), public.sb_withdraw(uuid), public.sb_clerk(uuid, text, jsonb), public.sb_direct(jsonb),
  public.sb_people_list(), public.sb_people_set(uuid, text, text, boolean), public.sb_settings_set(jsonb), public.sb_staff() to authenticated;

-- ---------- Drive copy: numbered, not secret → งานสารบรรณ/<ปี>/<ทะเบียน>/<เลข>_<file> ----------
do $do$
declare d text; v_old text := E'  elsif p_bucket = ''sb-files'' then\n    return;';
  v_new text := E'  elsif p_bucket = ''sb-files'' then\n'
    || E'    select x.reg, x.year, x.doc_no, x.secret, x.status into c from public.sb_entries x where x.id = private.as_uuid(split_part(p_path, ''/'', 1));\n'
    || E'    if not found or c.doc_no is null or c.secret or c.status in (''withdrawn'', ''draft'', ''pending'', ''returned'') then return; end if;\n'
    || E'    return query select ''งานสารบรรณ'', c.year::text, private.sb_reg_th(c.reg),\n'
    || E'      regexp_replace(c.doc_no, ''[\\\\/:*?"<>|]+'', ''_'', ''g'') || ''_'' || split_part(p_path, ''/'', 2), false;';
begin
  d := pg_get_functiondef('public.drive_sync_target(text,text)'::regprocedure);
  if strpos(d, v_old) = 0 then raise exception 'drive_sync_target: sb-files stub not found'; end if;
  execute replace(d, v_old, v_new);
end $do$;

-- ---------- push routing: tag acad-… lands in THK-Academic like its urls ----------
do $do$
declare d text; v_old text := E'v_acad boolean := coalesce(p_url, '''') ~ ';
begin
  d := pg_get_functiondef('private.push_notify(uuid[],text,text,text,text)'::regprocedure);
  if strpos(d, v_old) = 0 then raise exception 'push_notify: v_acad line not found'; end if;
  execute replace(d, v_old, E'v_acad boolean := coalesce(p_tag, '''') like ''acad-%'' or coalesce(p_url, '''') ~ ');
end $do$;
