# ขอใช้รถ / จองห้องประชุม / ประวัติการเปลี่ยนแปลง / ความเร็ว — design (16 Dec 2026)

Owner's request (16 Dec 2026, 4 items + a screenshot of Student Life's "ประวัติการเปลี่ยนแปลง"); approved the same day:
"ส่งกลับให้ผู้จองแก้ แบบที่เหลือใช้ได้ เริ่มทำเลย".

## Why
Fewer steps and less burden for the people who review room bookings, vehicle requests that can be matched / shared sensibly,
general staff seeing only the vehicle facts they need, a faster first page, and one place where admins see what everyone did.

## Approaches considered
- Room approval: (ก) not-ready → back to the requester [picked by the owner], (ข) not-ready → an approver decides, (ค) not-ready → rejected.
- History page: (a) one admin-only RPC that unions the logs that already exist + a new log for admin settings [picked: no copy of data, nothing to keep in sync],
  (b) one new audit table written by triggers everywhere (more writes, would only cover the future).
- Speed: (a) one boot RPC + lazy inventory + program-file cache [picked, same pattern as Student Life app_bundle], (b) cache data in the browser (rejected: personal data must not be kept on the device).

## Decisions
### 1 ขอใช้รถ
1. ตามบันทึกข้อความ (ที่ / เรื่อง), เขต / อำเภอ, จังหวัด are required on submit (form + `veh_save`/submit in the database). Drafts may stay empty.
2. Allocation: busy vehicle / driver is still refused by the exclusion constraint. Shared trip ("ทางผ่าน"):
   the rider's time must lie inside the host trip, seats checked in the DB (as now); the officer's list of hosts is sorted
   same province → same district → others, with seats left. New officer action **`no_car`** ("จัดรถไม่ได้", reason ≥ 3) → status `needs_revision`, requester notified,
   may change time / mode and send again. When a host trip is cancelled / rejected / sent back, its riders go back to `pending_officer`
   (vehicle cleared) and the riders + officers are notified. The form warns when every vehicle is booked in the chosen time.
3. Visibility: everyone (staff) sees on the calendar: requester name, destination (+district / province), time, vehicle. Full detail stays with
   requester, head who signs, driver, officer, deputy, director, admin, executive (unchanged `veh_reads_all`).

### 2 จองห้องประชุม
1. `svc_rooms.cap_min` + existing `capacity` (= max): DOME 1000–4500, HALL 200–500, PETCH 100–200, KAEW 20–40. Over max = refused (DB);
   under min = warning only (call: refusing would leave small meetings without a room). Admin edits both on ตั้งค่าห้องประชุม.
2. Services: `av` งานโสตทัศนูปกรณ์ = mic_sound (ไมโครโฟนและเครื่องเสียง), screen (จอภาพ), photographer (เจ้าหน้าที่ถ่ายภาพ);
   `facility` งานสถานที่ = tables (จัดโต๊ะเก้าอี้ + seating-plan file). Other kinds and units are no longer offered; old bookings still show their labels.
3. Unit `room` gives no opinion any more. Opinion = พร้อม / ไม่พร้อม + note (required when ไม่พร้อม). No checklist, staff count, prep / setup time.
4. All units that the booking uses answered ready and the blocking checks pass → **approved automatically** (no approver step).
   No services → approved on submit when the checks pass. Any ไม่พร้อม → `needs_revision`, back to the requester with the note; on resend
   the units answer again. Approvers / override keep the power to cancel / decide by hand (unchanged functions) but are not a required step.

### 3 Speed
One `tk_boot()` RPC (invoker / checks inside) returns profile, repair roles, tk status, report access, svc settings / rooms / cats / my roles,
veh settings / vehicles / roles. Repair list selects the columns the lists use. Inventory loaded only on its pages (home low-stock count comes from the bundle).
sw.js caches versioned program files (same rules as Student Life: only same-origin GET with `?v=`, never data, skip localhost).
Measure before / after (request count and time to first page).
Limits told to the owner: first visit on a device still downloads the libraries; network and the Supabase compute size decide the floor.

### 4 ประวัติการเปลี่ยนแปลง
`#/sys/log`, sidebar ระบบ, TK-ONE admins only (route lock + DB refuses). `tk_audit(p_from, p_to, p_service, p_q, p_offset)` SECURITY DEFINER,
repair admin only, ≤ 62 days, 100 rows a page, union of: repair_requests.log, svc_audit, veh_requests log, registry_history rows of TK roles,
new `private.tk_admin_log` (switches, maintenance, rooms / vehicles / rules / roles settings). Columns: เมื่อ / ผู้แก้ไข / บริการ / เลขที่ / การกระทำ / รายละเอียด.

## Order
1.1 / 1.2 / 1.4 / 2.1 → 2.2 → 1.3 → 4 → 3. Each: migration + rolled-back role tests, esc(), 375 / 768 / 1280, CLAUDE.md, push.

## Left to the builder
Exact Thai wording, sort and badge styles, which log rows map to which action label.
