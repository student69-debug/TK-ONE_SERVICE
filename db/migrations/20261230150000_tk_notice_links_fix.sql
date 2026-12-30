-- Notice links of the new after-hours push and of the PR requests (Round 80) started with '#/cal' / '#/news',
-- which private.push_notify routes to THK-Academic's inbox (acad_notices), so our bell never showed them.
-- They now use this site's own form '#/repair/<route>' (like every other TK notice). 0 notices had been sent the wrong way.
do $$
declare f text; v_src text; v_new text;
begin
  -- after-hours security push
  select pg_get_functiondef('private.svc_after_hours_push()'::regprocedure) into v_src;
  v_new := replace(v_src, '''#/cal?m=''', '''#/repair/cal?m=''');
  if v_new = v_src then raise exception 'svc_after_hours_push: link not found'; end if;
  execute v_new;
  -- PR requests
  foreach f in array array['public.tk_pr_save(jsonb)', 'public.tk_pr_action(uuid,text,jsonb)'] loop
    if to_regprocedure(f) is null then raise exception 'missing %', f; end if;
    select pg_get_functiondef(to_regprocedure(f)) into v_src;
    v_new := replace(v_src, '''#/news/pr', '''#/repair/news/pr');
    if v_new = v_src then raise exception '%: link not found', f; end if;
    execute v_new;
  end loop;
end $$;
