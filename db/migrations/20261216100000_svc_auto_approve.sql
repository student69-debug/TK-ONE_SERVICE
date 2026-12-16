-- Round 25b (16 Dec 2026, owner): meeting-room services = งานโสตทัศนูปกรณ์ (ไมโครโฟนและเครื่องเสียง, จอภาพ, เจ้าหน้าที่ถ่ายภาพ)
-- + งานสถานที่ (จัดโต๊ะเก้าอี้ + seating-plan file); the room unit gives no opinion; an opinion = พร้อม / ไม่พร้อม + note (required when ไม่พร้อม);
-- every unit ready and no blocking check → approved automatically; any ไม่พร้อม → sent back to the requester (needs_revision).
-- Old kinds stay in the settings with active = false so old bookings still open and print.

-- 1. services and unit names
update public.svc_settings set value = jsonb_build_object(
  'mic_sound', jsonb_build_object('cat', 'mic', 'unit', 'av', 'label', 'ไมโครโฟนและเครื่องเสียง', 'sort', 1),
  'screen', jsonb_build_object('cat', 'screen', 'unit', 'av', 'label', 'จอภาพ', 'sort', 2),
  'photo', jsonb_build_object('unit', 'av', 'label', 'เจ้าหน้าที่ถ่ายภาพ', 'sort', 3),
  'tables', jsonb_build_object('unit', 'facility', 'label', 'จัดโต๊ะเก้าอี้', 'sort', 4),
  'mic', jsonb_build_object('cat', 'mic', 'unit', 'av', 'label', 'ไมโครโฟน', 'active', false),
  'sound', jsonb_build_object('cat', 'sound', 'unit', 'av', 'label', 'เครื่องเสียง', 'active', false),
  'camera', jsonb_build_object('unit', 'media', 'label', 'ถ่ายภาพ', 'active', false),
  'catering', jsonb_build_object('unit', 'catering', 'label', 'อาหารและเครื่องดื่ม', 'active', false),
  'reception', jsonb_build_object('unit', 'reception', 'label', 'รับรองแขก / วิทยากร', 'active', false))
where key = 'kinds';
update public.svc_settings set value = value || jsonb_build_object('av', 'งานโสตทัศนูปกรณ์', 'facility', 'งานสถานที่') where key = 'units';

-- 2. units that must give an opinion: no room unit any more
create or replace function private.svc_booking_units(p_id uuid)
 returns text[] language sql stable security definer set search_path to ''
as $function$
  select coalesce(array(select distinct u from (
    select private.svc_kinds() -> s.kind ->> 'unit' u from public.svc_booking_services s where s.booking_id = p_id) t where u is not null order by 1), '{}') $function$;

do $mig$
declare d text; n text;
begin
  -- 3. svc_save: a switched-off service can't be added (one already on the booking may stay)
  d := pg_get_functiondef('public.svc_save(jsonb)'::regprocedure);
  n := replace(d, 'if jsonb_typeof(s) <> ''object'' or not (v_kinds ? (s ->> ''kind'')) then raise exception ''บริการไม่ถูกต้อง''; end if;',
    'if jsonb_typeof(s) <> ''object'' or not (v_kinds ? (s ->> ''kind'')) then raise exception ''บริการไม่ถูกต้อง''; end if;' || chr(10) ||
    '    if coalesce(v_kinds -> (s ->> ''kind'') ->> ''active'', ''true'') = ''false'' and not exists (select 1 from public.svc_booking_services bs where bs.booking_id = v_id and bs.kind = s ->> ''kind'') then' || chr(10) ||
    '      raise exception ''บริการ "%" ยกเลิกแล้ว'', v_kinds -> (s ->> ''kind'') ->> ''label''; end if;');
  if n = d then raise exception 'svc_save pattern not found'; end if;
  execute n;

  -- 4. svc_review: only พร้อม / ไม่พร้อม + note; staff / prep / checklist / setup fields are ignored
  d := pg_get_functiondef('public.svc_review(uuid,text,jsonb)'::regprocedure);
  n := replace(d, 'if coalesce(p ->> ''readiness'', '''') not in (''ready'', ''ready_if'', ''not_ready'') then raise exception ''เลือกความพร้อม''; end if;',
    'p := jsonb_build_object(''readiness'', p ->> ''readiness'', ''note'', p ->> ''note'');' || chr(10) ||
    '  if coalesce(p ->> ''readiness'', '''') not in (''ready'', ''not_ready'') then raise exception ''เลือก พร้อม หรือ ไม่พร้อม''; end if;');
  n := replace(n, 'raise exception ''ระบุเงื่อนไข / เหตุผล''', 'raise exception ''ระบุความเห็น / เงื่อนไข / ความเสี่ยง เมื่อไม่พร้อม''');
  if n = d or position('ready_if' in n) > 0 then raise exception 'svc_review pattern not found'; end if;
  execute n;
