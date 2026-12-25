do $m$
declare d text := pg_get_functiondef('public.sec_import(jsonb,boolean)'::regprocedure);
  b1 text := $q$x public.sec_vehicles; v_vid uuid; v_auto uuid[] := '{}'; v_stk int := 0;$q$;
  b2 text := $q$ returning id into v_vid;
      if v_sticker is null then v_auto := v_auto || v_vid; end if;$q$;
  b3 text := $q$ if v_sticker is null then v_stk := v_stk + 1; end if;$q$;
  b4 text := $q$  if cardinality(v_auto) > 0 then
    update public.sec_vehicles v set sticker_no = private.sec_next_sticker(v.kind) where v.id = any (v_auto);
  end if;
  return jsonb_build_object('new_stickers', v_stk, 'dry', p_dry,$q$;
begin
  if position(b1 in d) = 0 or position(b2 in d) = 0 or position(b3 in d) = 0 or position(b4 in d) = 0 then raise exception 'pattern not found'; end if;
  execute replace(replace(replace(replace(d, b1, 'x public.sec_vehicles;'), b2, ';'), b3, ''), b4, $q$  return jsonb_build_object('dry', p_dry,$q$);
end $m$;
