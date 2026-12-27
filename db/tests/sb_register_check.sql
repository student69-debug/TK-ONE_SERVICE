-- Rolled-back check of the งานสารบรรณ register (20261227110000_sb_register). Run as postgres (SQL Editor / execute_sql).
-- Ends with an error on purpose: 'ROLLED BACK …' + PASS / FAIL lines; nothing stays in the database.
do $t$
declare r text := ''; nf int := 0;
  ta uuid; tb uuid; tc uuid; te uuid; y int := private.sb_year();
  e1 uuid := gen_random_uuid(); e2 uuid := gen_random_uuid(); e3 uuid := gen_random_uuid(); e4 uuid := gen_random_uuid();
  e5 uuid := gen_random_uuid(); ein uuid := gen_random_uuid(); x jsonb; n int; s text;
begin
  select id into ta from public.profiles where role = 'teacher' and coalesce(staff_status, 'active') = 'active' order by id limit 1;
  select id into tb from public.profiles where role = 'teacher' and coalesce(staff_status, 'active') = 'active' and id <> ta order by id limit 1;
  select id into tc from public.profiles where role = 'teacher' and coalesce(staff_status, 'active') = 'active' and id not in (ta, tb) order by id limit 1;
  select id into te from public.profiles where role = 'executive' order by id limit 1;
  delete from public.sb_people; delete from public.sb_entries;
  insert into public.sb_people (user_id, role) values (tc, 'clerk');
  insert into storage.objects (bucket_id, name, owner_id, owner) values
    ('sb-files', e1 || '/a.pdf', ta::text, ta), ('sb-files', e2 || '/b.pdf', ta::text, ta), ('sb-files', e3 || '/c.pdf', ta::text, ta),
    ('sb-files', e4 || '/d.pdf', ta::text, ta), ('sb-files', e5 || '/e.pdf', ta::text, ta), ('sb-files', ein || '/in.pdf', tc::text, tc);

  -- as teacher A
  perform set_config('request.jwt.claims', json_build_object('sub', ta, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  begin
    perform public.sb_save(jsonb_build_object('id', e1, 'reg', 'out', 'dept', 'hr', 'site', 'hr', 'subject', 'ทดสอบ 1', 'send', true));
    r := r || E'\nFAIL send without file accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS send without file refused: ' || sqlerrm; end;
  perform public.sb_save(jsonb_build_object('id', e1, 'reg', 'out', 'dept', 'hr', 'site', 'hr', 'subject', 'ทดสอบ 1', 'files', jsonb_build_array(e1 || '/a.pdf'), 'send', true));
  perform public.sb_save(jsonb_build_object('id', e2, 'reg', 'out', 'circular', true, 'dept', 'hr', 'site', 'hr', 'subject', 'ทดสอบ 2', 'files', jsonb_build_array(e2 || '/b.pdf'), 'send', true));
  perform public.sb_save(jsonb_build_object('id', e3, 'reg', 'cert', 'qty', 62, 'dept', 'acad', 'site', 'acad', 'subject', 'เกียรติบัตร', 'files', jsonb_build_array(e3 || '/c.pdf'), 'send', true));
  perform public.sb_save(jsonb_build_object('id', e4, 'reg', 'cert', 'qty', 5, 'dept', 'acad', 'site', 'acad', 'subject', 'เกียรติบัตร 2', 'files', jsonb_build_array(e4 || '/d.pdf'), 'send', true));
  perform public.sb_save(jsonb_build_object('id', e5, 'reg', 'out', 'dept', 'hr', 'site', 'hr', 'subject', 'ทดสอบ 5', 'files', jsonb_build_array(e5 || '/e.pdf'), 'send', true));
  select count(*) into n from public.sb_entries where status = 'pending';
  r := r || case when n = 5 then E'\nPASS 5 requests pending' else E'\nFAIL pending = ' || n end; nf := nf + (n <> 5)::int;
  begin
    perform public.sb_clerk(e1, 'approve', '{}');
    r := r || E'\nFAIL teacher approved'; nf := nf + 1;
  exception when others then r := r || E'\nPASS teacher cannot approve (' || sqlstate || ')'; end;
  begin
    perform public.sb_save(jsonb_build_object('id', gen_random_uuid(), 'reg', 'out', 'dept', 'hr', 'site', 'hr', 'subject', 'x', 'files', jsonb_build_array(e1 || '/a.pdf'), 'send', true));
    r := r || E'\nFAIL another entry''s file accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS file of another entry refused'; end;

  -- as teacher B: cannot read A's requests
  perform set_config('request.jwt.claims', json_build_object('sub', tb, 'role', 'authenticated')::text, true);
  select count(*) into n from public.sb_entries;
  r := r || case when n = 0 then E'\nPASS other teacher reads 0 rows' else E'\nFAIL other teacher reads ' || n end; nf := nf + (n <> 0)::int;
  select count(*) into n from storage.objects where bucket_id = 'sb-files' and name like e1 || '/%';
  r := r || case when n = 0 then E'\nPASS other teacher opens 0 files' else E'\nFAIL other teacher opens ' || n end; nf := nf + (n <> 0)::int;

  -- as clerk C
  perform set_config('request.jwt.claims', json_build_object('sub', tc, 'role', 'authenticated')::text, true);
  x := public.sb_clerk(e1, 'approve', '{}');
  r := r || case when x ->> 'doc_no' = 'ศธ 04314.11/1' then E'\nPASS first out = ศธ 04314.11/1' else E'\nFAIL first out = ' || coalesce(x ->> 'doc_no', 'null') end; nf := nf + (x ->> 'doc_no' is distinct from 'ศธ 04314.11/1')::int;
  x := public.sb_clerk(e2, 'approve', '{}');
  r := r || case when x ->> 'doc_no' = 'ศธ 04314.11/ว2' then E'\nPASS circular shares the run: ว2' else E'\nFAIL circular = ' || coalesce(x ->> 'doc_no', 'null') end; nf := nf + (x ->> 'doc_no' is distinct from 'ศธ 04314.11/ว2')::int;
  x := public.sb_clerk(e3, 'approve', '{}');
  r := r || case when x ->> 'doc_no' = '1-62/' || y then E'\nPASS cert range 1-62' else E'\nFAIL cert = ' || coalesce(x ->> 'doc_no', 'null') end; nf := nf + (x ->> 'doc_no' is distinct from '1-62/' || y)::int;
  x := public.sb_clerk(e4, 'approve', '{}');
  r := r || case when x ->> 'doc_no' = '63-67/' || y then E'\nPASS next cert starts 63' else E'\nFAIL next cert = ' || coalesce(x ->> 'doc_no', 'null') end; nf := nf + (x ->> 'doc_no' is distinct from '63-67/' || y)::int;
  begin
    perform public.sb_clerk(e2, 'edit', jsonb_build_object('set', jsonb_build_object('seq', 1)));
    r := r || E'\nFAIL duplicate number accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS taken number refused: ' || sqlerrm; end;
  begin
    perform public.sb_clerk(e4, 'edit', jsonb_build_object('set', jsonb_build_object('seq', 60, 'seq_end', 64)));
    r := r || E'\nFAIL overlapping cert range accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS overlapping range refused'; end;
  perform public.sb_clerk(e1, 'cancel', jsonb_build_object('note', 'ออกเลขผิด'));
  x := public.sb_clerk(e5, 'approve', '{}');
  r := r || case when x ->> 'doc_no' = 'ศธ 04314.11/3' then E'\nPASS cancelled number is skipped: next = 3' else E'\nFAIL after cancel = ' || coalesce(x ->> 'doc_no', 'null') end; nf := nf + (x ->> 'doc_no' is distinct from 'ศธ 04314.11/3')::int;
  x := public.sb_clerk(e5, 'edit', jsonb_build_object('set', jsonb_build_object('seq', 1, 'sub', 1), 'note', 'แทรกเลข'));
  r := r || case when x ->> 'doc_no' = 'ศธ 04314.11/1/1' then E'\nPASS inserted number 1/1' else E'\nFAIL insert = ' || coalesce(x ->> 'doc_no', 'null') end; nf := nf + (x ->> 'doc_no' is distinct from 'ศธ 04314.11/1/1')::int;
  select count(*) into n from public.sb_history where entry_id = e5 and action = 'edit' and changes ? 'seq' and changes ? 'doc_no';
  r := r || case when n = 1 then E'\nPASS edit kept old -> new in history' else E'\nFAIL history rows = ' || n end; nf := nf + (n <> 1)::int;
  -- incoming letter: register, then route to two departments
  perform public.sb_direct(jsonb_build_object('id', ein, 'reg', 'in', 'subject', 'หนังสือจาก สพม.', 'from_text', 'สพม.', 'files', jsonb_build_array(ein || '/in.pdf')));
  select status into s from public.sb_entries where id = ein;
  r := r || case when s = 'wait_dir' then E'\nPASS incoming registered, waiting for the director' else E'\nFAIL incoming status ' || s end; nf := nf + (s <> 'wait_dir')::int;
  perform public.sb_clerk(ein, 'route', jsonb_build_object('depts', jsonb_build_array('hr', 'acad'), 'dir_note', 'มอบฝ่ายบุคคลและวิชาการ'));
  select count(*) into n from public.sb_routes where entry_id = ein;
  r := r || case when n = 2 then E'\nPASS routed to 2 departments' else E'\nFAIL routes ' || n end; nf := nf + (n <> 2)::int;

  -- department head of hr reads the incoming letter; plain teacher A does not
  perform set_config('role', 'postgres', true);
  insert into public.sb_people (user_id, role, dept) values (tb, 'dept_head', 'hr');
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', tb, 'role', 'authenticated')::text, true);
  select count(*) into n from public.sb_entries where id = ein;
  r := r || case when n = 1 then E'\nPASS hr head reads the routed letter' else E'\nFAIL hr head reads ' || n end; nf := nf + (n <> 1)::int;
  select count(*) into n from storage.objects where bucket_id = 'sb-files' and name = ein || '/in.pdf';
  r := r || case when n = 1 then E'\nPASS hr head opens its file' else E'\nFAIL hr head file ' || n end; nf := nf + (n <> 1)::int;
  select count(*) into n from public.sb_entries where id <> ein;
  r := r || case when n = 0 then E'\nPASS hr head reads no other entries' else E'\nFAIL hr head reads ' || n end; nf := nf + (n <> 0)::int;
  perform set_config('request.jwt.claims', json_build_object('sub', ta, 'role', 'authenticated')::text, true);
  select count(*) into n from public.sb_entries where id = ein;
  r := r || case when n = 0 then E'\nPASS teacher without a role cannot read the letter' else E'\nFAIL teacher reads letter' end; nf := nf + (n <> 0)::int;
  if te is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', te, 'role', 'authenticated')::text, true);
    select count(*) into n from public.sb_entries;
    r := r || case when n = 6 then E'\nPASS executive reads all 6' else E'\nFAIL executive reads ' || n end; nf := nf + (n <> 6)::int;
  end if;

  perform set_config('role', 'postgres', true);
  select count(*) into n from pg_proc p join pg_namespace s on s.oid = p.pronamespace
  where s.nspname = 'public' and p.proname like 'sb\_%' and (not p.prosecdef or not ('search_path=""' = any (p.proconfig)) or has_function_privilege('anon', p.oid, 'execute'));
  r := r || case when n = 0 then E'\nPASS every public sb_ function definer + search_path, no anon' else E'\nFAIL functions not safe: ' || n end; nf := nf + (n <> 0)::int;
  select count(*) into n from pg_class c join pg_namespace s on s.oid = c.relnamespace
  where s.nspname = 'public' and c.relname like 'sb\_%' and c.relkind = 'r' and (not c.relrowsecurity or has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('anon', c.oid, 'select')
    or not exists (select 1 from pg_trigger g where g.tgrelid = c.oid and g.tgname = 'zz_readonly_guard'));
  r := r || case when n = 0 then E'\nPASS 5 tables: RLS on, no writes, no anon, guard' else E'\nFAIL tables not safe: ' || n end; nf := nf + (n <> 0)::int;

  raise exception 'ROLLED BACK · % FAIL%', nf, r;
end $t$;
