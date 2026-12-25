-- Rollback of 20261225270000_sb_in_out (letters in / out). Run only while no letter exists (in / out rows are deleted).
delete from public.sb_docs where kind in ('in', 'out');
drop function if exists public.sb_io_save(jsonb);
drop function if exists public.sb_io_action(uuid, text, jsonb);
drop policy if exists "sb docs read" on public.sb_docs;
create policy "sb docs read" on public.sb_docs for select to authenticated using (
  (select private.is_staff()) and (
    owner_id = (select auth.uid()) or head_id = (select auth.uid()) or deputy_id = (select auth.uid()) or (select private.sb_office())));
drop table if exists public.sb_doc_people;
drop function if exists private.sb_my_docs();
drop function if exists private.sb_desk();
alter table public.sb_docs drop constraint if exists sb_docs_status_check;
alter table public.sb_docs add constraint sb_docs_status_check check (status in ('draft', 'head', 'deputy', 'clerk', 'director', 'done', 'cancelled'));
-- columns secret / from_org / ext_no / ext_date / recv_at / send_method / sent_on / send_note / done_at are left (empty, harmless).
-- sb_me, sb_upload_ok, the memo-only guards and the Drive branch: re-run 20261225260000_sb_drive_copy.sql's sb_upload_ok part
-- and 20261225250000_sb_memo.sql's sb_me if a full undo is wanted; the memo-only guards are safe to keep.
-- (names, 20261225280000_sb_in_out_names) drop function if exists public.sb_staff();  -- the column goes with the table above
drop function if exists public.sb_staff();
