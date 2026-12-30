drop function if exists public.tk_pr_save(jsonb), public.tk_pr_action(uuid, text, jsonb), public.tk_pr_me();
drop policy if exists "tk pr upload" on storage.objects; drop policy if exists "tk pr read" on storage.objects;
drop table if exists public.tk_pr_requests;
drop function if exists private.pr_upload_ok(text), private.pr_people(), private.pr_staff();
delete from public.repair_roles where role in ('pr_head', 'pr_team');
alter table public.repair_roles drop constraint repair_roles_role_check;
alter table public.repair_roles add constraint repair_roles_role_check check (role = any (array['approver', 'technician', 'admin', 'storekeeper', 'bhead', 'news', 'clerk', 'director', 'calendar']));
-- repair_set_roles: remove 'pr_head', 'pr_team' from its two lists by hand; the bucket tk-pr stays (files cannot be deleted from SQL)
