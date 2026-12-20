-- Undo of fs_inspect. DELETES every 5S result: take a backup first. Run the rollback of fs_reports before this one.
-- The bucket fives-files and its photos stay (storage cannot be emptied from SQL); without the policies nobody can open them.
drop policy if exists "fives files upload" on storage.objects;
drop policy if exists "fives files read" on storage.objects;
drop function if exists public.fs_mine(uuid), public.fs_feed(text, text, date, date, int), public.fs_edit(uuid, int, jsonb, text), public.fs_review(uuid[], text, text), public.fs_one(uuid), public.fs_todo(),
  public.fs_pending(), public.fs_submit(jsonb), public.fs_board(text, text, date);
drop function if exists private.fs_report_json(public.fs_reports, boolean), private.fs_photo_ok(text), private.fs_upload_ok(text), private.fs_sees(), private.fs_tell_wait(uuid, text, text, date), private.fs_tell_result(uuid[]),
  private.fs_copy_people(uuid), private.fs_check(public.fs_places, date, jsonb, text, text, text, text[]), private.fs_place_th(text, text), private.fs_day_th(date), private.fs_issue_th(text[]), private.fs_actor();
drop table if exists public.fs_report_people, public.fs_reports;
drop function if exists private.fs_gate();
