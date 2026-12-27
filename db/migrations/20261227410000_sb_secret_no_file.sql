-- งานสารบรรณ: a secret letter (หนังสือลับ) is not kept online (owner, 27 Dec 2026: "ถ้ากดติ๊ก หนังสือลับ … ไฟล์เอกสาร … จะหายไปทันที
-- เอาแบบนี้ ยังไงธุรการกลางก็ไม่ได้เก็บเอกสารออนไลน์อยู่แล้ว"): a request or a direct entry ticked secret needs no file, and any file
-- sent with it is dropped (stored files = none). Patched in place; every replace must change the text or the migration fails.
do $m$
declare d text; n text;
begin
  d := pg_get_functiondef('public.sb_save(jsonb)'::regprocedure);
  n := replace(d, $a$  v_files := array(select jsonb_array_elements_text(coalesce(p -> 'files', '[]')));
  if not private.sb_files_ok(v_id, v_files, case when v_new then '{}' else v_old.files end) then$a$,
    $b$  v_files := case when coalesce((p ->> 'secret')::boolean, false) then '{}'::text[]   -- หนังสือลับ: no file kept online
    else array(select jsonb_array_elements_text(coalesce(p -> 'files', '[]'))) end;
  if not private.sb_files_ok(v_id, v_files, case when v_new then '{}' else v_old.files end) then$b$);
  n := replace(n, $a$    if cardinality(v_files) = 0 then raise exception 'ต้องแนบไฟล์เอกสารอย่างน้อย 1 ไฟล์ก่อนขอเลข' using errcode = '22023'; end if;$a$,
    $b$    if cardinality(v_files) = 0 and not coalesce((p ->> 'secret')::boolean, false) then raise exception 'ต้องแนบไฟล์เอกสารอย่างน้อย 1 ไฟล์ก่อนขอเลข' using errcode = '22023'; end if;$b$);
  if n = d or position('no file kept online' in n) = 0 or position('and not coalesce((p ->> ''secret'')' in n) = 0 then raise exception 'sb_save not patched'; end if;
  execute n;

  d := pg_get_functiondef('public.sb_direct(jsonb)'::regprocedure);
  n := replace(d, $a$  v_files := array(select jsonb_array_elements_text(coalesce(p -> 'files', '[]')));$a$,
    $b$  v_files := case when coalesce((p ->> 'secret')::boolean, false) then '{}'::text[]   -- หนังสือลับ: no file kept online
    else array(select jsonb_array_elements_text(coalesce(p -> 'files', '[]'))) end;$b$);
  n := replace(n, $a$  if v_reg = 'in' and cardinality(v_files) = 0 then$a$, $b$  if v_reg = 'in' and cardinality(v_files) = 0 and not coalesce((p ->> 'secret')::boolean, false) then$b$);
  if n = d or position('no file kept online' in n) = 0 or position('and not coalesce((p ->> ''secret'')' in n) = 0 then raise exception 'sb_direct not patched'; end if;
  execute n;
end $m$;
