-- TK ONE ประกาศ / ข่าวสาร: who may post (owner, 25 Dec 2026: "ให้เฉพาะสิทธิ์ ผู้ดูแลระบบ รองผอ. หัวหน้างาน ผู้อนุมัติ สามารถลงประกาศได้")
-- = TK admin (repair_roles admin via repair_has('admin'); Student Life admins are not TK admins) · repair role approver · the deputy director and the work heads listed in public.tk_org
--   (kind deputy / work_head, matched to the account by name with private.repair_name_key: titles, "(…)" and spaces ignored).
-- The role 'news' no longer gives the right (nobody had it). Patches the four functions in place; adds tk_news_me() = {unread, can_post} in one call.
create or replace function private.tk_news_poster() returns boolean language sql stable security definer set search_path = '' as $f$
  select coalesce(private.is_staff(), false) and (
    coalesce(private.repair_has('admin'), false)
    or exists (select 1 from public.repair_roles r where r.user_id = auth.uid() and r.role = 'approver')
    or exists (select 1 from public.tk_org o join public.profiles p on p.id = auth.uid()
                where o.kind in ('deputy', 'work_head')
                  and private.repair_name_key(o.name) <> ''
                  and private.repair_name_key(o.name) = private.repair_name_key(coalesce(nullif(p.name, ''), p.email)))) $f$;
revoke all on function private.tk_news_poster() from public, anon;
grant execute on function private.tk_news_poster() to authenticated;

do $do$
declare r record; v_old text; v_new text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('public', 'private') and p.prokind = 'f'
              and p.proname in ('tk_news_edit_ok', 'tk_news_folder_ok', 'tk_news_list', 'tk_news_save') loop
    v_old := pg_get_functiondef(r.oid);
    v_new := replace(v_old, $a$private.repair_has('news')$a$, $b$private.tk_news_poster()$b$);
    v_new := replace(v_new, 'เฉพาะผู้ลงประกาศ (ผู้ดูแลตั้งได้ที่ ผู้ใช้และสิทธิ์)', 'ลงประกาศได้เฉพาะผู้ดูแลระบบ รองผู้อำนวยการ หัวหน้างาน และผู้อนุมัติ');
    if v_new = v_old then raise exception 'tk_news_posters: nothing to patch in %', r.oid::regprocedure; end if;
    execute v_new;
  end loop;
end $do$;

create or replace function public.tk_news_me() returns jsonb language sql stable security definer set search_path = '' as $f$
  select jsonb_build_object('unread', coalesce(public.tk_news_unread(), 0), 'can_post', private.tk_news_poster()) $f$;
revoke all on function public.tk_news_me() from public, anon;
grant execute on function public.tk_news_me() to authenticated;
