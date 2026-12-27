-- Rolled-back check of งานโภชนาการและอนามัย (20261227400000_nt_core). Run as postgres (SQL Editor / execute_sql).
-- Ends with an error on purpose: 'RESULT …' + PASS / FAIL lines; nothing stays in the database.
-- Uses existing accounts read-only (a TK ONE admin, three teachers, two student accounts); every change is rolled back.
do $t$
declare r text := ''; nf int := 0; np int := 0;
  adm uuid; exa uuid; hd uuid; ins uuid; tch uuid; s1 uuid; s2 uuid;
  sh1 uuid; sh2 uuid; c1 uuid := gen_random_uuid(); c2 uuid := gen_random_uuid(); c3 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r9 uuid := gen_random_uuid();
  ans jsonb; x jsonb; n int; i int; txt text;
begin
  -- accounts
  select r0.user_id into adm from public.repair_roles r0 join public.profiles p on p.id = r0.user_id where r0.role = 'admin' and p.staff_status = 'active' and p.role <> 'executive' order by r0.user_id limit 1;
  select id into hd from public.profiles p where p.role = 'teacher' and p.staff_status = 'active'
     and not exists (select 1 from public.repair_roles rr where rr.user_id = p.id) order by id limit 1;
  select id into ins from public.profiles p where p.role = 'teacher' and p.staff_status = 'active' and p.id <> hd
     and not exists (select 1 from public.repair_roles rr where rr.user_id = p.id) order by id limit 1;
  select id into tch from public.profiles p where p.role = 'teacher' and p.staff_status = 'active' and p.id not in (hd, ins)
     and not exists (select 1 from public.repair_roles rr where rr.user_id = p.id) order by id limit 1;
  select pl.user_id into s1 from public.parent_links pl join public.profiles p on p.id = pl.user_id where p.role = 'parent' order by pl.user_id limit 1;
  select pl.user_id into s2 from public.parent_links pl join public.profiles p on p.id = pl.user_id where p.role = 'parent' and pl.user_id <> s1 order by pl.user_id limit 1;
  select r0.user_id into exa from public.repair_roles r0 join public.profiles p on p.id = r0.user_id where r0.role = 'admin' and p.role = 'executive' order by r0.user_id limit 1;
  if adm is null or hd is null or ins is null or tch is null or s1 is null or s2 is null then raise exception 'test accounts missing'; end if;

  -- catalog: tables and functions
  select count(*) into n from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname like 'nt\_%' and c.relkind = 'r'
     and (not c.relrowsecurity or has_table_privilege('anon', c.oid, 'select') or has_table_privilege('authenticated', c.oid, 'select')
          or has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update') or has_table_privilege('authenticated', c.oid, 'delete')
          or not exists (select 1 from pg_trigger tg where tg.tgrelid = c.oid and tg.tgname = 'zz_readonly_guard'));
  r := r || case when n = 0 then E'\nPASS every nt_ table: RLS on, no grants, zz_readonly_guard' else E'\nFAIL nt_ tables wrong: ' || n end; nf := nf + (n <> 0)::int;
  select count(*) into n from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname like 'nt\_%' and c.relkind = 'r';
  r := r || case when n = 5 then E'\nPASS 5 nt_ tables' else E'\nFAIL nt_ tables = ' || n end; nf := nf + (n <> 5)::int;
  select count(*) into n from pg_proc p where p.proname like 'nt\_%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
     and (has_function_privilege('anon', p.oid, 'execute')
          or not coalesce(p.proconfig @> array['search_path=""'], false));
  r := r || case when n = 0 then E'\nPASS every nt_ function: search_path '''', no anon' else E'\nFAIL nt_ functions wrong: ' || n end; nf := nf + (n <> 0)::int;
  select count(*) into n from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'nt\_%' and not p.prosecdef;
  r := r || case when n = 0 then E'\nPASS every public nt_ function is definer' else E'\nFAIL not definer: ' || n end; nf := nf + (n <> 0)::int;
  select count(*) into n from storage.buckets b where b.id = 'nt-files' and not b.public and b.file_size_limit = 5242880;
  r := r || case when n = 1 then E'\nPASS bucket nt-files private, 5 MB' else E'\nFAIL bucket' end; nf := nf + (n <> 1)::int;

  update private.tk_switch set nutrition = true where id = 1;

  -- admin sets the head
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  perform public.nt_team_set(hd, 'head');
  r := r || E'\nPASS admin sets head';
  if exa is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', exa, 'role', 'authenticated')::text, true);
    begin perform public.nt_shop_save('{"name":"x"}'); r := r || E'\nFAIL executive admin wrote'; nf := nf + 1;
    exception when others then r := r || E'\nPASS executive admin is read-only (readonly_guard)'; end;
  end if;

  -- head: inspector, shops; cannot make a head
  perform set_config('request.jwt.claims', json_build_object('sub', hd, 'role', 'authenticated')::text, true);
  perform public.nt_team_set(ins, 'inspector');
  r := r || E'\nPASS head adds inspector';
  begin perform public.nt_team_set(tch, 'head'); r := r || E'\nFAIL head made a head'; nf := nf + 1;
  exception when others then r := r || E'\nPASS head cannot make a head'; end;
  sh1 := (public.nt_shop_save('{"name":"ร้านทดสอบ 1","kind":"food"}') ->> 'id')::uuid;
  sh2 := (public.nt_shop_save('{"name":"ร้านทดสอบ 2","kind":"cafe"}') ->> 'id')::uuid;

  -- inspector cannot add people
  perform set_config('request.jwt.claims', json_build_object('sub', ins, 'role', 'authenticated')::text, true);
  begin perform public.nt_team_set(tch, 'inspector'); r := r || E'\nFAIL inspector added inspector'; nf := nf + 1;
  exception when others then r := r || E'\nPASS inspector cannot add people'; end;

  -- plain teacher refused
  perform set_config('request.jwt.claims', json_build_object('sub', tch, 'role', 'authenticated')::text, true);
  begin perform public.nt_board(null); r := r || E'\nFAIL teacher read nt_board'; nf := nf + 1;
  exception when others then r := r || E'\nPASS teacher refused nt_board (' || sqlstate || ')'; end;

  -- photos for check c1 (as postgres: the upload policy is tested separately below)
  perform set_config('role', 'postgres', true);
  insert into storage.objects (bucket_id, name, owner, owner_id) values
    ('nt-files', c1 || '/a-1.jpg', ins, ins::text), ('nt-files', c1 || '/b-1.jpg', ins, ins::text), ('nt-files', c3 || '/z-1.jpg', ins, ins::text);
  select jsonb_agg(jsonb_build_object('item', q.id, 'ok', q.rn > 2, 'photo', case q.rn when 1 then c1 || '/a-1.jpg' when 2 then c1 || '/b-1.jpg' end) order by q.rn) into ans
    from (select i0.id, row_number() over (order by i0.grp, i0.sort) rn from public.nt_items i0 where i0.active) q;

  perform set_config('request.jwt.claims', json_build_object('sub', ins, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  x := public.nt_check_save(jsonb_build_object('id', c1, 'shop_id', sh1, 'answers', ans, 'score', 10, 'level', 'improve'));
  r := r || case when (x ->> 'score')::int = 90 and x ->> 'level' = 'excellent' then E'\nPASS score computed in the database (90 / excellent, page said 10)'
    else E'\nFAIL score ' || x::text end; nf := nf + ((x ->> 'score')::int <> 90)::int;
  begin
    perform public.nt_check_save(jsonb_build_object('id', c2, 'shop_id', sh2, 'answers', jsonb_set(ans, '{0,photo}', 'null')));
    r := r || E'\nFAIL fail without photo accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS fail without photo refused'; end;
  begin
    perform public.nt_check_save(jsonb_build_object('id', c2, 'shop_id', sh2, 'answers', jsonb_set(ans, '{0,photo}', to_jsonb(c3 || '/z-1.jpg'))));
    r := r || E'\nFAIL photo of another check accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS photo of another check refused'; end;
  begin
    perform public.nt_check_save(jsonb_build_object('id', c2, 'shop_id', sh2, 'answers', jsonb_set(ans, '{5,item}', to_jsonb(gen_random_uuid()))));
    r := r || E'\nFAIL unknown item accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS unknown item refused'; end;
  begin
    perform public.nt_check_save(jsonb_build_object('id', c2, 'shop_id', sh2, 'answers', ans - 7));
    r := r || E'\nFAIL incomplete check accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS incomplete check refused'; end;
  x := public.nt_check_save(jsonb_build_object('id', c1, 'shop_id', sh1, 'answers', jsonb_set(jsonb_set(ans, '{2,ok}', 'false'), '{2,photo}', to_jsonb(c1 || '/a-1.jpg'))));
  r := r || case when (x ->> 'score')::int = 85 then E'\nPASS inspector edits own check (85 / good)' else E'\nFAIL edit ' || x::text end; nf := nf + ((x ->> 'score')::int <> 85)::int;
  perform set_config('request.jwt.claims', json_build_object('sub', hd, 'role', 'authenticated')::text, true);
  begin perform public.nt_check_save(jsonb_build_object('id', c1, 'shop_id', sh1, 'answers', ans));
    r := r || E'\nFAIL another person edited the check'; nf := nf + 1;
  exception when others then r := r || E'\nPASS another person cannot edit the check'; end;
  x := public.nt_board(null);
  r := r || case when jsonb_array_length(x -> 'shops') = 2 and (select count(*) from jsonb_array_elements(x -> 'shops') e where e -> 'last' ->> 'score' = '85') = 1
    then E'\nPASS nt_board: 2 shops, last result 85' else E'\nFAIL nt_board ' || left(x::text, 200) end;

  -- students
  perform set_config('request.jwt.claims', json_build_object('sub', s1, 'role', 'authenticated')::text, true);
  begin perform public.nt_board(null); r := r || E'\nFAIL student read nt_board'; nf := nf + 1; exception when others then r := r || E'\nPASS student refused nt_board'; end;
  begin perform public.nt_check_save(jsonb_build_object('id', c2, 'shop_id', sh1, 'answers', ans)); r := r || E'\nFAIL student saved a check'; nf := nf + 1;
  exception when others then r := r || E'\nPASS student refused nt_check_save'; end;
  begin perform public.nt_reports_list(null); r := r || E'\nFAIL student read reports'; nf := nf + 1; exception when others then r := r || E'\nPASS student refused nt_reports_list'; end;
  begin perform public.nt_settings(); r := r || E'\nFAIL student read settings'; nf := nf + 1; exception when others then r := r || E'\nPASS student refused nt_settings'; end;
  x := public.nt_shops_public();
  r := r || case when jsonb_array_length(x) = 2 and x::text !~ '"(score|level|last)"' then E'\nPASS student sees shop names only' else E'\nFAIL nt_shops_public ' || x::text end;
  -- upload through the real policy: own new folder ok, folder of a check refused
  insert into storage.objects (bucket_id, name, owner, owner_id) values ('nt-files', r2 || '/p-1.jpg', s1, s1::text);
  r := r || E'\nPASS student uploads into a new report folder';
  begin insert into storage.objects (bucket_id, name, owner, owner_id) values ('nt-files', c1 || '/x-1.jpg', s1, s1::text);
    r := r || E'\nFAIL student uploaded into a check folder'; nf := nf + 1;
  exception when others then r := r || E'\nPASS student cannot upload into a check folder'; end;
  perform public.nt_report_send(jsonb_build_object('id', r1, 'shop_id', sh1, 'kind', 'dish', 'detail', 'จานมีคราบ', 'anonymous', true));
  perform public.nt_report_send(jsonb_build_object('id', r2, 'shop_id', sh1, 'kind', 'foreign', 'detail', 'พบเส้นผม', 'photo', r2 || '/p-1.jpg', 'anonymous', false));
  begin perform public.nt_report_send(jsonb_build_object('id', r9, 'shop_id', sh1, 'kind', 'other'));
    r := r || E'\nFAIL other without detail accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS other without detail refused'; end;
  for i in 1..3 loop perform public.nt_report_send(jsonb_build_object('id', gen_random_uuid(), 'shop_id', sh2, 'kind', 'dirty', 'anonymous', true)); end loop;
  begin perform public.nt_report_send(jsonb_build_object('id', gen_random_uuid(), 'shop_id', sh2, 'kind', 'dirty'));
    r := r || E'\nFAIL 6th report the same day accepted'; nf := nf + 1;
  exception when others then r := r || E'\nPASS 6th report the same day refused'; end;
  x := public.nt_my_reports();
  r := r || case when jsonb_array_length(x) = 5 and x::text !~ 'by_user|student_id' then E'\nPASS student sees own 5 reports, no ids' else E'\nFAIL nt_my_reports' end;

  -- second student: nothing of the first one's
  perform set_config('request.jwt.claims', json_build_object('sub', s2, 'role', 'authenticated')::text, true);
  select count(*) into n from storage.objects o where o.bucket_id = 'nt-files' and o.name like r2 || '/%';
  r := r || case when n = 0 then E'\nPASS other student opens 0 files' else E'\nFAIL other student opens ' || n end; nf := nf + (n <> 0)::int;
  x := public.nt_my_reports();
  r := r || case when jsonb_array_length(x) = 0 then E'\nPASS other student sees 0 reports' else E'\nFAIL other student sees reports' end;
  -- first student may open the own photo
  perform set_config('request.jwt.claims', json_build_object('sub', s1, 'role', 'authenticated')::text, true);
  select count(*) into n from storage.objects o where o.bucket_id = 'nt-files' and o.name like r2 || '/%';
  r := r || case when n = 1 then E'\nPASS student opens own photo' else E'\nFAIL own photo ' || n end; nf := nf + (n <> 1)::int;

  -- inspector reads reports: anonymous has no reporter, nobody's account id anywhere
  perform set_config('request.jwt.claims', json_build_object('sub', ins, 'role', 'authenticated')::text, true);
  x := public.nt_reports_list(null);
  r := r || case when (select e -> 'reporter' from jsonb_array_elements(x) e where e ->> 'id' = r1::text) = 'null'::jsonb
    then E'\nPASS anonymous report: reporter null' else E'\nFAIL anonymous report shows a reporter' end;
  nf := nf + ((select e -> 'reporter' from jsonb_array_elements(x) e where e ->> 'id' = r1::text) <> 'null'::jsonb)::int;
  r := r || case when (select e -> 'reporter' ->> 'name' from jsonb_array_elements(x) e where e ->> 'id' = r2::text) is not null
    then E'\nPASS named report: name + class shown' else E'\nFAIL named report has no name' end;
  r := r || case when x::text !~ ('by_user|student_id|' || s1::text) then E'\nPASS no account / student id in nt_reports_list' else E'\nFAIL ids leak in nt_reports_list' end;
  nf := nf + (x::text ~ ('by_user|student_id|' || s1::text))::int;
  x := public.nt_shop(sh1);
  r := r || case when x::text !~ ('by_user|student_id|' || s1::text) then E'\nPASS no account / student id in nt_shop' else E'\nFAIL ids leak in nt_shop' end;
  nf := nf + (x::text ~ ('by_user|student_id|' || s1::text))::int;
  x := public.nt_summary(current_date - 7, current_date);
  r := r || case when x::text !~ s1::text and jsonb_array_length(x -> 'items') = 3 then E'\nPASS nt_summary: 3 failed items, no ids' else E'\nFAIL nt_summary ' || left(x::text, 200) end;
  perform public.nt_report_answer(r2, 'done', 'ตักเตือนร้านแล้ว');
  perform set_config('role', 'postgres', true);
  select count(*) into n from public.notices nt where nt.user_id = s1 and nt.tag = 'nt-answer';
  r := r || case when n = 1 then E'\nPASS answer → notice for the student' else E'\nFAIL notices nt-answer = ' || n end; nf := nf + (n <> 1)::int;
  select count(*) into n from public.notices nt where nt.tag = 'nt-report' and nt.body ~ 'ร้านทดสอบ' and nt.user_id in (hd, ins);
  r := r || case when n >= 2 then E'\nPASS new report → notices for the team' else E'\nFAIL nt-report notices = ' || n end; nf := nf + (n < 2)::int;

  -- switch off
  update private.tk_switch set nutrition = false where id = 1;
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', s1, 'role', 'authenticated')::text, true);
  begin perform public.nt_report_send(jsonb_build_object('id', gen_random_uuid(), 'shop_id', sh2, 'kind', 'dirty'));
    r := r || E'\nFAIL report sent while off'; nf := nf + 1;
  exception when others then r := r || E'\nPASS switch off: student refused'; end;
  perform set_config('request.jwt.claims', json_build_object('sub', ins, 'role', 'authenticated')::text, true);
  begin perform public.nt_board(null); r := r || E'\nFAIL inspector read while off'; nf := nf + 1;
  exception when others then r := r || E'\nPASS switch off: inspector refused'; end;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  perform public.nt_board(null);
  r := r || E'\nPASS switch off: admin can still set up';
  perform set_config('role', 'postgres', true);

  np := (length(r) - length(replace(r, 'PASS', ''))) / 4;
  nf := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  raise exception 'RESULT PASS % FAIL % %', np, nf, r;
end $t$;
