-- TK ONE: ความเห็น / ข้อเสนอแนะ / ร้องเรียน (owner, 25 Dec 2026: "การรับความเห็นหรือการแจ้งเพื่อปรับปรุงระบบให้ดีขึ้น หรือร้องเรียน … เป็น popup ที่อยู่หน้าแรกของ tk one";
-- chose: sent to the unit of that service · sender may hide their name · popup after the sender's own job is finished)
-- rollback: 20261225200000_tk_feedback.rollback.sql

create table public.tk_feedback (
  id uuid primary key default gen_random_uuid(),
  svc text not null check (svc in ('repair', 'svc', 'veh', 'sec', 'fives', 'other')),
  kind text not null check (kind in ('rate', 'suggest', 'complain', 'skip')),
  ref_id uuid,
  ref_label text check (char_length(ref_label) <= 200),
  rating int check (rating between 1 and 5),
  message text check (char_length(message) <= 2000),
  anonymous boolean not null default false,
  by_user uuid not null references public.profiles (id) on delete cascade,
  by_name text,
  status text not null default 'new' check (status in ('new', 'answered', 'closed')),
  answer text check (char_length(answer) <= 2000),
  answer_by uuid,
  answer_name text,
  answer_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index tk_feedback_one_per_job on public.tk_feedback (by_user, svc, ref_id) where ref_id is not null;
create index tk_feedback_svc_at on public.tk_feedback (svc, created_at desc);
alter table public.tk_feedback enable row level security; -- no policies: read and write only through the functions below
revoke all on public.tk_feedback from public, anon, authenticated;
create trigger zz_readonly_guard before insert or update or delete on public.tk_feedback for each statement execute function private.readonly_guard();

-- who reads / answers a service's feedback (TK ONE admins read everything)
create function private.tk_fb_reader(p_svc text) returns boolean language sql stable security definer set search_path = '' as $f$
  select coalesce(private.repair_has('admin'), false) or case p_svc
    when 'svc' then coalesce(private.svc_has('approver', null), false)
    when 'veh' then coalesce(private.veh_admin(), false)
    when 'sec' then coalesce(private.sec_admin(), false)
    when 'fives' then coalesce(private.fs_admin(), false)
    else false end $f$;
create function private.tk_fb_readers(p_svc text) returns uuid[] language sql stable security definer set search_path = '' as $f$
  select coalesce(array_agg(distinct u), '{}') from (
    select r.user_id u from public.repair_roles r where r.role = 'admin'
    union select r.user_id from public.svc_roles r where p_svc = 'svc' and r.role = 'approver'
    union select r.user_id from public.veh_roles r where p_svc = 'veh' and r.role = 'admin'
    union select r.user_id from public.sec_roles r where p_svc = 'sec' and r.role = 'admin'
    union select t.user_id from public.fs_team t where p_svc = 'fives' and t.role = 'admin') x where u is not null $f$;
revoke all on function private.tk_fb_reader(text), private.tk_fb_readers(text) from public, anon, authenticated;

-- send: p = {svc, kind rate|suggest|complain|skip, ref_id?, rating?, message?, anonymous?}
create function public.tk_fb_send(p jsonb) returns uuid language plpgsql security definer set search_path = '' as $f$
declare v_svc text := p ->> 'svc'; v_kind text := p ->> 'kind'; v_ref uuid; v_label text; v_rate int; v_msg text := nullif(btrim(coalesce(p ->> 'message', '')), '');
  v_id uuid; v_anon boolean := coalesce((p ->> 'anonymous')::boolean, false);
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  if v_svc is null or v_svc not in ('repair', 'svc', 'veh', 'sec', 'fives', 'other') then raise exception 'เลือกงานที่ต้องการให้ความเห็น'; end if;
  if v_kind is null or v_kind not in ('rate', 'suggest', 'complain', 'skip') then raise exception 'เลือกประเภท'; end if;
  begin v_ref := nullif(p ->> 'ref_id', '')::uuid; v_rate := nullif(p ->> 'rating', '')::int; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_rate is not null and v_rate not between 1 and 5 then raise exception 'คะแนน 1–5'; end if;
  if v_kind = 'rate' and v_rate is null then raise exception 'ให้คะแนน 1–5 ดาว'; end if;
  if v_kind in ('suggest', 'complain') and char_length(coalesce(v_msg, '')) < 3 then raise exception 'พิมพ์ข้อความอย่างน้อย 3 ตัวอักษร'; end if;
  if char_length(coalesce(v_msg, '')) > 2000 then raise exception 'ข้อความยาวเกิน 2,000 ตัวอักษร'; end if;
  if v_kind = 'skip' and v_ref is null then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  if v_ref is not null then
    -- only the requester of a finished job may rate it
    if v_svc = 'repair' then
      select r.doc_no || ' · ' || coalesce(r.item, '') into v_label from public.repair_requests r where r.id = v_ref and r.requester_id = auth.uid() and r.status = 'completed';
    elsif v_svc = 'svc' then
      select b.doc_no || ' · ' || b.title into v_label from public.svc_bookings b where b.id = v_ref and b.requester_id = auth.uid()
        and b.status in ('approved', 'in_preparation', 'ready', 'done') and b.ends_at < now();
    elsif v_svc = 'veh' then
      select v.doc_no || ' · ' || coalesce(v.destination, '') into v_label from public.veh_requests v where v.id = v_ref and v.requester_id = auth.uid()
        and (v.status in ('returned', 'done') or (v.status = 'approved' and v.ends_at < now()));
    end if;
    if v_label is null then raise exception 'ให้ความเห็นได้เฉพาะงานของคุณที่เสร็จแล้ว'; end if;
    if exists (select 1 from public.tk_feedback f where f.by_user = auth.uid() and f.svc = v_svc and f.ref_id = v_ref) then raise exception 'ให้ความเห็นงานนี้แล้ว'; end if;
  end if;
  if v_kind <> 'skip' and (select count(*) from public.tk_feedback f where f.by_user = auth.uid() and f.kind <> 'skip' and f.created_at > now() - interval '1 day') >= 20 then
    raise exception 'ส่งความเห็นได้ไม่เกิน 20 เรื่องต่อวัน'; end if;
  insert into public.tk_feedback (svc, kind, ref_id, ref_label, rating, message, anonymous, by_user, by_name)
    values (v_svc, v_kind, v_ref, left(v_label, 200), v_rate, case when v_kind = 'skip' then null else left(v_msg, 2000) end, v_anon, auth.uid(),
      (select left(pr.name, 200) from public.profiles pr where pr.id = auth.uid()))
    returning id into v_id;
  if v_kind <> 'skip' then
    begin perform private.push_notify(private.tk_fb_readers(v_svc),
      case v_kind when 'complain' then 'TK ONE: มีเรื่องร้องเรียนใหม่' when 'suggest' then 'TK ONE: มีข้อเสนอแนะใหม่' else 'TK ONE: มีการให้คะแนนบริการ' end,
      case v_svc when 'repair' then 'งานแจ้งซ่อม' when 'svc' then 'งานจองห้องประชุม' when 'veh' then 'งานขอใช้รถ' when 'sec' then 'งานรักษาความปลอดภัย' when 'fives' then 'กิจกรรม 5ส.' else 'TK ONE' end,
      '#/fb?box=in', 'tk-fb'); exception when others then null; end;
  end if;
  return v_id;
end $f$;

-- my finished jobs of the last 14 days that I have not rated / skipped yet (newest first, at most 3)
create function public.tk_fb_pending() returns jsonb language sql stable security definer set search_path = '' as $f$
  select coalesce(jsonb_agg(x order by x ->> 'at' desc), '[]') from (
    select to_jsonb(j) x from (
      select 'repair' svc, r.id ref_id, r.doc_no || ' · ' || coalesce(r.item, '') label, coalesce(r.done_at, r.updated_at) at from public.repair_requests r
        where r.requester_id = auth.uid() and r.status = 'completed' and coalesce(r.done_at, r.updated_at) > now() - interval '14 days'
      union all
      select 'svc', b.id, b.doc_no || ' · ' || b.title, b.ends_at from public.svc_bookings b
        where b.requester_id = auth.uid() and b.status in ('approved', 'in_preparation', 'ready', 'done') and b.ends_at < now() and b.ends_at > now() - interval '14 days'
      union all
      select 'veh', v.id, v.doc_no || ' · ' || coalesce(v.destination, ''), coalesce(v.returned_at, v.ends_at) from public.veh_requests v
        where v.requester_id = auth.uid() and (v.status in ('returned', 'done') or (v.status = 'approved' and v.ends_at < now())) and coalesce(v.returned_at, v.ends_at) > now() - interval '14 days'
    ) j where coalesce(private.is_staff(), false)
      and not exists (select 1 from public.tk_feedback f where f.by_user = auth.uid() and f.svc = j.svc and f.ref_id = j.ref_id)
    order by j.at desc limit 3) y $f$;

-- my own feedback + the feedback I read for my services (names hidden when the sender asked; the sender's id is never given)
create function public.tk_fb_list() returns jsonb language plpgsql stable security definer set search_path = '' as $f$
declare v_box text[];
begin
  if not coalesce(private.is_staff(), false) then return jsonb_build_object('mine', '[]'::jsonb, 'inbox', '[]'::jsonb, 'reader_of', '[]'::jsonb); end if;
  select coalesce(array_agg(s), '{}') into v_box from unnest(array['repair', 'svc', 'veh', 'sec', 'fives', 'other']) s where private.tk_fb_reader(s);
  return jsonb_build_object('reader_of', to_jsonb(v_box),
    'mine', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'svc', f.svc, 'kind', f.kind, 'ref_label', f.ref_label, 'rating', f.rating, 'message', f.message,
        'anonymous', f.anonymous, 'status', f.status, 'answer', f.answer, 'answer_name', f.answer_name, 'answer_at', f.answer_at, 'created_at', f.created_at) order by f.created_at desc)
      from (select * from public.tk_feedback f where f.by_user = auth.uid() and f.kind <> 'skip' order by f.created_at desc limit 100) f), '[]'),
    'inbox', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'svc', f.svc, 'kind', f.kind, 'ref_label', f.ref_label, 'rating', f.rating, 'message', f.message,
        'by_name', case when f.anonymous then null else f.by_name end, 'anonymous', f.anonymous, 'status', f.status, 'answer', f.answer, 'answer_name', f.answer_name,
        'answer_at', f.answer_at, 'created_at', f.created_at) order by f.created_at desc)
      from (select * from public.tk_feedback f where f.svc = any (v_box) and f.kind <> 'skip' order by f.created_at desc limit 300) f), '[]'));
