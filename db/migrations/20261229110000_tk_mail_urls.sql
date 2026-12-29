-- Notice links of the mailroom go through '#/repair/…' like every TK ONE notice (sw.js / noticeHref map them to this site; '#/mail' would open Student Life).
do $$
declare f text; v_old text; v_new text;
begin
  foreach f in array array['public.tk_mail_save(jsonb)', 'public.tk_mail_action(uuid,text,jsonb)', 'private.tk_mail_remind()'] loop
    v_old := pg_get_functiondef(f::regprocedure);
    v_new := replace(v_old, '''#/mail', '''#/repair/mail');
    if v_new = v_old then raise exception '% : anchor not found', f; end if;
    execute v_new;
  end loop;
end $$;
