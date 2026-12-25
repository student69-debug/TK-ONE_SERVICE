-- sec_import gives the next sticker number (per kind, after the latest) to every imported vehicle that has none
-- (owner, 25 Dec 2026: accepted speed proposal (b)). Numbers are given after the whole batch is inserted, so a number
-- written in the file is never taken by an automatic one of the same batch. Rollback: .rollback.sql next to this file.
do $m$
declare d text := pg_get_functiondef('public.sec_import(jsonb,boolean)'::regprocedure);
  a1 text := $q$x public.sec_vehicles;$q$;
  b1 text := $q$x public.sec_vehicles; v_vid uuid; v_auto uuid[] := '{}'; v_stk int := 0;$q$;
  a2 text := $q$'active', 'import', auth.uid(), private.sec_actor(), auth.uid(), private.sec_actor(), now());$q$;
  b2 text := $q$'active', 'import', auth.uid(), private.sec_actor(), auth.uid(), private.sec_actor(), now()) returning id into v_vid;
      if v_sticker is null then v_auto := v_auto || v_vid; end if;$q$;
  a3 text := $q$v_add := v_add + 1;$q$;
  b3 text := $q$v_add := v_add + 1; if v_sticker is null then v_stk := v_stk + 1; end if;$q$;
  a4 text := $q$  return jsonb_build_object('dry', p_dry,$q$;
  b4 text := $q$  if cardinality(v_auto) > 0 then
    update public.sec_vehicles v set sticker_no = private.sec_next_sticker(v.kind) where v.id = any (v_auto);
  end if;
  return jsonb_build_object('new_stickers', v_stk, 'dry', p_dry,$q$;
begin
  if position(a1 in d) = 0 or position(a2 in d) = 0 or position(a3 in d) = 0 or position(a4 in d) = 0 then raise exception 'sec_import: pattern not found'; end if;
  execute replace(replace(replace(replace(d, a1, b1), a2, b2), a3, b3), a4, b4);
end $m$;