end $f$;

-- answer / close (reader of that service only); the sender gets a notice
create function public.tk_fb_answer(p_id uuid, p_answer text, p_close boolean default false) returns text language plpgsql security definer set search_path = '' as $f$
declare x public.tk_feedback; v_ans text := nullif(btrim(coalesce(p_answer, '')), '');
begin
  select * into x from public.tk_feedback f where f.id = p_id for update;
  if not found or x.kind = 'skip' then raise exception 'ไม่พบความเห็นนี้'; end if;
  if not private.tk_fb_reader(x.svc) then raise exception 'ตอบได้เฉพาะผู้ดูแลงานนี้' using errcode = '42501'; end if;
  if v_ans is null and not coalesce(p_close, false) then raise exception 'พิมพ์คำตอบ'; end if;
  if char_length(coalesce(v_ans, '')) > 2000 then raise exception 'คำตอบยาวเกิน 2,000 ตัวอักษร'; end if;
  update public.tk_feedback f set answer = coalesce(left(v_ans, 2000), f.answer),
    answer_by = case when v_ans is not null then auth.uid() else f.answer_by end,
    answer_name = case when v_ans is not null then (select left(pr.name, 200) from public.profiles pr where pr.id = auth.uid()) else f.answer_name end,
    answer_at = case when v_ans is not null then now() else f.answer_at end,
    status = case when coalesce(p_close, false) then 'closed' else 'answered' end
    where f.id = p_id;
  if v_ans is not null then
    begin perform private.push_notify(array[x.by_user], 'TK ONE: มีคำตอบความเห็นของคุณ', coalesce(x.ref_label, 'ความเห็น / ข้อเสนอแนะ'), '#/fb', 'tk-fb-answer'); exception when others then null; end;
  end if;
  return case when coalesce(p_close, false) then 'closed' else 'answered' end;
end $f$;

revoke all on function public.tk_fb_send(jsonb), public.tk_fb_pending(), public.tk_fb_list(), public.tk_fb_answer(uuid, text, boolean) from public, anon;
grant execute on function public.tk_fb_send(jsonb), public.tk_fb_pending(), public.tk_fb_list(), public.tk_fb_answer(uuid, text, boolean) to authenticated;
