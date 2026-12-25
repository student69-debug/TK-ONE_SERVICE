-- Rollback of 20261225140000_fs_copy_people_once: back to one lookup per report.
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
do $$
declare v_old text := pg_get_functiondef('public.fs_submit(jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old, $a$ v_ins uuid[] := '{}';$a$, '');
  v_new := replace(v_new, $a$v_ins := array_append(v_ins, v_id);$a$, $a$perform private.fs_copy_people(v_id);$a$);
  v_new := replace(v_new, $a$if v_ins <> '{}' then perform private.fs_copy_people_many(v_ins); end if;
$a$, '');
  execute v_new;
end $$;
drop function if exists private.fs_copy_people_many(uuid[]);
