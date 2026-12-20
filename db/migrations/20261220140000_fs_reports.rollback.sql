-- Undo of fs_reports (no data is touched).
drop function if exists public.fs_report(text, jsonb), private.fs_rep_people(uuid[], boolean), private.fs_rep_places(text, text, uuid[], date, date);
