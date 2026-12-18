-- Owner (18 Dec 2026): the car registration dialog asks for the car owner's name (easier to follow up).
-- sec_vehicle_save takes p.owner_name (2–100 chars); missing (old page) = the signed-in person's name as before.
do $mig$
declare d text := pg_get_functiondef('public.sec_vehicle_save(jsonb)'::regprocedure); n text;
begin
  n := replace(d, $a$if char_length(coalesce(p ->> 'note', '')) > 300 or char_length(coalesce(p ->> 'dept', '')) > 100 then$a$,
    $a$if nullif(trim(p ->> 'owner_name'), '') is not null and char_length(trim(p ->> 'owner_name')) not between 2 and 100 then raise exception 'ชื่อเจ้าของรถ 2–100 ตัวอักษร'; end if;
  if char_length(coalesce(p ->> 'note', '')) > 300 or char_length(coalesce(p ->> 'dept', '')) > 100 then$a$);
  n := replace(n, $a$values (auth.uid(), private.sec_actor(), nullif(trim(p ->> 'dept')$a$,
    $a$values (auth.uid(), coalesce(nullif(trim(p ->> 'owner_name'), ''), private.sec_actor()), nullif(trim(p ->> 'dept')$a$);
  n := replace(n, $a$dept = nullif(trim(p ->> 'dept'), ''), note$a$,
    $a$owner_name = coalesce(nullif(trim(p ->> 'owner_name'), ''), x.owner_name), dept = nullif(trim(p ->> 'dept'), ''), note$a$);
  if position('x.owner_name), dept' in n) = 0 or position('ชื่อเจ้าของรถ 2' in n) = 0 or position('''owner_name''), ''''), private.sec_actor())' in n) = 0 then raise exception 'patch did not apply'; end if;
  execute n;
end $mig$;
