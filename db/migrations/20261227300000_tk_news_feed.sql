-- TK ONE home: the announcement list and "may post" in ONE call (owner, 27 Dec 2026: "หน้าแรกใช้ตัวเลขประกาศจากรายการเลย").
-- tk_news_list / tk_news_me stay unchanged (other sites may call them); the page falls back to them if this is missing.
create or replace function public.tk_news_feed()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not coalesce(private.is_staff(), false) then raise exception 'เฉพาะครูและบุคลากร' using errcode = '42501'; end if;
  return jsonb_build_object('list', public.tk_news_list(false), 'can_post', coalesce(private.tk_news_poster(), false));
end $$;
revoke all on function public.tk_news_feed() from public, anon;
grant execute on function public.tk_news_feed() to authenticated;
