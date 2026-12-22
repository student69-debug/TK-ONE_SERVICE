-- "นี่คือรถของฉัน" needs a phone (applied after the site with the phone field was live, 22 Dec 2026)
do $m$ declare d text; begin
  d := pg_get_functiondef('public.sec_vehicle_claim(text, text, text)'::regprocedure);
  if position('ใส่เบอร์โทร 10 หลัก' in d) > 0 then return; end if;
  d := replace(d, E'  select * into x from public.sec_vehicles v where v.plate_norm = v_norm',
    E'  if v_phone is null then raise exception ''ใส่เบอร์โทร 10 หลัก''; end if;\n  select * into x from public.sec_vehicles v where v.plate_norm = v_norm');
  if position('ใส่เบอร์โทร 10 หลัก' in d) = 0 then raise exception 'patch point not found'; end if;
  execute d;
end $m$;
