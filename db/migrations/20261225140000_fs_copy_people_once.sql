-- 5S (owner, 25 Dec 2026: "ทำข้อหาครูคาบสุดท้ายครั้งเดียวต่อการส่งเลย"):
-- fs_submit looked up the last-period teacher once per room (fs_copy_people → fs_tt_last per report).
-- Now every new report of one send is stamped in ONE statement with ONE fs_tt_last call for all its rooms.
-- Same rows as before (checked by md5 in a rolled-back run).

create or replace function private.fs_copy_people_many(p_reports uuid[])
returns void language sql security definer set search_path = '' as $function$
with rs as materialized (
  select r.id, r.place_id, extract(isodow from r.day)::int dow from public.fs_reports r where r.id = any (p_reports)),
lt as materialized (
  select * from private.fs_tt_last(array(select distinct rs.place_id from rs)))
insert into public.fs_report_people (report_id, as_role, user_id, name)
select rs.id, case pl.kind when 'area' then 'advisor' else 'keeper' end, (array_agg(k.user_id) filter (where k.user_id is not null))[1], k.name
  from rs join public.fs_places pl on pl.id = rs.place_id join public.fs_keepers k on k.place_id = rs.place_id group by rs.id, pl.kind, k.name
union all
select rs.id, 'last', (array_agg(l.user_id) filter (where l.user_id is not null))[1], l.name
  from rs join lt l on l.place_id = rs.place_id and l.dow = rs.dow group by rs.id, l.name
on conflict do nothing $function$;
revoke all on function private.fs_copy_people_many(uuid[]) from public, anon, authenticated;

-- the single-report form stays (same result) and uses the set version
create or replace function private.fs_copy_people(p_report uuid)
returns void language sql security definer set search_path = '' as $function$
select private.fs_copy_people_many(array[p_report]) $function$;
revoke all on function private.fs_copy_people(uuid) from public, anon, authenticated;

do $$
declare v_old text := pg_get_functiondef('public.fs_submit(jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old, $a$v_name text := private.fs_actor(); v_st text;$a$, $a$v_name text := private.fs_actor(); v_st text; v_ins uuid[] := '{}';$a$);
  v_new := replace(v_new, $a$perform private.fs_copy_people(v_id);$a$, $a$v_ins := array_append(v_ins, v_id);$a$);
  v_new := replace(v_new, $a$end loop;
if v_head then perform private.fs_tell_result(v_new);$a$, $a$end loop;
if v_ins <> '{}' then perform private.fs_copy_people_many(v_ins); end if;
if v_head then perform private.fs_tell_result(v_new);$a$);
  if (length(v_new) - length(v_old)) < 60 or position('fs_copy_people_many(v_ins)' in v_new) = 0 or position('v_ins uuid[]' in v_new) = 0 or position('private.fs_copy_people(v_id)' in v_new) > 0 then
    raise exception 'fs_submit: pattern not found'; end if;
  execute v_new;
end $$;