end $mig$;

-- 5. svc_refresh: decide by itself
create or replace function private.svc_refresh(p_id uuid)
 returns integer language plpgsql security definer set search_path to ''
as $function$
declare v_n int; b public.svc_bookings; v_bad text; c text; o uuid;
begin
  v_n := private.svc_run_checks(p_id);
  select * into b from public.svc_bookings where id = p_id;
  if b.status not in ('pending_review', 'ready_for_approval') then return v_n; end if;
  -- a unit said ไม่พร้อม → back to the requester with the units' notes
  select string_agg(coalesce(u.value #>> '{}', r.unit) || ': ' || coalesce(r.note, '-'), ' · ' order by r.unit) into v_bad
    from public.svc_reviews r left join lateral jsonb_each(private.svc_units()) u on u.key = r.unit
    where r.booking_id = p_id and r.check_version = b.check_version and r.readiness = 'not_ready';
  if v_bad is not null then
    update public.svc_bookings set status = 'needs_revision', message = left('ฝ่ายแจ้งว่ายังไม่พร้อม · ' || v_bad, 1000), updated_at = now() where id = p_id;
    update public.svc_holds set state = 'released' where booking_id = p_id;
    perform private.svc_log(p_id, 'auto_revise', b.status, 'needs_revision', left(v_bad, 1000));
    begin perform private.push_notify(array[b.requester_id], 'จองห้องประชุม: ส่งกลับให้แก้ไข (ฝ่ายแจ้งว่ายังไม่พร้อม)', b.doc_no || ' · ดูความเห็นแล้วแก้ไข / ส่งใหม่', '#/repair/svc/r/' || p_id, 'svc-revise'); exception when others then null; end;
    return v_n;
  end if;
  if v_n > 0 then
    if b.status = 'ready_for_approval' then
      update public.svc_bookings set status = 'pending_review', updated_at = now() where id = p_id;
      perform private.svc_log(p_id, 'gate_fail', 'ready_for_approval', 'pending_review', 'ผลตรวจเปลี่ยน มีปัญหาที่ต้องแก้');
    end if;
    return v_n;
  end if;
  -- every opinion is in and nothing blocks → approve (same locks as svc_decide)
  if b.room_id is not null then perform pg_advisory_xact_lock(hashtext('svc_room:' || b.room_id)); end if;
  for c in select distinct cat_id from public.svc_holds where booking_id = p_id and cat_id is not null order by 1 loop
    perform pg_advisory_xact_lock(hashtext('svc_cat:' || c));
  end loop;
  v_n := private.svc_run_checks(p_id);
  if v_n > 0 then return v_n; end if;
  begin
    update public.svc_holds set state = 'confirmed' where booking_id = p_id and state = 'tentative';
  exception when exclusion_violation then
    perform private.svc_log(p_id, 'gate_fail', b.status, b.status, 'ห้องถูกอนุมัติให้กิจกรรมอื่นพร้อมกัน');
    return 1;
  end;
  update public.svc_bookings set status = 'approved', decided_by = null, decided_name = 'อนุมัติอัตโนมัติ (ความเห็นครบ)', decided_at = now(), decision_note = null,
    override = false, message = null, updated_at = now() where id = p_id;
  perform private.svc_log(p_id, 'auto_approve', b.status, 'approved', null);
  begin perform private.push_notify(array[b.requester_id], 'จองห้องประชุม: อนุมัติแล้ว', b.doc_no || ' · ' || left(b.title, 60), '#/repair/svc/r/' || p_id, 'svc-approved'); exception when others then null; end;
  for o in select distinct h2.booking_id from public.svc_holds h1 join public.svc_holds h2 on h2.booking_id <> h1.booking_id and h2.span && h1.span
      and (h2.room_id = h1.room_id or h2.cat_id = h1.cat_id) join public.svc_bookings ob on ob.id = h2.booking_id
    where h1.booking_id = p_id and ob.status in ('pending_review', 'ready_for_approval') loop
    perform private.svc_run_checks(o);
  end loop;
  return 0;
end $function$;
revoke all on function private.svc_refresh(uuid) from public, anon, authenticated;

-- 6. bookings already waiting follow the new rules
do $mig2$
declare r record;
begin
  for r in select id from public.svc_bookings where status in ('pending_review', 'ready_for_approval') order by submitted_at loop
    perform private.svc_refresh(r.id);
  end loop;
end $mig2$;
