-- rollback of tk_news_posters: back to the role 'news'
do $do$
declare r record; v_new text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('public', 'private') and p.prokind = 'f'
              and p.proname in ('tk_news_edit_ok', 'tk_news_folder_ok', 'tk_news_list', 'tk_news_save') loop
    v_new := replace(pg_get_functiondef(r.oid), $a$private.tk_news_poster()$a$, $b$private.repair_has('news')$b$);
    v_new := replace(v_new, 'ลงประกาศได้เฉพาะผู้ดูแลระบบ รองผู้อำนวยการ หัวหน้างาน และผู้อนุมัติ', 'เฉพาะผู้ลงประกาศ (ผู้ดูแลตั้งได้ที่ ผู้ใช้และสิทธิ์)');
    execute v_new;
  end loop;
end $do$;
drop function if exists public.tk_news_me();
drop function if exists private.tk_news_poster();
