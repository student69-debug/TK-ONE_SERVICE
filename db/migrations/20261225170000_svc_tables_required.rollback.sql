-- Rollback of 20261225170000_svc_tables_required: svc_save without the layout parameter and the required rule.
do $$
declare v_old text := pg_get_functiondef('public.svc_save(jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old, $a$ v_lay text := nullif(btrim(coalesce(p ->> 'layout_file', '')), '');$a$, '');
  v_new := regexp_replace(v_new, E'  if v_lay is not null then.*?  v_from := x\\.status;', E'  select * into x from public.svc_bookings where id = v_id;\n  v_from := x.status;');
  execute v_new;
end $$;
