-- functions tk_mail_me / tk_mail_list / mail_file_ok / mail_upload_ok: re-run their definitions from 20261229100000_tk_cal_mail.sql
select cron.unschedule('tk-mail-cleanup');
drop policy if exists "tk mail purge delete" on storage.objects;
drop function if exists public.tk_mail_round_save(jsonb), public.tk_mail_rounds(), public.tk_mail_round_delete(uuid), public.tk_mail_expect_save(jsonb),
  public.tk_mail_expect_action(uuid, text), public.tk_mail_expect_list(), public.tk_mail_purge_take(), public.tk_mail_purge_done(text[]),
  private.tk_mail_cleanup(), private.mail_purge_ok(text), private.mail_all_staff(), private.mail_name();
drop table if exists public.tk_mail_rounds, public.tk_mail_expect, private.tk_mail_purge;
