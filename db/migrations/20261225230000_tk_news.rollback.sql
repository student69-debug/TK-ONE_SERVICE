-- undo 20261225230000_tk_news (announcements). Run only if nothing important was posted: it drops the announcement tables.
drop policy if exists "tk news files read" on storage.objects;
drop policy if exists "tk news files upload" on storage.objects;
drop policy if exists "tk news files delete" on storage.objects;
drop function if exists public.tk_news_list(boolean), public.tk_news_unread(), public.tk_news_save(jsonb), public.tk_news_publish(uuid, boolean),
  public.tk_news_hide(uuid), public.tk_news_delete(uuid), public.tk_news_read(uuid), public.tk_survey_answer(uuid, jsonb), public.tk_survey_results(uuid),
  private.tk_news_people(), private.tk_news_edit_ok(uuid), private.tk_news_folder_ok(text);
drop table if exists private.tk_survey_done, private.tk_news_reads, public.tk_survey_answers, public.tk_news;
-- the bucket (delete its files in the dashboard first), the switches news / saraban and the roles news / clerk / director are left in place
