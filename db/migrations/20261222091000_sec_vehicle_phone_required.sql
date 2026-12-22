-- new cars must carry a phone (applied after the site with the phone field was live, 22 Dec 2026). Edits and imports stay optional.
do $m$ declare d text; begin
  d := pg_get_functiondef('public.sec_vehicle_save(jsonb)'::regprocedure);
  if position('ใส่เบอร์โทร 10 หลัก' in d) > 0 then return; end if;
  d := replace(d, E'  if v_id is null then\n    if (select count(*)', E'  if v_id is null then\n    if v_phone is null then raise exception ''ใส่เบอร์โทร 10 หลัก''; end if;\n    if (select count(*)');
  if position('ใส่เบอร์โทร 10 หลัก' in d) = 0 then raise exception 'patch point not found'; end if;
  execute d;
end $m$;
