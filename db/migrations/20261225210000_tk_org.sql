-- TK ONE: the names printed / offered on the repair form move out of the public code (owner, 25 Dec 2026: "ย้ายรายชื่อไปฐานข้อมูล").
-- building_head = choices of "หัวหน้าอาคาร / งาน" (text as on order 621/2569, matched to accounts by name)
-- work_head     = the work head per repair type (code AIR | ELEC | PLUMB | PLACE), printed under "รายงานผล"
-- deputy        = the deputy director printed on the form
-- Data (the names) is loaded by a separate file kept OUT of the public repo (THK-Repair/db/ready/…_tk_org_data.sql).
create table if not exists public.tk_org (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('building_head', 'work_head', 'deputy')),
  code text check (code is null or code in ('AIR', 'ELEC', 'PLUMB', 'PLACE')),
  name text not null check (char_length(btrim(name)) between 2 and 200),
  title text check (title is null or char_length(title) <= 200),
  sort int not null default 0,
  updated_at timestamptz not null default now()
);
create unique index if not exists tk_org_kind_name on public.tk_org (kind, coalesce(code, ''), name);
alter table public.tk_org enable row level security;
revoke all on public.tk_org from public, anon, authenticated;
grant select on public.tk_org to authenticated;
drop policy if exists "staff read tk org" on public.tk_org;
create policy "staff read tk org" on public.tk_org for select to authenticated using ((select private.is_staff()));
drop trigger if exists zz_readonly_guard on public.tk_org;
create trigger zz_readonly_guard before insert or update or delete on public.tk_org for each statement execute function private.readonly_guard();

-- replace one list (TK admin only): p_items = [{name, title?, code?}] in display order
create or replace function public.tk_org_set(p_kind text, p_items jsonb) returns int
language plpgsql security definer set search_path = '' as $f$
declare v_n int;
begin
  if not coalesce(private.repair_has('admin'), false) then raise exception 'เฉพาะผู้ดูแลระบบ TK ONE' using errcode = '42501'; end if;
  if p_kind not in ('building_head', 'work_head', 'deputy') then raise exception 'ประเภทรายชื่อไม่ถูกต้อง'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) > 60 then raise exception 'รายชื่อไม่ถูกต้อง (ไม่เกิน 60)'; end if;
  if p_kind = 'deputy' and jsonb_array_length(p_items) > 1 then raise exception 'รองผู้อำนวยการใส่ได้ 1 คน'; end if;
  delete from public.tk_org o where o.kind = p_kind;
  insert into public.tk_org (kind, code, name, title, sort)
    select p_kind, nullif(btrim(e.value ->> 'code'), ''), btrim(e.value ->> 'name'), nullif(btrim(e.value ->> 'title'), ''), e.ordinality::int
    from jsonb_array_elements(p_items) with ordinality e
    where coalesce(btrim(e.value ->> 'name'), '') <> '';
  get diagnostics v_n = row_count;
  insert into public.registry_history (student_id, action, detail, by_name)
    values (null, 'รายชื่อแบบฟอร์มแจ้งซ่อม', p_kind || ' · ' || v_n || ' รายการ', (select pr.name from public.profiles pr where pr.id = auth.uid()));
  return v_n;
end $f$;
revoke all on function public.tk_org_set(text, jsonb) from public, anon;
grant execute on function public.tk_org_set(text, jsonb) to authenticated;
