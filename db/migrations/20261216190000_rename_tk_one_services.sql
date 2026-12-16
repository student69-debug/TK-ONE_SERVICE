-- owner, 16 Dec 2026: rename "TK-ONE SERVICE" -> "TK ONE SERVICES" everywhere except the repo / URL (TK-ONE_SERVICE).
-- Rewrites the admin-only error messages of 6 functions in place (definer + search_path '' kept by pg_get_functiondef) and 6 help answers.
do $$
declare r record; v_def text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public','private') and p.prokind = 'f'
             and p.proname in ('svc_admin_room','svc_admin_rules','tk_set_status','svc_admin_equipment','svc_admin_roles','tk_audit')
  loop
    v_def := pg_get_functiondef(r.oid);
    v_def := regexp_replace(v_def, 'TK-ONE SERVICE(?!S)', 'TK ONE SERVICES', 'g');
    v_def := regexp_replace(v_def, 'TK-ONE(?!_)', 'TK ONE SERVICES', 'g');
    execute v_def;
  end loop;
end $$;

update public.help_faq
   set question = regexp_replace(regexp_replace(question, 'TK-ONE SERVICE(?!S)', 'TK ONE SERVICES', 'g'), 'TK-ONE(?![_ ]SERVICES)(?!_)', 'TK ONE SERVICES', 'g'),
       answer   = regexp_replace(regexp_replace(answer,   'TK-ONE SERVICE(?!S)', 'TK ONE SERVICES', 'g'), 'TK-ONE(?![_ ]SERVICES)(?!_)', 'TK ONE SERVICES', 'g'),
       keywords = array_cat(keywords, array['tk one services','tk one'])
 where id in (423,424,425,426,427,428)
   and question || answer ~ 'TK-ONE';
