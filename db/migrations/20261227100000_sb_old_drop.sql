-- Remove the old งานสารบรรณ (phase 1 memo flow + phase 2 in / out letters, 25 Dec 2026).
-- Owner, 27 Dec 2026: "ลบของเขาหมดเลย ไม่เอา" — replaced by the central number register (20261227110000_sb_register).
-- Checked before: 1 unnumbered memo draft, 0 files in bucket sb-files. The bucket itself is kept (reused).
-- Undo = re-run 20261225250000_sb_memo, 20261225260000_sb_drive_copy, 20261225270000_sb_in_out, 20261225280000_sb_in_out_names.

drop policy if exists "sb files read" on storage.objects;
drop policy if exists "sb files upload" on storage.objects;
drop policy if exists "sb files delete" on storage.objects;
drop policy if exists "sb memo pdf replace" on storage.objects;

drop table if exists public.sb_doc_people;
drop table if exists public.sb_docs;
drop table if exists public.sb_units;
drop table if exists private.sb_counters;
drop table if exists private.sb_settings;

drop function if exists public.sb_io_action(uuid, text, jsonb);
drop function if exists public.sb_io_save(jsonb);
drop function if exists public.sb_me();
drop function if exists public.sb_memo_action(uuid, text, jsonb);
drop function if exists public.sb_memo_delete(uuid);
drop function if exists public.sb_memo_save(jsonb);
drop function if exists public.sb_settings_set(text);
drop function if exists public.sb_staff();
drop function if exists public.sb_unit_delete(uuid);
drop function if exists public.sb_unit_save(jsonb);
drop function if exists private.sb_desk();
drop function if exists private.sb_log(jsonb, text, text);
drop function if exists private.sb_my_docs();
drop function if exists private.sb_name(uuid);
drop function if exists private.sb_office();
drop function if exists private.sb_open();
drop function if exists private.sb_people(text);
drop function if exists private.sb_role(text);
drop function if exists private.sb_sign_ok(uuid, text, text);
drop function if exists private.sb_upload_ok(text);


-- the sb-files Drive branch read sb_docs: make it return nothing until the new register defines it
do $do$
declare d text; i int; j int; v_new text;
begin
  d := pg_get_functiondef('public.drive_sync_target(text,text)'::regprocedure);
  i := strpos(d, E'  elsif p_bucket = ''sb-files'' then');
  if i = 0 then raise exception 'sb-files branch not found in drive_sync_target'; end if;
  j := strpos(substr(d, i), E'\n  end if;\nend $function$');
  if j = 0 then raise exception 'end of drive_sync_target not found'; end if;
  v_new := substr(d, 1, i - 1) || E'  elsif p_bucket = ''sb-files'' then\n    return;' || substr(d, i + j - 1);
  execute v_new;
end $do$;
