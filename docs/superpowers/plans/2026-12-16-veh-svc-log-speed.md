# Vehicles / rooms / history / speed — implementation plan

> For agentic workers: executed natively (owner said "เริ่มทำเลย"). Steps use `- [ ]`.

**Goal:** the owner's 16 Dec 2026 items 1–4 (see spec).
**Architecture:** each task = one migration (definer RPCs, rolled-back role test) + page change in the module's js, deployed together, ?v= bumped.
**Tech:** plain JS, Supabase Postgres (plpgsql), GitHub Pages.
**Spec:** docs/specs/2026-12-16-veh-svc-log-speed-design.md

## Global constraints
- Definer + `search_path ''` + role check inside + no anon; new tables RLS on, select-only, `zz_readonly_guard`.
- Every DB / user value through `esc()`; `UI.confirm` / `UI.dialog` only; 375 / 768 / 1280 px, nothing wider, main buttons 44 px.
- Rewrite functions from `pg_get_functiondef` with checked `replace()` (raise if the pattern is missing) so nothing else changes.
- No plpgsql variable named like a selected column; every UPDATE has WHERE.

## Review focus
1. Old bookings with removed services / units (catering, room unit opinions) must still open and print. → svc detail page with old kinds (Task 2 test).
2. A booking that is already `ready_for_approval` / `pending_review` when Task 2 ships must not get stuck. → migration re-runs svc_refresh on open bookings.
3. A vehicle rider whose host is sent back / rejected / cancelled must not keep a vehicle. → Task 3 rolled-back test.
4. History page must refuse non-admins in the DB, not just hide the menu. → Task 4 rolled-back test.
5. Boot bundle failing (function missing) must fall back to the old loads. → Task 5 page check with RPC error.

---

### Task 1: required vehicle fields, who-goes-where for everyone, room min / max
**Files:** db/migrations/20261216090000_veh_required_svc_capmin.sql, js/veh.js, js/svc.js
- [ ] veh_action submit: also require memo_ref, district, province (message lists them).
- [ ] veh_calendar: add `requester_name text`, `district`, `province` (drop + create, same grants).
- [ ] svc_rooms.cap_min int (≥0, ≤ capacity); data DOME 1000/4500, HALL 200/500, PETCH 100/200, KAEW 20/40; svc_admin_room stores cap_min; svc_save refuses attendees > capacity (check present in svc_run_checks? if not, add to svc_save submit).
- [ ] Page: required marks + checks on the vehicle form; calendar / upcoming show requester name; room form shows "รองรับ a–b คน", warns under min, blocks over max; admin room editor has cap_min.
- [ ] Rolled-back test: submit without district refused; calendar returns name for a plain teacher; booking over max refused; cap_min > capacity refused.

### Task 2: room services, unit opinions, auto-approve
**Files:** db/migrations/20261216100000_svc_auto_approve.sql, js/svc.js
- [ ] svc_settings.kinds = mic_sound / screen / photographer (unit av, label งานโสตทัศนูปกรณ์) + tables (unit facility, งานสถานที่); units keep old keys for old bookings; svc_save refuses kinds not in the active list (`active` flag per kind, old kinds kept with active false).
- [ ] svc_booking_units: no 'room'; svc_review: readiness ready | not_ready only, note required when not_ready, ignores staff / prep / answers.
- [ ] svc_refresh: blocking checks pass AND every unit's latest opinion for this check_version = ready → approve (same steps as svc_decide approve: confirm holds, status approved, decided_name 'อนุมัติอัตโนมัติ', log, push requester; other overlapping bookings refreshed); any not_ready → needs_revision + message = the note + push requester. No services → approve at submit when checks pass. svc_run_checks: room-unit opinion no longer required.
- [ ] Re-run refresh for bookings in pending_review / ready_for_approval.
- [ ] Page: form service tiles = 4 items under 2 headings; review dialog = 2 choices + note; detail shows "อนุมัติอัตโนมัติ"; approver lists unchanged.
- [ ] Rolled-back test: no services → approved; av ready + facility ready → approved; av not_ready → needs_revision; resend → opinions again; ready_if refused; room unit opinion refused.

### Task 3: vehicle allocation
**Files:** db/migrations/20261216110000_veh_allocation.sql, js/veh.js
- [ ] veh_action: shared requires rider span inside host span; new action `no_car` (officer / admin, pending_officer|pending_deputy, note ≥ 3) → needs_revision, holds cleared, push requester.
- [ ] Trigger after update of status on veh_requests: host leaves (cancelled, rejected, needs_revision) → riders (share_of = host, status pending_deputy | pending_director | approved) back to pending_officer, vehicle / driver / share cleared, officer + rider notified, log.
- [ ] Page: hosts sorted province → district → time, labels "จังหวัดเดียวกัน" / "อำเภอเดียวกัน"; button จัดรถไม่ได้ + reason dialog; form warns when all vehicles are booked in the chosen time (veh_calendar).
- [ ] Rolled-back test: rider outside span refused; no_car → needs_revision; cancel host → rider pending_officer, vehicle null.

### Task 4: history page
**Files:** db/migrations/20261216120000_tk_audit.sql, js/repair.js
- [ ] private.tk_admin_log (at, by_user, by_name, service, action, detail); tk_set_status writes a row; svc / veh admin RPCs already log (svc_audit) or get a row.
- [ ] `tk_audit(p_from date, p_to date, p_service text, p_q text, p_offset int)` → {total, rows:[{at, who, service, doc_no, action, detail}]} 100 a page, ≤ 62 days, repair admin only.
- [ ] Page `#/sys/log` + sidebar link (admins), filters, pager; action labels in Thai.
- [ ] Rolled-back test: teacher 42501, anon none, admin rows from each source.

### Task 5: speed
**Files:** db/migrations/20261216130000_tk_boot.sql, js/repair.js, js/svc.js, js/veh.js, sw.js, index.html
- [ ] Measure: requests + ms to first draw (CDP on the live site, signed out shell + headless harness count).
- [ ] `tk_boot()` returns profile, repair roles, tk status, report access, svc init parts, veh init parts, low-stock count; boot uses it, falls back on error.
- [ ] Repair list: needed columns only; inventory items only on inventory pages / job page.
- [ ] sw.js versioned program-file cache (skip localhost, same-origin `?v=` only).
- [ ] Re-measure, report numbers.
