-- Rollback of 20261227110000_sb_register. Removes the register and every entry in it (files in bucket sb-files stay: remove them in the dashboard).
do $do$
declare d text;
begin
  d := pg_get_functiondef('private.push_notify(uuid[],text,text,text,text)'::regprocedure);
  execute replace(d, E'v_acad boolean := coalesce(p_tag, '''') like ''acad-%'' or coalesce(p_url, '''') ~ ', E'v_acad boolean := coalesce(p_url, '''') ~ ');
  d := pg_get_functiondef('public.drive_sync_target(text,text)'::regprocedure);
  if strpos(d, E'  elsif p_bucket = ''sb-files'' then\n    select x.reg') > 0 then
    execute substr(d, 1, strpos(d, E'  elsif p_bucket = ''sb-files'' then') - 1)
      || E'  elsif p_bucket = ''sb-files'' then\n    return;\n  end if;\nend $function$\n';
  end if;
end $do$;
drop policy if exists "sb files upload" on storage.objects;
drop policy if exists "sb files read" on storage.objects;
drop function if exists public.sb_me(), public.sb_save(jsonb), public.sb_withdraw(uuid), public.sb_clerk(uuid, text, jsonb), public.sb_direct(jsonb),
  public.sb_people_list(), public.sb_people_set(uuid, text, text, boolean), public.sb_settings_set(jsonb), public.sb_staff();
drop table if exists public.sb_history, public.sb_routes, public.sb_people, public.sb_settings, public.sb_entries;
drop function if exists private.sb_give_number(uuid, int, int), private.sb_upload_ok(text), private.sb_has(text[], text), private.sb_clerk(), private.sb_main(),
  private.sb_admin(), private.sb_my_depts(text[]), private.sb_routed_ids(), private.sb_year(), private.sb_reg_th(text),
  private.sb_fmt(text, boolean, int, int, int, int), private.sb_lock(text, int), private.sb_next(text, int), private.sb_name(),
  private.sb_hist(uuid, text, jsonb), private.sb_notify(uuid[], text, text, text, uuid), private.sb_dept_site(text), private.sb_clerks(),
  private.sb_files_ok(uuid, text[], text[]);
