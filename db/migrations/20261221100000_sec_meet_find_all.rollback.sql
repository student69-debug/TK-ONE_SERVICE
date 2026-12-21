create or replace function public.sec_meet_find(p_q text)
returns table(id uuid, name text)
language plpgsql security definer set search_path = '' as $$
declare v_q text := trim(coalesce(p_q, ''));
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  if char_length(v_q) < 2 then return; end if;
  return query select p.id, p.name from public.profiles p
    where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')
      and p.name ilike '%' || replace(replace(v_q, '%', ''), '_', '') || '%'
    order by p.name limit 10;
end $$;
