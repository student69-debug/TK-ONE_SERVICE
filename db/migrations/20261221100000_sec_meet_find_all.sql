-- ผู้มาติดต่อ: load the teacher list once when the dialog opens (owner, 21 Dec 2026: "ทำข้อโหลดรายชื่อครูครั้งเดียวเลย").
-- sec_meet_find(null or '') now returns every staff name (id + name only, no e-mail); a query of 2+ letters works as before.
create or replace function public.sec_meet_find(p_q text)
returns table(id uuid, name text)
language plpgsql security definer set search_path = '' as $$
declare v_q text := trim(coalesce(p_q, ''));
begin
  if not private.sec_guard() then raise exception 'เฉพาะเจ้าหน้าที่รักษาความปลอดภัย' using errcode = '42501'; end if;
  if v_q = '' then
    return query select p.id, p.name from public.profiles p
      where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive') and coalesce(p.name, '') <> ''
      order by p.name limit 2000;
    return;
  end if;
  if char_length(v_q) < 2 then return; end if;
  return query select p.id, p.name from public.profiles p
    where p.role in ('teacher', 'inspector', 'grade_head', 'counselor', 'admin', 'executive')
      and p.name ilike '%' || replace(replace(v_q, '%', ''), '_', '') || '%'
    order by p.name limit 10;
end $$;
revoke all on function public.sec_meet_find(text) from public, anon;
grant execute on function public.sec_meet_find(text) to authenticated;
