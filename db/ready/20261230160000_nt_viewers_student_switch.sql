-- งานโภชนาการและอนามัย (owner, 30 Dec 2026): "นักเรียนสามารถร้องเรียนเรื่องได้ ให้ผมสามารถควบคุมปุ่มเหมือน 5ส ได้ /
-- ครูทั่วไปสามารถดูภาพรวมได้ว่าร้านไหนผลการตรวจเป็นอย่างไร / ครูที่เป็นทีมงาน และหัวหน้า ได้สิทธิ์ตรวจ ดูรายงาน ตามที่ตั้งไว้".
-- Two switches like 5ส.'s settings card (head of the team or a TK admin, not an executive):
--   students_report = the student "แจ้งปัญหาร้านอาหาร" button (default on = as before)
--   teachers_view   = ordinary teachers see a read-only overview: shop, score, level, failed items of the week's last check
--                     (no inspector name, no student reports, no photos)
-- The main switch (tk_switch.nutrition) still turns the whole app on / off. Team rights are unchanged.
create table if not exists private.nt_config (
  id int primary key default 1 check (id = 1),
  students_report boolean not null default true,
  teachers_view boolean not null default true,
  by_name text, updated_at timestamptz not null default now());
alter table private.nt_config enable row level security;
revoke all on private.nt_config from public, anon, authenticated;
insert into private.nt_config (id) values (1) on conflict (id) do nothing;

create or replace function private.nt_students_on() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.nt_switch() and coalesce((select c.students_report from private.nt_config c where c.id = 1), true) $$;
revoke all on function private.nt_students_on() from public, anon, authenticated;

-- the team and TK admins, or (switch on + teachers_view) any active staff account
create or replace function private.nt_viewer() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.nt_staff() or (
    private.nt_switch() and coalesce((select c.teachers_view from private.nt_config c where c.id = 1), true)
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.staff_status = 'active'
                  and p.role not in ('parent', 'pending', 'intern', 'security'))), false) $$;
revoke all on function private.nt_viewer() from public, anon, authenticated;

-- students: only while both the main switch and students_report are on
do $$ declare v_src text; v_new text; begin
  select pg_get_functiondef('private.nt_student_id()'::regprocedure) into v_src;
  v_new := replace(v_src, 'and private.nt_switch()', 'and private.nt_students_on()');
  if v_new = v_src then raise exception 'nt_student_id: switch check not found'; end if;
  execute v_new;
  -- tk_status tells the student page whether the report button is on (nt_students), so no extra call is needed
  select pg_get_functiondef('public.tk_status()'::regprocedure) into v_src;
  v_new := replace(v_src, '''nutrition'', s.nutrition,', '''nutrition'', s.nutrition, ''nt_students'', s.nutrition and coalesce((select c.students_report from private.nt_config c where c.id = 1), true),');
  if v_new = v_src then raise exception 'tk_status: nutrition key not found'; end if;
  execute v_new;
  -- the head's settings page shows the two switches
  select pg_get_functiondef('public.nt_settings()'::regprocedure) into v_src;
  v_new := replace(v_src, '''team'', coalesce(', '''config'', (select jsonb_build_object(''students_report'', c.students_report, ''teachers_view'', c.teachers_view, ''by_name'', c.by_name, ''updated_at'', c.updated_at) from private.nt_config c where c.id = 1),
    ''team'', coalesce(');
  if v_new = v_src then raise exception 'nt_settings: team key not found'; end if;
  execute v_new;
end $$;

create or replace function public.nt_me() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_staff boolean := private.nt_staff(); v_week date := private.nt_week();
begin
  if auth.uid() is null then raise exception 'กรุณาเข้าสู่ระบบ' using errcode = '42501'; end if;
  return jsonb_build_object('on', private.nt_switch(), 'admin', private.repair_has('admin'), 'role', private.nt_role(),
    'staff', v_staff, 'head', private.nt_head(), 'viewer', private.nt_viewer(), 'student', private.nt_student_id() is not null, 'week', v_week,
    'students_report', coalesce((select c.students_report from private.nt_config c where c.id = 1), true),
    'teachers_view', coalesce((select c.teachers_view from private.nt_config c where c.id = 1), true),
    'open_reports', case when v_staff then (select count(*) from public.nt_reports r where r.status <> 'done') end,
    'unchecked', case when v_staff then (select count(*) from public.nt_shops s where s.active
       and not exists (select 1 from public.nt_checks c where c.shop_id = s.id and c.week = v_week)) end);
end $$;
revoke all on function public.nt_me() from public, anon;
grant execute on function public.nt_me() to authenticated;

-- read-only overview for ordinary teachers: no inspector name, no student reports, no photos, no answers / notes
create or replace function public.nt_overview(p_week date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_week date := private.nt_week(p_week);
begin
  if not private.nt_viewer() then raise exception 'ยังไม่เปิดให้ครูดูภาพรวมร้านอาหาร' using errcode = '42501'; end if;
  return jsonb_build_object('week', v_week,
    'shops', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind, 'zone', s.zone,
        'last', (select jsonb_build_object('at', c.at, 'score', c.score, 'level', c.level,
                   'fails', coalesce((select jsonb_agg(i.text order by i.grp, i.sort) from jsonb_array_elements(c.answers) a
                      join public.nt_items i on i.id = (a ->> 'item')::uuid where not (a ->> 'ok')::boolean), '[]'))
                 from public.nt_checks c where c.shop_id = s.id and c.week = v_week order by c.at desc limit 1))
      order by s.sort, s.name) from public.nt_shops s where s.active), '[]'));
end $$;
revoke all on function public.nt_overview(date) from public, anon;
grant execute on function public.nt_overview(date) to authenticated;

create or replace function public.nt_config_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_name text; v_s boolean; v_t boolean;
begin
  if not private.nt_head() then raise exception 'เฉพาะหัวหน้างานโภชนาการและอนามัย' using errcode = '42501'; end if;
  if (select p2.role from public.profiles p2 where p2.id = auth.uid()) = 'executive' then raise exception 'ผู้บริหารดูข้อมูลได้อย่างเดียว' using errcode = '42501'; end if;
  begin v_s := (p ->> 'students_report')::boolean; v_t := (p ->> 'teachers_view')::boolean; exception when others then raise exception 'ข้อมูลไม่ถูกต้อง'; end;
  if v_s is null and v_t is null then raise exception 'ไม่มีค่าที่จะบันทึก'; end if;
  select coalesce(nullif(p2.name, ''), p2.email) into v_name from public.profiles p2 where p2.id = auth.uid();
  update private.nt_config c set students_report = coalesce(v_s, c.students_report), teachers_view = coalesce(v_t, c.teachers_view),
    by_name = v_name, updated_at = now() where c.id = 1;
  perform private.nt_log('ตั้งค่า', concat_ws(' · ',
    case when v_s is not null then 'นักเรียนแจ้งปัญหา: ' || case when v_s then 'เปิด' else 'ปิด' end end,
    case when v_t is not null then 'ครูทั่วไปดูภาพรวม: ' || case when v_t then 'เปิด' else 'ปิด' end end));
  return (select jsonb_build_object('students_report', c.students_report, 'teachers_view', c.teachers_view) from private.nt_config c where c.id = 1);
end $$;
revoke all on function public.nt_config_save(jsonb) from public, anon;
grant execute on function public.nt_config_save(jsonb) to authenticated;
