-- Rollback of nt_viewers_student_switch: old bodies of nt_student_id / tk_status / nt_settings / nt_me, drop the new objects.
do $$ declare v_src text; begin
  select pg_get_functiondef('private.nt_student_id()'::regprocedure) into v_src;
  execute replace(v_src, 'and private.nt_students_on()', 'and private.nt_switch()');
  select pg_get_functiondef('public.tk_status()'::regprocedure) into v_src;
  execute replace(v_src, ' ''nt_students'', s.nutrition and coalesce((select c.students_report from private.nt_config c where c.id = 1), true),', '');
  select pg_get_functiondef('public.nt_settings()'::regprocedure) into v_src;
  execute regexp_replace(v_src, '''config'', \(select jsonb_build_object.*?where c\.id = 1\),\s*', '');
end $$;
create or replace function public.nt_me() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_staff boolean := private.nt_staff(); v_week date := private.nt_week();
begin
  if auth.uid() is null then raise exception 'กรุณาเข้าสู่ระบบ' using errcode = '42501'; end if;
  return jsonb_build_object('on', private.nt_switch(), 'admin', private.repair_has('admin'), 'role', private.nt_role(),
    'staff', v_staff, 'head', private.nt_head(), 'student', private.nt_student_id() is not null, 'week', v_week,
    'open_reports', case when v_staff then (select count(*) from public.nt_reports r where r.status <> 'done') end,
    'unchecked', case when v_staff then (select count(*) from public.nt_shops s where s.active
       and not exists (select 1 from public.nt_checks c where c.shop_id = s.id and c.week = v_week)) end);
end $$;
drop function if exists public.nt_config_save(jsonb);
drop function if exists public.nt_overview(date);
drop function if exists private.nt_viewer();
drop function if exists private.nt_students_on();
drop table if exists private.nt_config;
