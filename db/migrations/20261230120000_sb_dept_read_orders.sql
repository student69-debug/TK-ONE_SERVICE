-- งานสารบรรณ (owner, 30 Dec 2026): (4) "สิทธิ์ที่จะดูหรือดำเนินการแยกตามฝ่าย โดยให้ธุรการเป็นหลัก" → the department head and deputy
-- (sb_people dept_head / dept_deputy) read their own department's entries like the department clerk; numbering stays with the central clerk.
-- (6) "หากไม่ใช่เรื่องลับ ให้เปิดได้ คำสั่งเปิด ประกาศเปิดได้" → every staff member reads numbered (or cancelled) คำสั่ง / ประกาศ that are
-- not secret; their files follow (the sb-files read policy checks sb_entries under the caller's RLS). History (notes of the
-- clerk's back-and-forth) stays with the people who could read the entry before.
alter policy "sb entries read" on public.sb_entries using (
  (select coalesce(private.is_staff(), false)) and (
    requester_id = (select auth.uid())
    or (select private.sb_clerk())
    or (select private.my_role()) = 'executive'
    or dept in (select private.sb_my_depts(array['dept_clerk', 'dept_head', 'dept_deputy']))
    or (reg = 'in' and id in (select private.sb_routed_ids()))
    or (reg in ('order', 'ann') and doc_no is not null and status in ('numbered', 'cancelled') and not coalesce(secret, false))));

alter policy "sb history read" on public.sb_history using (
  (entry_id is not null and entry_id in (select e.id from public.sb_entries e where
      e.requester_id = (select auth.uid())
      or (select private.sb_clerk())
      or (select private.my_role()) = 'executive'
      or e.dept in (select private.sb_my_depts(array['dept_clerk', 'dept_head', 'dept_deputy']))
      or (e.reg = 'in' and e.id in (select private.sb_routed_ids()))))
  or (entry_id is null and ((select private.sb_main()) or (select private.sb_admin()))));
