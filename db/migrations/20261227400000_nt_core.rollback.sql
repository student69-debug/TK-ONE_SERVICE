-- Rollback of 20261227400000_nt_core (งานโภชนาการและอนามัย). Deletes every nutrition check, report and team row.
-- Storage files in nt-files must be emptied first (Dashboard → Storage, or the Storage API): SQL cannot delete storage objects.
do $$
declare v_old text; v_new text;
begin
  v_old := pg_get_functiondef('public.tk_status()'::regprocedure);
  v_new := replace(v_old, '''saraban'', s.saraban, ''nutrition'', s.nutrition,', '''saraban'', s.saraban,');
  if v_new = v_old then raise exception 'tk_status: anchor not found'; end if;
  execute v_new;
  v_old := pg_get_functiondef('public.tk_set_status(jsonb)'::regprocedure);
  v_new := replace(v_old, ' nutrition = coalesce((p ->> ''nutrition'')::boolean, nutrition),', '');
  if v_new = v_old then raise exception 'tk_set_status: anchor not found'; end if;
  execute v_new;
  v_old := pg_get_functiondef('public.tk_audit(date,date,text,text,integer)'::regprocedure);
  v_new := replace(v_old, '''fives'', ''nutrition'')', '''fives'')');
  if v_new = v_old then raise exception 'tk_audit: anchor not found'; end if;
  execute v_new;
end $$;

drop policy if exists "nt files upload" on storage.objects;
drop policy if exists "nt files read" on storage.objects;
delete from storage.buckets where id = 'nt-files' and not exists (select 1 from storage.objects o where o.bucket_id = 'nt-files');

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p
            where p.proname like 'nt\_%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) loop
    execute format('drop function %s', f.sig);
  end loop;
end $$;

drop table public.nt_reports;
drop table public.nt_checks;
drop table public.nt_team;
drop table public.nt_items;
drop table public.nt_shops;
alter table private.tk_switch drop column nutrition;
