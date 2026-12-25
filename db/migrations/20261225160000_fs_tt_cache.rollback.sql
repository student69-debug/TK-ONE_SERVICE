-- Rollback of 20261225160000_fs_tt_cache: live lookup every time (definition from 20261225093000_fs_tt_last_fast).
select cron.unschedule('fs-tt-cache');
create or replace function private.fs_tt_last(p_places uuid[])
returns table (place_id uuid, dow int, user_id uuid, name text, src text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  return query select l.place_id, l.dow, l.user_id, l.name, 'manual'::text from public.fs_last_teachers l where l.place_id = any (p_places);
  begin
    return query
    with pl as (
      select p.id, p.code, t.year, t.term, regexp_replace(p.code, '\D', '', 'g') dg, regexp_replace(p.code, '[0-9.[:space:]]', '', 'g') lt
      from public.fs_places p join public.fs_terms t on t.id = p.term_id where p.id = any (p_places) and p.kind = 'room'),
    q as (select distinct x.year, x.term, x.place, regexp_replace(x.place, '\D', '', 'g') dg, regexp_replace(x.place, '[0-9.[:space:]]', '', 'g') lt
      from public.tt_slots x where coalesce(x.place, '') <> '' and (x.year, x.term) in (select pl.year, pl.term from pl)),
    pm as (select pl.id, pl.year, pl.term, q.place from pl join q on q.year = pl.year and q.term = pl.term
      and (q.place = pl.code or (pl.dg <> '' and q.dg = pl.dg and ((pl.lt = '' and q.lt = '') or (pl.lt <> '' and left(q.lt, 1) = left(pl.lt, 1)))))),
    sl as materialized (select x.year, x.term, x.place, x.day, x.period, x.teacher from public.tt_slots x
      where (x.year, x.term) in (select pl.year, pl.term from pl) and coalesce(x.place, '') <> '' and x.day between 1 and 5
        and coalesce(x.teacher, '') <> '' and x.kind is distinct from 'break' and coalesce(x.subject, '') !~* 'plc'),
    s as materialized (select pm.id pid, sl.year, sl.term, sl.day, sl.period, sl.teacher, max(sl.period) over (partition by pm.id, sl.day) mp
      from pm join sl on sl.year = pm.year and sl.term = pm.term and sl.place = pm.place),
    m as (select distinct s.pid, s.year, s.term, s.day, s.mp from s),
    hand as (select distinct l.place_id pid, l.dow from public.fs_last_teachers l where l.place_id = any (p_places)),
    cp as (select c.year, c.term, min(c.period) p from public.tt_slots c where c.day = 3 and c.subject = 'ชุมนุม' group by 1, 2),
    club as (select m.pid, m.day from m join cp on cp.year = m.year and cp.term = m.term where m.day = 3 and cp.p > m.mp)
    select d.pid, d.day, (select t.user_id from public.tt_teachers t where t.year = d.year and t.term = d.term and t.name = d.teacher and t.user_id is not null limit 1), d.teacher, 'tt'::text
    from (select distinct s.pid, s.year, s.term, s.day, s.teacher from s where s.period = s.mp) d
    where not exists (select 1 from hand h where h.pid = d.pid and h.dow = d.day) and not exists (select 1 from club c where c.pid = d.pid and c.day = d.day)
    union all
    select c.pid, c.day, (array_agg(k.user_id) filter (where k.user_id is not null))[1], k.name, 'club'::text
    from club c join public.fs_keepers k on k.place_id = c.pid
    where not exists (select 1 from hand h where h.pid = c.pid and h.dow = c.day) group by c.pid, c.day, k.name;
  exception when others then
    return;   -- THK-Academic's tables belong to another site: if they change, 5S keeps working with the names entered here
  end;
end $$;
revoke all on function private.fs_tt_last(uuid[]) from public, anon, authenticated;
drop function if exists private.fs_tt_refresh();
drop function if exists private.fs_tt_base(uuid[]);
drop function if exists private.fs_tt_sig(uuid);
drop table if exists private.fs_tt_cache;
