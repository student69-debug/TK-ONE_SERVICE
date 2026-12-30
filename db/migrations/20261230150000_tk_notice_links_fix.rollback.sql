-- Rollback: put the old links back (they go to the THK-Academic inbox — only for undoing this file).
do $$
declare f text; v_src text;
begin
  select pg_get_functiondef('private.svc_after_hours_push()'::regprocedure) into v_src;
  execute replace(v_src, '''#/repair/cal?m=''', '''#/cal?m=''');
  foreach f in array array['public.tk_pr_save(jsonb)', 'public.tk_pr_action(uuid,text,jsonb)'] loop
    select pg_get_functiondef(to_regprocedure(f)) into v_src;
    execute replace(v_src, '''#/repair/news/pr', '''#/news/pr');
  end loop;
end $$;
