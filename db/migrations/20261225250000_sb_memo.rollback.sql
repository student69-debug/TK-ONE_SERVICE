-- rollback of sb_memo (TK ONE งานสารบรรณ phase 1). Removes memos and units; files in bucket sb-files must be removed from the dashboard first (SQL cannot delete storage).
drop policy if exists "sb files read" on storage.objects;
drop policy if exists "sb files upload" on storage.objects;
drop policy if exists "sb files delete" on storage.objects;
drop function if exists public.sb_me(), public.sb_unit_save(jsonb), public.sb_unit_delete(uuid), public.sb_settings_set(text),
  public.sb_memo_save(jsonb), public.sb_memo_action(uuid, text, jsonb), public.sb_memo_delete(uuid);
drop function if exists private.sb_upload_ok(text), private.sb_sign_ok(uuid, text, text), private.sb_log(jsonb, text, text), private.sb_people(text),
  private.sb_name(uuid), private.sb_open(), private.sb_role(text), private.sb_office();
drop table if exists public.sb_docs;
drop table if exists public.sb_units;
drop table if exists private.sb_counters;
drop table if exists private.sb_settings;
