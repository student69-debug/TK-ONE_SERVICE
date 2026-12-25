-- undo 20261225220000_fs_team_notify: take the notify block back out of fs_team_save
do $$
declare v_old text := pg_get_functiondef('public.fs_team_save(uuid,uuid,jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old, ' v_before text; v_after text;', '');
  v_new := regexp_replace(v_new, 'v_before := \(select string_agg[^\n]*\n', '');
  v_new := regexp_replace(v_new, 'if v_role = ''parent'' and exists \(select 1 from public\.fs_terms.*?''fives-team''\);\nend if;\nend if;\n', '', 's');
  if v_new = v_old then raise exception 'nothing to undo'; end if;
  execute v_new;
end $$;
