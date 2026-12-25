-- 5S (owner, 25 Dec 2026: "ทำข้อเก็บผลตารางสอนไว้ต่อเทอมเลย"):
-- the timetable part of the last-period lookup is kept per term in private.fs_tt_cache.
-- A cheap signature (≈8 ms) of everything it depends on (THK-Academic tt_slots + tt_teachers of that year/term,
-- the term's 5S rooms and keepers) decides: same signature = read the cache, otherwise compute live as before
-- (always correct). pg_cron fs-tt-cache rebuilds a changed term every 5 minutes. Manual names still win per room + day.

create table if not exists private.fs_tt_cache (
  term_id uuid primary key references public.fs_terms (id) on delete cascade,
  sig text not null,
  rows jsonb not null,
  built_at timestamptz not null default now());
alter table private.fs_tt_cache enable row level security;
revoke all on private.fs_tt_cache from public, anon, authenticated;

create or replace function private.fs_tt_sig(p_term uuid)
returns text language sql stable security definer set search_path = '' as $function$
select md5(concat_ws('|',
  (select count(*) || ':' || coalesce(sum(hashtextextended(concat_ws('|', x.place, x.day, x.period, x.kind, x.subject, x.teacher), 0)), 0)
     from public.tt_slots x join public.fs_terms t on t.year = x.year and t.term = x.term where t.id = p_term),
  (select count(*) || ':' || coalesce(sum(hashtextextended(concat_ws('|', a.name, a.user_id), 0)), 0)
     from public.tt_teachers a join public.fs_terms t on t.year = a.year and t.term = a.term where t.id = p_term),
  (select count(*) || ':' || coalesce(sum(hashtextextended(concat_ws('|', p.id, p.code, p.kind), 0)), 0) from public.fs_places p where p.term_id = p_term),
  (select count(*) || ':' || coalesce(sum(hashtextextended(concat_ws('|', k.place_id, k.name, k.user_id), 0)), 0)
     from public.fs_keepers k join public.fs_places p on p.id = k.place_id where p.term_id = p_term))) $function$;
revoke all on function private.fs_tt_sig(uuid) from public, anon, authenticated;

-- the timetable rows without the manual override (same query as before)
create or replace function private.fs_tt_base(p_places uuid[])
returns table (place_id uuid, dow integer, user_id uuid, name text, src text)
language plpgsql stable security definer set search_path = '' as $function$
#variable_conflict use_column
begin
  if coalesce(cardinality(p_places), 0) = 0 then return; end if;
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
  cp as (select c.year, c.term, min(c.period) p from public.tt_slots c where c.day = 3 and c.subject = 'ชุมนุม' group by 1, 2),
  club as (select m.pid, m.day from m join cp on cp.year = m.year and cp.term = m.term where m.day = 3 and cp.p > m.mp)
  select d.pid, d.day, (select t.user_id from public.tt_teachers t where t.year = d.year and t.term = d.term and t.name = d.teacher and t.user_id is not null limit 1), d.teacher, 'tt'::text
  from (select distinct s.pid, s.year, s.term, s.day, s.teacher from s where s.period = s.mp) d
  where not exists (select 1 from club c where c.pid = d.pid and c.day = d.day)
  union all
  select c.pid, c.day, (array_agg(k.user_id) filter (where k.user_id is not null))[1], k.name, 'club'::text
  from club c join public.fs_keepers k on k.place_id = c.pid group by c.pid, c.day, k.name;
end $function$;
revoke all on function private.fs_tt_base(uuid[]) from public, anon, authenticated;

create or replace function private.fs_tt_last(p_places uuid[])
returns table (place_id uuid, dow integer, user_id uuid, name text, src text)
language plpgsql stable security definer set search_path = '' as $function$
#variable_conflict use_column
begin
  return query select l.place_id, l.dow, l.user_id, l.name, 'manual'::text from public.fs_last_teachers l where l.place_id = any (p_places);
  begin
    return query
    with tm as (select distinct p.term_id from public.fs_places p where p.id = any (p_places) and p.kind = 'room'),
    ok as materialized (select c.term_id, c.rows from tm join private.fs_tt_cache c on c.term_id = tm.term_id where c.sig = private.fs_tt_sig(tm.term_id)),
    b as (
      select (r ->> 'place_id')::uuid pid, (r ->> 'dow')::int dw, (r ->> 'user_id')::uuid uid, r ->> 'name' nm, r ->> 'src' sc
        from ok cross join lateral jsonb_array_elements(ok.rows) r where (r ->> 'place_id')::uuid = any (p_places)
      union all
      select x.place_id, x.dow, x.user_id, x.name, x.src
        from private.fs_tt_base(array(select p.id from public.fs_places p where p.id = any (p_places) and p.kind = 'room' and p.term_id not in (select ok.term_id from ok))) x)
    select b.pid, b.dw, b.uid, b.nm, b.sc from b
     where not exists (select 1 from public.fs_last_teachers l where l.place_id = b.pid and l.dow = b.dw);
  exception when others then
    return;   -- THK-Academic's tables belong to another site: if they change, 5S keeps working with the names entered here
  end;
end $function$;
revoke all on function private.fs_tt_last(uuid[]) from public, anon, authenticated;

-- rebuild the terms whose signature changed (pg_cron every 5 minutes; cheap when nothing changed)
create or replace function private.fs_tt_refresh()
returns integer language plpgsql security definer set search_path = '' as $function$
declare r record; v_sig text; v_n int := 0;
begin
  for r in select t.id from public.fs_terms t where exists (select 1 from public.fs_places p where p.term_id = t.id and p.kind = 'room') loop
    v_sig := private.fs_tt_sig(r.id);
    continue when exists (select 1 from private.fs_tt_cache c where c.term_id = r.id and c.sig = v_sig);
    begin
      insert into private.fs_tt_cache as c (term_id, sig, rows, built_at)
      select r.id, v_sig, coalesce(jsonb_agg(jsonb_build_object('place_id', x.place_id, 'dow', x.dow, 'user_id', x.user_id, 'name', x.name, 'src', x.src)), '[]'), now()
        from private.fs_tt_base(array(select p.id from public.fs_places p where p.term_id = r.id and p.kind = 'room')) x
      on conflict (term_id) do update set sig = excluded.sig, rows = excluded.rows, built_at = excluded.built_at;
      v_n := v_n + 1;
    exception when others then
      null;   -- another site's table changed shape: keep the live fallback, try again next run
    end;
  end loop;
  return v_n;
end $function$;
revoke all on function private.fs_tt_refresh() from public, anon, authenticated;

select cron.schedule('fs-tt-cache', '*/5 * * * *', 'select private.fs_tt_refresh()');
select private.fs_tt_refresh();
