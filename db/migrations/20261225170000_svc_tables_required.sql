-- Room booking (owner, 25 Dec 2026: "เมื่อมีการจองห้องและเลือก ... จัดโต๊ะ เก้าอี้ บังคับให้แนบไฟล์และรายละเอียดด้วย", chose: only จัดโต๊ะเก้าอี้):
-- a booking with the "tables" service cannot be sent (or stay sent after an edit) without the seating-plan file AND a detail.
-- svc_save now also takes p.layout_file / p.layout_name (a file the caller already uploaded into <id>/layout-…),
-- so the page uploads first and sends once; svc_set_layout stays for removing / replacing.

do $$
declare v_old text := pg_get_functiondef('public.svc_save(jsonb)'::regprocedure); v_new text;
begin
  v_new := replace(v_old, $a$v_tear int; v_n int;$a$, $a$v_tear int; v_n int; v_lay text := nullif(btrim(coalesce(p ->> 'layout_file', '')), '');$a$);
  v_new := replace(v_new, $a$  select * into x from public.svc_bookings where id = v_id;
  v_from := x.status;$a$, $a$  if v_lay is not null then
    if split_part(v_lay, '/', 1) <> v_id::text or split_part(v_lay, '/', 2) !~ '^layout-[0-9a-z-]+\.(pdf|jpg|png)$' or array_length(string_to_array(v_lay, '/'), 1) <> 2
      or not exists (select 1 from storage.objects o where o.bucket_id = 'svc-files' and o.name = v_lay and o.owner = auth.uid()) then raise exception 'ไม่พบไฟล์ผังที่อัปโหลด กรุณาเลือกไฟล์ใหม่'; end if;
    if not exists (select 1 from public.svc_booking_services bs where bs.booking_id = v_id and bs.kind = 'tables') then raise exception 'แนบผังได้เมื่อขอบริการจัดโต๊ะและเก้าอี้'; end if;
    update public.svc_bookings set layout_file = v_lay, layout_name = left(coalesce(nullif(btrim(coalesce(p ->> 'layout_name', '')), ''), 'ผังการจัด'), 200) where id = v_id;
    perform private.svc_log(v_id, 'layout_set', x.status, x.status, null);
  end if;
  select * into x from public.svc_bookings where id = v_id;
  if exists (select 1 from public.svc_booking_services bs where bs.booking_id = v_id and bs.kind = 'tables')
     and ((v_submit and x.status in ('draft', 'needs_revision', 'info_requested')) or x.status in ('pending_review', 'ready_for_approval', 'approved')) then
    if coalesce(btrim((select bs.detail from public.svc_booking_services bs where bs.booking_id = v_id and bs.kind = 'tables')), '') = '' then
      raise exception 'บริการจัดโต๊ะเก้าอี้: กรอกรายละเอียดการจัดก่อนส่ง'; end if;
    if x.layout_file is null then raise exception 'บริการจัดโต๊ะเก้าอี้: แนบไฟล์ผังการจัดก่อนส่ง'; end if;
  end if;
  v_from := x.status;$a$);
  if position('v_lay text' in v_new) = 0 or position('แนบไฟล์ผังการจัดก่อนส่ง' in v_new) = 0 then raise exception 'svc_save: pattern not found'; end if;
  execute v_new;
end $$;
