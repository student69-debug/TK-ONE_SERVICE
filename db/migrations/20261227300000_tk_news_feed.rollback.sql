-- rollback of 20261227300000_tk_news_feed (the page falls back to tk_news_list + tk_news_me)
drop function if exists public.tk_news_feed();
