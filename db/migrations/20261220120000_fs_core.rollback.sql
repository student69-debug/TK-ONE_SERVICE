-- Undo of fs_core. DELETES every 5S record: take a backup first. Run the rollbacks of fs_reports and fs_inspect before this one.
do $p$ declare v_def text; begin
  v_def := pg_get_functiondef('public.tk_status()'::regprocedure); execute replace(v_def, ' ''fives'', s.fives,', '');
  v_def := pg_get_functiondef('public.tk_set_status(jsonb)'::regprocedure); execute replace(v_def, ' fives = coalesce((p ->> ''fives'')::boolean, fives),', '');
  v_def := pg_get_functiondef('private.tk_admin_audit()'::regprocedure);
  execute replace(v_def, '|| '' · 5ส. '' || case when coalesce((v_row ->> ''fives'')::boolean, false) then ''เปิด'' else ''ปิด'' end ', '');
  v_def := pg_get_functiondef('public.tk_audit(date,date,text,text,integer)'::regprocedure); execute replace(v_def, '''sec'', ''fives'')', '''sec'')');
end $p$;
alter table private.tk_switch drop column if exists fives;
do $r$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.proname like 'fs\_%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) loop execute format('drop function %s', f.sig); end loop;
end $r$;
drop table if exists public.fs_team, public.fs_last_teachers, public.fs_keepers, public.fs_places, public.fs_terms, public.fs_settings;
