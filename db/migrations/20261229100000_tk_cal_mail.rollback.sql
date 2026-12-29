-- Undo 20261229100000_tk_cal_mail.sql. Removes the calendar + mailroom tables WITH THEIR DATA (back them up first if anything was entered).
-- Files in the tk-mail bucket must be removed from the Storage page first (SQL cannot delete storage files); the bucket row is dropped only when empty.
select cron.unschedule('tk-mail-remind') where exists (select 1 from cron.job where jobname = 'tk-mail-remind');
drop policy if exists "tk mail upload" on storage.objects;
drop policy if exists "tk mail read" on storage.objects;
delete from storage.buckets b where b.id = 'tk-mail' and not exists (select 1 from storage.objects o where o.bucket_id = 'tk-mail');

drop function if exists public.tk_cal(date, date), public.tk_event_save(jsonb), public.tk_event_delete(uuid), public.tk_event_import(jsonb),
  public.tk_mail_me(), public.tk_mail_list(text), public.tk_mail_people(text), public.tk_mail_save(jsonb), public.tk_mail_action(uuid, text, jsonb),
  private.tk_mail_remind(), private.cal_check(jsonb), private.mail_row(public.tk_mail), private.mail_upload_ok(text), private.mail_file_ok(text),
  private.mail_active_staff(uuid), private.mail_loggers(), private.tk_svc_log(text, text, text), private.tk_name(),
  private.mail_staff(), private.mail_logger(), private.mail_on(), private.cal_editor(), private.cal_on();
drop table if exists public.tk_mail, public.tk_events;

-- shared functions back as they were (checked replace)
do $$
declare v_old text; v_new text;
begin
  v_old := pg_get_functiondef('public.tk_status()'::regprocedure);
  v_new := replace(v_old, '''nutrition'', s.nutrition, ''cal'', s.cal, ''mail'', s.mail,', '''nutrition'', s.nutrition,');
  if v_new = v_old then raise exception 'tk_status: anchor not found'; end if;
  execute v_new;

  v_old := pg_get_functiondef('public.tk_set_status(jsonb)'::regprocedure);
  v_new := replace(v_old, ' cal = coalesce((p ->> ''cal'')::boolean, cal), mail = coalesce((p ->> ''mail'')::boolean, mail),', '');
  if v_new = v_old then raise exception 'tk_set_status: anchor not found'; end if;
  execute v_new;

  v_old := pg_get_functiondef('public.tk_audit(date,date,text,text,integer)'::regprocedure);
  v_new := replace(v_old, '''fives'', ''nutrition'', ''cal'', ''mail'')', '''fives'', ''nutrition'')');
  if v_new = v_old then raise exception 'tk_audit: anchor not found'; end if;
  execute v_new;

  v_old := pg_get_functiondef('public.repair_set_roles(uuid,text[])'::regprocedure);
  v_new := replace(replace(v_old, '''clerk'', ''director'', ''calendar'')) then', '''clerk'', ''director'')) then'),
    ' when ''calendar'' then ''ผู้จัดทำปฏิทินโรงเรียน''', '');
  if v_new = v_old then raise exception 'repair_set_roles: anchor not found'; end if;
  execute v_new;
end $$;

-- the role is removed only if nobody holds it any more
do $$ begin
  if exists (select 1 from public.repair_roles where role = 'calendar') then
    raise exception 'ยังมีผู้ถือบทบาท calendar อยู่ ลบสิทธิ์ก่อนแล้วจึงย้อนกลับ';
  end if;
  alter table public.repair_roles drop constraint repair_roles_role_check;
  alter table public.repair_roles add constraint repair_roles_role_check
    check (role = any (array['approver', 'technician', 'admin', 'storekeeper', 'bhead', 'news', 'clerk', 'director']));
end $$;

alter table private.tk_switch drop column if exists cal, drop column if exists mail;
