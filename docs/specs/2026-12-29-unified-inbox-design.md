# กล่องงานของฉัน (Unified Inbox) — short design

Owner, 29 Dec 2026: "คำขอของฉัน / งานรอฉันอนุมัติ (Unified Inbox) รวมสถานะจากทุกโมดูล … ให้ครูกดดูรอบเดียวรู้เลยว่าเรื่องถึงขั้นตอนไหน หรือให้หัวหน้าฝ่ายกดอนุมัติรวมได้ทันที". Approved way ก ("โอเคร สะดวกเลย"): one signature applied to every request chosen. Order: this first, the unified calendar later (own design).

## Why
Teachers open three pages to follow their requests and ask "ถึงไหนแล้ว"; heads open each request to sign. The page should answer both in one place, and the speed-up is evidence for the executive report.

## Goals
- One page `#/inbox` (old `#/my` opens it) with two tabs:
  - **คำขอของฉัน** — my repair / room (incl. borrowed equipment) / vehicle requests, newest first, filters ยังไม่เสร็จ (default) · ถูกส่งกลับ / ไม่อนุมัติ · ทั้งหมด and by module; each row: module, doc no, title, when, status badge, a step line (dots: done · now · later) and what it waits for.
  - **รอฉันอนุมัติ** — everything waiting on me from the three modules (same rules as the bell). Rows that can be approved in bulk have a tick; select all; "อนุมัติที่เลือก (n)" → one dialog: list of the chosen, optional note for all, one signature (only when a chosen kind needs it) → each request sent one by one through its module's own existing action; a result list (ok / failed with the database's reason).
- Bulk-approvable: repair `pending_approval` (canApprove; signature, no technician picked), room booking `ready_for_approval` with canDecide (no signature), vehicle `pending_head` for me (head_ok, signature) and `pending_deputy` (deputy_ok, signature). Everything else = an "เปิด" link to the request.
- Menu item "กล่องงานของฉัน (n)" at the top of the menu, a "กล่องงาน" app on the home row with the waiting count, and "เปิดกล่องงาน →" on the home card รอคุณดำเนินการ.

## Non-goals / anti-goals
- No SQL, no new rights: every write is the module's existing RPC, which still checks role, scope and the signature file per request. Hiding / showing ticks is convenience only.
- No bulk reject, no bulk assign of technicians or cars (need a choice per request).
- Inventory withdrawal and separate equipment loans have no request flow today; not invented here.
- Must not slow sign-in: uses the lists already loaded (Store.list, Svc.list, Veh.list); no new request until a bulk approval runs.

## Builder's calls (Claude)
- New file js/inbox.js (window.Inbox) with CSS in css/repair.css (prefix ib-); repair.js exports `TK.rep` (canApprove, waitsOnMe, sha256, badge, ST) and routes `inbox` / `my`; svc.js exports `Svc.inbox` (steps, canBulk, approve), veh.js `Veh.inbox` (steps, canBulk, sign).
- One signature blob uploaded as a separate file per request (`sign-ok` / `sign-head` / `sign-dep`), as the single dialogs do. Sequential sends (Apps Script / storage limits, readable progress "2 / 5").
- After the run: reload the three lists once (loadNew / loadList), redraw, show the result dialog.
- Steps: repair ส่งคำร้อง › อนุมัติ › มอบหมายช่าง › ซ่อม › เสร็จ; room ส่งคำขอ › ความเห็นฝ่าย › อนุมัติ › จัดเตรียม › ใช้ห้อง; vehicle ส่งคำขอ › หัวหน้า › จัดรถ › รอง ผอ. › ผอ. › เดินทาง. Rejected / cancelled = grey line + red badge; sent back = step 1 marked.
- Students never see the page (staff only).
- Checks: harness at 375 / 768 / 1280, escape of every value, bulk run with one failing request, no overflow.
