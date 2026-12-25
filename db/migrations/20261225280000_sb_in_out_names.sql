-- TK ONE · สารบรรณ: names for the assign picker / assignment list (25 Dec 2026)
-- sb_staff(): active staff id + name (no e-mail) for the clerk / director only (the director picks people to assign).
-- sb_doc_people.user_name: the assignee's name stamped at assignment (profiles are not readable by other teachers).
alter table public.sb_doc_people add column if not exists user_name text check (user_name is null or char_length(user_name) <= 300);

create or replace function public.sb_staff() returns table (id uuid, name text) language sql stable security definer set search_path = '' as $f$
  select p.id, coalesce(nullif(p.name, ''), split_part(p.email, '@', 1)) from public.profiles p
   where private.sb_desk() and p.staff_status = 'active' and p.role not in ('pending', 'intern', 'parent', 'security', 'none')
   order by 2 $f$;
revoke all on function public.sb_staff() from public, anon;
grant execute on function public.sb_staff() to authenticated;

do $do$
declare d text; a text; b text; a2 text; b2 text;
begin
  d := pg_get_functiondef('public.sb_io_action(uuid,text,jsonb)'::regprocedure);
  a := $x$insert into public.sb_doc_people (doc_id, user_id, unit_id, role) values (p_id, v_user, v_unit.id, 'assign')$x$;
  b := $x$insert into public.sb_doc_people (doc_id, user_id, unit_id, role, user_name) values (p_id, v_user, v_unit.id, 'assign', private.sb_name(v_user))$x$;
  a2 := $x$insert into public.sb_doc_people (doc_id, user_id, unit_id, role, status) values (p_id, v_dep, v_unit.parent_id, 'cc', 'ack')$x$;
  b2 := $x$insert into public.sb_doc_people (doc_id, user_id, unit_id, role, status, user_name) values (p_id, v_dep, v_unit.parent_id, 'cc', 'ack', private.sb_name(v_dep))$x$;
  if strpos(d, b) = 0 then
    if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 or (length(d) - length(replace(d, a2, ''))) / length(a2) <> 1 then raise exception 'sb_io_action anchors'; end if;
    execute replace(replace(d, a, b), a2, b2);
  end if;
end $do$;
