-- กิจกรรม 5ส. (owner, 25 Dec 2026): "เมื่อครูเพิ่มนักเรียนที่เป็น 5ส. ก็ให้เพิ่มอัตโนมัติเลย หากออกจากทีมงาน 5ส. ก็ให้เมนูหายไป"
-- fs_team_save tells a STUDENT account (role parent) when its duties in an active term change: added / removed / areas changed.
-- One push + bell line (private.push_notify, tag fives-team); the page reloads the 5ส. rights on that notice and redraws the menu.
-- Teachers are not notified (not asked). Draft terms send nothing (the menu shows only for the active term).
do $$
declare v_old text := pg_get_functiondef('public.fs_team_save(uuid,uuid,jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old, 'v_was boolean; v_n int := 0;', 'v_was boolean; v_n int := 0; v_before text; v_after text;');
  v_new := replace(v_new, 'delete from public.fs_team where user_id = p_user and term_id = p_term;',
    'v_before := (select string_agg(m.grp, '', '' order by m.grp) from public.fs_team m where m.user_id = p_user and m.term_id = p_term);
delete from public.fs_team where user_id = p_user and term_id = p_term;');
  v_new := replace(v_new, 'perform private.fs_log(''ตั้งทีมงาน'',',
    'if v_role = ''parent'' and exists (select 1 from public.fs_terms t where t.id = p_term and t.status = ''active'') then
v_after := (select string_agg(m.grp, '', '' order by m.grp) from public.fs_team m where m.user_id = p_user and m.term_id = p_term);
if v_after is distinct from v_before then
perform private.push_notify(array[p_user],
case when v_after is null then ''กิจกรรม 5ส.: ออกจากทีมงาน 5ส. แล้ว'' when v_before is null then ''กิจกรรม 5ส.: คุณเป็นทีมงาน 5ส. แล้ว'' else ''กิจกรรม 5ส.: หน้าที่ตรวจเปลี่ยน'' end,
case when v_after is null then ''เมนูตรวจ 5ส. ปิดแล้ว ขอบคุณที่ช่วยดูแลความสะอาด'' else ''ตรวจเขตพื้นที่ '' || v_after || '' · เปิดเมนู ตรวจ 5ส. ได้เลย'' end,
case when v_after is null then ''#/repair/5s'' else ''#/repair/5s/check'' end, ''fives-team'');
end if;
end if;
perform private.fs_log(''ตั้งทีมงาน'',');
  if v_new = v_old or (length(v_new) - length(v_old)) < 600 then raise exception 'fs_team_save: anchor not found'; end if;
  execute v_new;
end $$;
