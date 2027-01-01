# THK-Repair — ระบบแจ้งซ่อมอาคารสถานที่ (handoff notes)

Read this first. It is the full record of what the owner (the user) asked for and decided, what exists, and how to work on it.
Written 8 Dec 2026 for the person (and their Claude Code) taking over this site. UI text is Thai; notes are English.

## What it is

- A web form that replaces the paper "ใบคำร้องขอดำเนินการซ่อมงานอาคารสถานที่และงานสาธารณูปโภค" of
  โรงเรียนธรรมศาสตร์คลองหลวงวิทยาคม: request → on-screen signed approval → technician → result → A4 print, every step logged.
- Live: https://student69-debug.github.io/TK-ONE_SERVICE/ (repo renamed from THK-Repair on 16 Dec 2026; the old /THK-Repair/ link forwards here since 17 Dec 2026 (repo student69-debug/THK-Repair = forward-only, see Round 29)) — GitHub Pages, branch `main`, folder root, `.nojekyll`. **A push to `main` is the deploy** (≈1 minute).
- Repo: https://github.com/student69-debug/TK-ONE_SERVICE (**public**: never commit student / staff data, spreadsheets, secrets, PDFs of real forms).
- Plain HTML / CSS / JS, no build, no npm. Files:
  - `index.html` — shell (sidebar, top bar, bell), script / css links with a `?v=` stamp.
  - `css/styles.css`, `js/ui.js` — **copied from Student Life** (design system: navy #111770, red #C70E14, Kanit / Sarabun; `UI.esc`, `UI.dialog`, `UI.confirm`, `UI.paginate`, `UI.numAttrs`, `UI.shrinkImage`…). The header comment says from which Student Life commit. Keep them in step by hand when Student Life changes them.
  - `css/repair.css` — this site's own styles. `js/config.js` — Supabase URL + **publishable** key only.
  - `js/repair.js` — everything else: Store (data), pages, dialogs, signature pad (copied from Student Life leave.js), A4 print, bell, 60 s refresh.
  - `img/` — logo (see below). `db/migrations/` — copies of the SQL that created the database part (see "Database").
  - `docs/specs/2026-12-08-thk-repair-design.md` — the design (one difference: roles live in table `repair_roles`, not `profiles.app_access`).

## The owner's instructions and decisions (8 Dec 2026, in order)

1. Sent a long "MASTER PROMPT — THK REPAIR & INVENTORY MANAGEMENT SYSTEM" (repair + inventory + procurement, Google Sheets + Apps Script backend).
   Claude advised against Sheets / Apps Script (no real permissions, slow, quotas, no row locking) and to use the school's existing Supabase.
2. "ถ้าแยกสามารถใช้ฐานข้อมูลที่เรามีเลยได้ไหม" → yes: **a separate website, the same database and the same staff accounts as Student Life**.
3. "เริ่มออกแบบได้เลย ชื่อ เว็บ THK-Repair" + asked whether GitHub costs extra → no: GitHub Pages on a public repo is free.
4. "นั้นทำเลย" → build **phase 1 = repair only**, without waiting for the paper form or the real approval order.
   Order of phases: **repair → inventory → procurement** (each gets its own design before building).
   Everything not decided by the owner is marked **(call)** in the design doc and may be changed.
5. The owner created the GitHub repo and turned on Pages (main / root) themself.
6. Sent a "GeneralAffairs" logo picture: "ใช้รูปนี้กับเว็บที่ทำล่าสุด" → done (see Logo).
7. "ช่วยจดคำสั่งทุกอย่างไว้ใน CLAUDE.md … จะให้ผู้ดูเรื่องนี้หรือเว็บนี้ไปทำต่อ" → this file.

Still waiting on the owner: **a photo of the paper repair form** and **the real approval order** (e.g. หัวหน้าอาคาร → รองผู้อำนวยการ?) — then adjust the print and the steps.

## How it works

- **Sign-in is shared with Student Life** (https://student69-debug.github.io/Student-Affairs---Thk/): same github.io origin, same Supabase auth storage
  (`sa-remember` = 1 → localStorage, 0 → sessionStorage; copied from Student Life store.js — keep it identical or people get signed out).
  No sign-up here: "ยังไม่มีบัญชี / ลืมรหัสผ่าน: ทำที่ Student Life". Every approved Student Life staff account may file a request.
  **Sign-in page = the Student Life look** (owner, 8 Dec 2026, screenshot of the Student Life form: "เปลี่ยนหน้า login ให้เป็นแบบในภาพ ใช้ลิ้งค์เดิม"):
  `signInScreen` / `forgotScreen` / `authPage` in repair.js reuse Student Life's CSS (`.auth-side`, `.auth-form`, `.input-ic`, `.auth-remember`,
  `.auth-google`, `.lang-switch`; `.auth-solo` in repair.css = no left picture panel). TH / EN (`LT`, localStorage `sa-lang`, shared with Student Life),
  password eye, "จดจำฉัน 30 วัน" writes `sa-remember` (same switch Student Life reads), forgot password = `resetPasswordForEmail` with redirect to
  Student Life (its "set a new password" screen). No student tab (staff only) — **replaced 27 Dec 2026 (owner): tabs ครู / บุคลากร | นักเรียน, see Round 70**; "สมัครใช้งาน" / "ไปที่ Student Life" link to Student Life.
- **Roles** (table `public.repair_roles`, any mix per person): `approver` (ผู้อนุมัติ), `technician` (ช่าง), `admin` (ผู้ดูแลระบบแจ้งซ่อม).
  **THK-Repair admins are its own, apart from Student Life (owner, 8 Dec 2026: "แยก admin กับ แอพ student life")**: only `repair_roles` counts;
  a Student Life admin has no repair power unless given a role here. A repair `admin` counts as every role (approver, technician, storekeeper)
  in `private.repair_has`. Roles are set on **ผู้ใช้และสิทธิ์** (repair admins only; staff list via `repair_staff_list()` because profiles are
  readable only by Student Life admins) → tick → บันทึก in the row. The last repair admin cannot be removed. First admin: staff-1@example.invalid
  (migration `20261208150000_repair_admin_separate.sql`, applied 8 Dec 2026, 16 rolled-back checks PASS).
- **Flow / statuses:** draft (ร่าง) → pending_approval (รออนุมัติ) → approved (รอมอบหมายช่าง) or rejected → assigned → in_progress ⇄ waiting_procurement (รอจัดซื้อ / อะไหล่) → completed; cancelled (requester, before approval).
  - Submit needs the requester's on-screen signature; the DB issues the number `<AIR|ELEC|PLUMB|PLACE>-<พ.ศ.>-0001` (per category per Buddhist year, row-locked counter, never duplicated).
  - Approve = an approver, not their own request, with an on-screen signature (+ its sha256); the first one wins. Reject needs a reason.
  - Assign only to someone with the technician role. Done needs work note, result (fixed / partial / not_fixed), materials (≤50 rows: name, qty, unit, cost), cost, after photos (≤5), technician signature.
  - Every step appends to `log` (who, when, note). Nothing is ever deleted (cancel only).
- **Pictures** (request photos ≤5, after photos, three signatures): private bucket `repair-files`, path `<request id>/<kind>-<ts>.jpg`, shown through signed links; never data URLs in rows.
  Copied to the school Google Drive folder "เก็บรูปภาพในระบบ" as `แจ้งซ่อม/<พ.ศ.>/<doc_no>/<file>` by Student Life's `drive-sync` (the page calls it after upload; a 15-minute cron retries anything missing).
- **Notifications:** `private.push_notify` (Student Life's bell inbox + Web Push): submit → approvers, approve / reject → requester, assign → technician, done → requester + approvers.
  Text is generic + doc_no, link `#/repair` → Student Life's main.js forwards that route to `../THK-Repair/` (Student Life commit 4d8b082).
- **Pages** (hash routes): `#/` หน้าแรก (cards + waiting on me + my latest) · `#/new`, `#/edit/<id>` form · lists mine / approve / work / all with filters ·
  `#/r/<id>` detail with the step buttons + history + print · ผู้ใช้และสิทธิ์ (admin) · bell = items waiting on me. Data refreshes every 60 s while open.

## Database (Supabase project `rkgieumuwmsfjczradir`, shared with Student Life)

- Created by `db/migrations/20261208120000_repair_app.sql` (run by the owner in the Supabase SQL Editor on 8 Dec 2026)
  and `20261208130000_repair_tables_select_only.sql` (revokes the default insert / update / delete that Supabase grants to `authenticated` on new tables).
  The master copies live in the owner's private folder `D:\Ai\claude\db\migrations\` (local git); the copies here are for reading.
- Tables: `public.repair_requests` (all columns nullable after the core ones, so later additions don't break), `public.repair_roles`, `private.repair_counters`.
  RLS on, **select only** for `authenticated`, nothing for `anon`, Student Life's `zz_readonly_guard` trigger on both public tables (executive accounts are read-only).
  Read = own request, the assigned technician, any repair role, Student Life admin, executive.
- Writes only through SECURITY DEFINER RPCs with `search_path ''`, each re-checking role + status with `for update`:
  `repair_save(p jsonb)`, `repair_action(p_id uuid, p_action text, p jsonb)` (cancel | approve | reject | assign | start | wait | resume | done),
  `repair_people()` (for the assign picker), `repair_set_roles(p_user uuid, p_roles text[])` (Student Life admin; logged to registry_history 'สิทธิ์ระบบแจ้งซ่อม').
  Helpers: `private.repair_has(role)`, `repair_log`, `repair_file_mine`, `repair_staff`, `repair_upload_ok(name)` (storage upload policy by step).
- Drive: a `repair-files` branch in `public.drive_sync_target` + the bucket in `private.drive_retry_list`. The drive-sync edge function SOURCE lists `repair-files` in BUCKETS
  but the deployed version (v11) was **not redeployed** — direct copies from the page are refused, the 15-minute retry copies them. Redeploy drive-sync to make copies immediate.
- Security check: section 64 of the owner's `D:\Ai\claude\security\security-check.sql` (11 checks, all PASS rolled back on 8 Dec 2026). Advisors: only the accepted kinds.
- **Never put an array into `profiles.app_access`** (Student Life's `log_staff_profile` casts every value `::boolean` and would fail). **Never name a plpgsql variable like a column it selects.**
  PostgREST runs with safeupdate: every UPDATE needs a WHERE, even inside a definer function.

## Rules that apply here (the owner's standing rules from Student Life — same school, same people)

1. **Security on every change, page-only too:** every value from the DB or a user goes through `esc()` before it goes into HTML; no keys / secrets / personal data in code or commits;
   hiding a button is never the protection — the database must refuse. New tables: RLS on, policies `to authenticated`, revoke default write grants, `zz_readonly_guard` trigger.
   New RPCs: SECURITY DEFINER + `search_path ''` + check role inside + no `anon`. Test each role in a rolled-back transaction. Only the publishable key in the site.
2. **Responsive every time, even a colour change:** check 375, 768 and 1280 px — page never wider than the screen, no button outside it, main buttons 44 px on phones; dialogs = `UI.dialog` (full-screen sheet on phones, ✕ always visible, never closes on an outside tap); no `confirm()` / `alert()` / `prompt()` — use `UI.confirm`.
3. **Number fields** use `UI.numAttrs(kind)` (phone = 10 digits from 0).
4. **Pictures and uploaded documents** go to a private bucket + Google Drive copy, never inside a table row. Printed forms are drawn from data, not stored.
5. **The bell:** anything waiting on a person appears in the bell + a Web Push with a generic text (no names of students).
6. **Performance:** no request per row, select only needed columns, no new timers outside the existing 60 s refresh, index every new foreign key / filter column.
7. **Every css / js / image link in `index.html` carries `?v=<stamp>`, all the same value; bump it on every change** (Pages caches 10 min). Current: `?v=20261216c` (manifest.webmanifest icons and `V` in sw.js still say f: bump them only when those files change; the form's logo link in `formHtml` says g).
8. After each change: `node --check js/repair.js`, check the widths, commit with a clear message, `git push`, wait ~1 min, open the live URL, tell the owner to press **Ctrl+F5**.
   A DB change = a new migration file (`<yyyymmddhhmmss>_<name>.sql`) here and in the owner's `D:\Ai\claude\db\migrations\`, applied in Supabase.
9. Never print personal data to the chat; never read the School Connex password sheet ("รหัส") of the advisor spreadsheet.

## Testing tips

- Headless Chrome with `--virtual-time-budget` hangs on `sb.auth.getSession()` when the site is served from localhost (Student Life does the same) — a test artifact.
  Locally, test with a fake `window.supabase` (in-memory lists) or test the live github.io URL. Headless windows are ≥500 px wide: test 375 px inside an iframe.
- Signed out, the live page shows the sign-in card (checked 8 Dec 2026 at 500 px with the new logo).

## Logo (8 Dec 2026)

"GeneralAffairs" logo sent by the owner (original not in the repo). `img/favicon.png` 64 px, `img/apple-touch-icon.png` 180 px, `img/logo.png` 256 px =
the emblem only (word mark cut off, white margin; used in the sidebar circle and the print header); `img/logo-full.png` 400×317 = the whole logo on the sign-in card.
Made with PowerShell System.Drawing (no Pillow on the owner's PC). Commit a85e829.

## Phase 2: คลังพัสดุ (8 Dec 2026, evening)

Owner: "ทำต่อ" → chose phase 2 (inventory); answers: **materials / spare parts only** (no ครุภัณฑ์ register), **technicians withdraw by
themselves** for their own assigned job, **an Excel list of the current stock exists** (to be imported by the storekeeper / admin in the browser,
never through the chat); then "ทำหน้าเว็บคลังพัสดุต่อเลย". Design: `docs/specs/2026-12-08-thk-inventory-design.md`.

- **Database** `db/migrations/20261208140000_inventory_app.sql` — **installed on the real project 8 Dec 2026** (it was found already in place,
  run from the SQL Editor, so it is not in `supabase_migrations.schema_migrations`; catalog checked = identical to the file). After install
  `db/tests/inventory_check.sql` (without the migration part) = 26 / 26 PASS rolled back, 0 rows left; security advisors = only the accepted
  kinds (definer RPCs for authenticated, `private.inv_counters` RLS without policy = no access by design; no new anon function). Contents:
  - role **`storekeeper`** (เจ้าหน้าที่พัสดุ) added to `repair_roles` (check constraint + `repair_set_roles` + Thai label); `private.inv_keeper()` = storekeeper or repair admin.
  - `public.inv_items` (code `<AIR|ELEC|PLUMB|PLACE|GEN>-nnnn` from `private.inv_counters`, name + unit unique case-insensitive, min_qty, qty, avg_cost, active)
    and `public.inv_moves` (kind in / out / return / adjust, signed qty, unit_cost, qty_after, request_id, ref, note, by). Select only for
    authenticated; read = any repair role, Student Life admin, executive; ordinary staff 0 rows; `zz_readonly_guard` on both; nothing for anon.
  - Writes only via `inv_item_save(p)`, `inv_move(p)`, `inv_import(rows)` (definer, `search_path ''`), all through `private.inv_apply`:
    item row locked, **stock never below 0**, moving average cost on receipts, every move logged, one push "พัสดุใกล้หมด" to storekeepers
    (else admins) when an item first drops to its minimum. in / adjust / general withdrawal / import = storekeeper or admin;
    out / return for a job = its assigned technician (assigned / in_progress / waiting) or storekeeper / admin (also approved);
    return ≤ what that job took; adjust needs a reason; import = all rows or nothing (≤ 3,000), matched by name + unit, stock set by one 'adjust' move.
  - Nothing is ever deleted: an item is switched off (`active` false), its history stays.
- **Site** (js/repair.js, css/repair.css, `?v=20261208c`): menu **คลังพัสดุ** (`#/inv`, anyone with a repair role): cards (รายการ / ใกล้หมด / หมด / มูลค่า)
  → tabs รายการพัสดุ (search, type, show switched-off) · ความเคลื่อนไหว (one month, kind filter) · รายงานประจำเดือน (received / used value,
  per type, top 10 used, jobs) + CSV exports; item dialog (details, history 200, buttons รับเข้า / เบิกใช้ทั่วไป / ปรับยอด / แก้ไข for keepers);
  Excel import dialog (template download, preview: ready / new / existing / bad rows / duplicate names / blank; header found in the first 10 rows,
  aliases in `ALIAS`). Job page: card "พัสดุที่เบิกใช้ในงานนี้" (net use per item, value, history) with เบิกพัสดุ / คืนพัสดุ; the close-job form
  fills "วัสดุที่ใช้" and the cost from the net withdrawals (editable; free rows for things bought on the spot). Bell + home card: low stock for keepers.
  Roles page: column เจ้าหน้าที่พัสดุ. Items load at sign-in for repair-role holders (≤ 3,000 rows); moves only per item / job / month;
  the 60 s refresh reloads items only on `#/inv` or a job page. Before the migration the site still works (items list empty).
  Also fixed: the number cards' classes (`stat-ic`, `stat-label`, `stat-val`, `tone-*`) had no CSS — phase-1 home cards were unstyled.
- **Checked:** headless Edge with a fake database (made-up data) at 375 (iframe) / 768 / 1280 px: 13 pages and dialogs, no JS error,
  page never wider than the screen, no button outside it; screenshots looked right; submit payloads (job withdrawal, adjust needs a reason)
  and the Excel parser (header row 3, commas, 2 decimals, type words, missing unit / word as number refused, duplicates, blank rows).
  `node --check` not run (no Node on this PC); the browser loaded the file without errors.
- **Not tried:** real accounts, a real Excel file, a real push. **Not built:** item photos, barcodes / QR, several stores, lots / expiry,
  purchase requests (phase 3 will start from the low-stock list).
- **Shipped 8 Dec 2026:** DB installed (above); site pushed as commit af6a998 (`?v=20261208c`, live checked). Git for Windows 2.56 was installed
  on this PC (`C:\Program Files\Git\cmd\git.exe`, not on PATH in the Claude shell); the GitHub sign-in is stored by Git Credential Manager
  (the first push had to run in a normal PowerShell window: the Claude shell sets GCM_INTERACTIVE=never). This folder is not a git checkout
  (downloaded zip): the working clone was made in a temporary folder — clone again before the next change.
  **Still for the owner:** tick เจ้าหน้าที่พัสดุ for someone on ผู้ใช้และสิทธิ์, then import the Excel list from that account in the browser;
  copy the migration to `D:\Ai\claude\db\migrations\` and add a section for it to `security/security-check.sql` (not on this PC).

## Installable app + Web Push (8 Dec 2026, owner: "WebApp ในลักษณะของ Progressive Web App … แจ้งซ่อมผ่านมือถือปุ๊บ ทั้งมือถือและ Computer ของแอดมิน ผู้อนุมัติก็จะเด้งเตือนทันที … แอดมินเปลี่ยนสถานะงานซ่อม ผู้แจ้งก็ได้แจ้งเตือนกลับ")

- **Push pipe = Student Life's**: `private.push_notify(users[], title, body, url, tag)` writes `public.notices` (own-read RLS) and queues a push; edge function push-send delivers
  to every device in `public.push_subs` of that person. THK-Repair registers its OWN devices with the same RPCs (`push_public_key`, `push_subscribe`, `push_test`).
- **Migration repair_push** (db/migrations/20261208160000_repair_push.sql, applied; rolled-back test 10/10 PASS): `private.repair_staff(role)` = that role or a repair admin
  (no Student Life admin fallback); every repair notice links `'#/repair/r/<id>'` (low stock `'#/repair/inv?low=1'`); submit title says ด่วน / ด่วนมาก by urgency and the body has
  doc no + item; the requester is now also told when a technician is assigned (repair-assigned-req) and when work resumes (repair-resumed). Who is told: submit → approvers + repair
  admins; approve / reject / start / wait / done / admin cancel → requester; assign → technician + requester; low stock → storekeepers.
- **Site:** `manifest.webmanifest` (standalone, scope ./, theme #111770, img/icon-192 / icon-512 = logo.png on white, made with System.Drawing), `sw.js` (scope /THK-Repair/:
  no file / page / data cache; push → notification + badge +1 in the shared 'sa-badge' cache; test push reworded to THK-Repair; tap → `#/repair…` opens THK-Repair at
  `#/r/<id>` / `#/inv?…`, any other `#/…` (Student Life notices reach this device too) opens Student Life), `js/push.js` (copied from Student Life: register / state /
  enable / slot / fillAll / badge; states framed / ios-not-installed / denied / unsupported / on / off; Brave hint), repair.js: `Push.register()` at boot, `Push.slot()` on the home
  page ("เปิดการแจ้งเตือน" line, hidden once on), bell section "ที่ได้รับล่าสุด (30 วัน)" = `Store.loadNotices()` (own notices with tag repair% / inv-low, 15 newest), unread
  = after `localStorage rp-bell-seen:<uid>` (set when the bell is opened; deliberately NOT notices_seen(), which would mark Student Life notices read too), toast for new ones
  on the 60 s refresh, `Push.badge(n)`; links mapped by `noticeHref` (anything else → `#/`).
- **iPhone:** only after "เพิ่มไปยังหน้าจอโฮม" and opening from that icon (iOS 16.4+). Android / computers: Chrome / Edge ask directly.
- Checked headless with a fake database at 375 / 768 / 1280: nothing wider than the screen, bell links mapped, a `javascript:` url → `#/`, notice text escaped.
  **Not tried: a real push to a real phone / computer, the install prompt, the service worker live.** Student Life's own bell also lists repair notices; a tap there opens
  THK-Repair's home (Student Life's `#/repair…` forward drops the path).
## Request form + printed form follow the school's own (8 Dec 2026, owner sent the Google Form "แบบบันทึกแจ้งซ่อม งานอาคารสถานที่และงานสาธารณูปโภค" as PDF + a filled paper form "ใบคำร้องขอดำเนินการซ่อมงานอาคารสถานที่ และงานสาธารณูปโภค": "ปรับหน้าแจ้งซ่อมใหม่ ให้เป็น enum list เลือกรายการ และปรับไฟล์ pdf ที่ส่งออกมา ใช้ตามแบบฟอร์มที่แนบ")

- **Form (`form()` in repair.js)** = the Google Form's questions in its order: อีเมล (from the account, read only), ชื่อผู้แจ้ง (read only), **หัวหน้าอาคาร/งาน** (select `HEADS`, 13 names
  as in the Google Form), **ตำแหน่ง** (`POSITIONS`, 5), เบอร์มือถือ (10 digits), **ฝ่ายบริหาร/กลุ่มสาระฯ/งาน** (`DEPTS`, 21), รายการที่ประสงค์ให้ซ่อม, รูปภาพแจ้งซ่อม (≥ 1, ≤ 5),
  หมายเลขครุภัณฑ์, หมายเลขห้อง (outside = 000), **อาคาร** (`BUILDINGS`, 11), บริเวณสถานที่, ลักษณะการชำรุด, + our own ประเภทงาน (doc numbering / work head) and ความเร่งด่วน,
  signature, and the Google Form's "เข้าใจดังนี้ … รับทราบ" tick (page only, not stored). The Google Form's day / month questions are not asked: the submit time is the date.
  Lists are constants at the top of repair.js (`opts()` keeps an old saved value that left the list). Position / phone / department / head are remembered per device (`rp-me`).
  Drafts save without the required answers; send checks them in the page and in the database.
- **Migration repair_form_fields** (db/migrations/20261208170000_repair_form_fields.sql, applied; rolled-back test 6/6 PASS): column `building_head` (≤ 100);
  repair_save stores it and on submit requires building head, position, phone, department, building, room and ≥ 1 photo (presence + length only; the lists are not checked in the DB).
- **Print (`formHtml(x)` + css `.rq2`)** = the paper form: doc no box top right, logo, underlined title, วันที่ / เดือน / พ.ศ. of the submit (Bangkok), เรียน ผู้อำนวยการ…,
  ข้าพเจ้า … ตำแหน่ง … เบอร์ … ฝ่าย …, two-column table (item + type + first photo | ครุภัณฑ์, ห้อง, อาคาร, บริเวณ, อาการ), ลงชื่อ ผู้ขอรับบริการ (signature + name, "DR : dd/mm/yyyy hh:mm:ss")
  and หัวหน้าอาคาร/งาน (blank line + chosen name — the head does not sign in the system), รายงานผล (work note, result, materials, cost), หัวหน้างาน `WORK_HEAD[category]`
  (done / assigned technician's signature + name), ความเห็นรองผู้อำนวยการ ☐ อนุมัติ / ☐ ไม่อนุมัติ + approver's signature, name (`DEPUTY[0]` when not yet approved) and
  "รองผู้อำนวยการ กลุ่มบริหารทั่วไป", หมายเหตุ ๑–๒; after-photos on a second page. Checked: Edge print-to-PDF = 1 A4 page with sample data.
  **(call)** WORK_HEAD texts for AIR / PLUMB / PLACE and the fixed deputy name are Claude's guesses from the one example (ELEC); the sample's work-head person
  (named on the paper) is not printed — the technician who closed the job is. Change the constants if the owner says otherwise. Note: never name a class `.grid` inside the print (styles.css `.grid` = the card grid).
- **Round 2, the same day (owner: building auto-fill, no student choices, TH Sarabun, school logo, signature layout, file name; ?v=20261208h):**
  choosing หัวหน้าอาคาร/งาน fills อาคาร (`HEAD_BUILDING`: the code in brackets → อ.1–อ.9 = อาคาร n, อ.ชค = อาคารชั่วคราว, โรงฝึกงาน, ส่วนกลาง = นอกอาคารเรียน;
  still editable); ตำแหน่ง has no นักเรียน and the department list has no นักเรียนอาสาตัวแทน (old saved values still show through `opts()`).
  Print: font **TH Sarabun New 16pt, all black** — the two .ttf files are bundled in `fonts/` (copied from this PC's installed fonts; SIPA's free Thai national font,
  redistribution allowed) and loaded only by `.rq2` (printForm waits for `document.fonts.load`); logo = the school emblem `img/school-logo.png` (240 px, from the
  picture the owner sent); the requester block is laid out like the head's: ลงชื่อ ……(signature)…… ผู้ขอรับบริการ / (name) / DR : dd/mm/yyyy hh:mm:ss.
  **PDF file name** = `pdfName(x)` = "<requester name> dd_mm_yyyy hh_mm_ss" (Bangkok time of sending, CE year, like the school's old files), set as document.title
  while printing (Chrome / Edge "Save as PDF" uses it; restored on afterprint). Checked: Edge print-to-PDF = 1 A4 page in THSarabunNew; 13 / 13 heads map to the
  right building. Not checked: Safari / iPhone print (they may ignore the title for the file name).

- **Round 3 (8 Dec 2026, ?v=20261208j):** department list splits "ฝ่ายบริหารงานบุคคลและกิจการนักเรียน" into **ฝ่ายบริหารงานบุคคล** and **ฝ่ายบริหารกิจการนักเรียน**
  (requests already saved with the old name keep it: `opts()` shows it); **one repair photo only** ("อัปโหลดรูปภาพการแจ้งซ่อม 1 รูป"): the picker takes one file, a new
  pick replaces the old, an older draft keeps its first photo. The database still accepts up to 5 (repair_save) — page-only limit, not security-relevant.

- **Round 4 (8 Dec 2026, ?v=20261208k):** no dotted lines on the print any more except under the work report (`dot(v, w, 'keep')`); the date values (day / month / พ.ศ.) and
  the names in signature brackets are centred in their spaces; the หมายเหตุ ๑–๒ footer is removed; **work head per type of job** (`WORK_HEAD` = [name, title]):
  AIR <ชื่อใน tk_org> (เครื่องปรับอากาศ), ELEC <ชื่อใน tk_org> (อุปกรณ์ไฟฟ้า) — spelt as on the school's own form; the owner typed "<สะกดต่าง>" this time,
  PLUMB <ชื่อใน tk_org> (น้ำและประปา), PLACE <ชื่อใน tk_org> (วัสดุอุปกรณ์); shown under the job-type chips in the form ("หัวหน้างาน: …") and printed in brackets
  on the work-head line, which now has no signature picture (signed with a pen; the technician's own signature is still on the request page, not on the form).
  Signatures (all pads) are saved cut to the drawn strokes + 8 px, so they sit centred between "ลงชื่อ" and the title; older signatures keep their empty space.

## Home dashboard, the same for every role (8 Dec 2026, owner sent a screenshot of the old "งานสาธารณูปโภค Utilities THK" board: "ทุกคน ทุก role จะเห็นเหมือนกัน · สถิติการแจ้งซ่อมสะสมแต่ละอาคาร แยกสีตามประเภทงาน · กราฟสัดส่วนประเภทงาน · คิวสถานะกำลังดำเนินการซ่อมขณะนี้ จัดเรียงให้สอดคล้องกับการเปลี่ยนสถานะของผู้มีสิทธิ์อนุมัติ")

- **Migration repair_dashboard** (db/migrations/20261208180000_repair_dashboard.sql) — **NOT applied yet: the Supabase tools were not connected in that session; the owner runs it in the SQL Editor.**
  `public.repair_dashboard()` (SECURITY DEFINER, search_path '', staff only, authenticated execute, no anon) returns counts only: by_building (building × category, every
  sent request except drafts / cancelled), by_category, by_status, and the open queue (approved / assigned / in_progress / waiting_procurement) with doc no, category, status,
  urgency, building, room, place (≤ 60 chars) — no names, phones, symptoms, photos or signatures (a requester may otherwise read only their own rows).
  Queue order per category = in_progress → waiting_procurement → assigned → approved, each by the time of that step (started_at / assign_at / approve_at), so the
  cards move as the approver and technicians change the status.
- **Site** (`dashHtml()` in repair.js, css `.dsh*`): header (school emblem, school name TH / EN, "งานสาธารณูปโภค Utilities THK"), four queue cards
  (AIR blue / ELEC orange / PLUMB teal / PLACE purple; card colour by the first job's status: green กำลังซ่อม, amber รอจัดซื้อ, blue มอบหมาย / อนุมัติแล้ว, grey ไม่มีงานค้าง;
  big doc no, building, room or place, "คิวถัดไป" up to 3 + count), stacked bars per building coloured by type of job (building order = the form's BUILDINGS list),
  donut with totals and %, line "เสร็จแล้ว / ไม่อนุมัติ / รออนุมัติ". A doc no links to the request only when the person may already read it. Loaded with the home page
  (`Store.loadDash`) and every minute while on the home page (redrawn only when something but the time changed). Until the migration runs the card says
  "ภาพรวมยังไม่พร้อม". 4 columns ≥ 1100 px, 2 columns below, phones 2 per row. Checked headless with made-up numbers at 375 / 768 / 1280 (+1366): nothing wider than the screen.

## Round 5 (8 Dec 2026 night, ?v=20261208l): name TK-ONE SERVICE, admin approves, จัดซื้อ-จ้าง, print, sidebar

- **Name:** the site is now **TK-ONE SERVICE · กลุ่มบริหารงานทั่วไป** (sidebar, page title, PWA manifest, sw notification title, sign-in footer); the school line stays.
  The repo / URL / folder are still THK-Repair (renaming them would break links and installed apps).
- **Sign-in:** logo fills its round frame (`transform: scale(1.12)`, 96 px, 76 px on phones) and the welcome block is centred (`.auth-solo .auth-welcome`).
- **Admin approves (migration repair_procurement_admin_approve, applied):** a repair admin already counted as an approver; now a repair admin may also approve their OWN
  request (a plain approver still may not). Site: `canApprove(x)` used by the bell, the card, the รออนุมัติ list and the button. Note: on 8 Dec 2026 the only approver
  account was also an admin, so the test of "approver-only may not approve own" used a temporary role (rolled back).
- **จัดซื้อ-จ้าง (same migration):** status waiting_procurement is shown as **จัดซื้อ-จ้าง** everywhere (badge, dashboard, detail, print report line
  "จัดซื้อ-จ้าง: <kind>: <reason>"). It can start from assigned or in_progress (internal technician could not fix it), by the assigned technician OR an approver / admin
  (`procOk`), dialog = kind (จัดซื้อวัสดุ / อะไหล่, จัดจ้างช่างภายนอก, จัดซื้อและจัดจ้าง) + reason (stored together in wait_note); requester AND approvers / admins
  (except the caller) are notified (tag repair-procure). From จัดซื้อ-จ้าง: "กลับมาซ่อมต่อ" (→ in_progress) or "บันทึกผล (จัดซื้อ-จ้างเสร็จ)" by the technician or an
  approver / admin; an approver may NOT record done outside จัดซื้อ-จ้าง. Rolled-back test 9 / 9 + 1 PASS.
- **Print:** `@page` margin 0 → the browser prints no header / footer; the PDF file name (`pdfName`) is printed at the top right corner (`.fname`);
  approver's signature, name and date are no longer printed — only the ✓ in อนุมัติดำเนินการ, and the bracket always says <ชื่อใน tk_org>;
  the work-head line shows the technician's signature only when the job is completed (the name in brackets stays the work head of the job type);
  every signature on the print is cut to its strokes at print time (`trimSignImg`: fetch the signed link → canvas → PNG data URL; failure keeps the original), so old
  signatures sit centred too. Checked: 1 A4 page.
- **Dashboard:** "งานอาคารสถานที่และสาธารณูปโภค" / "Facility & Utilities"; queue per type ordered by urgency (ฉุกเฉิน → เร่งด่วน → ปกติ) then the lower doc number
  (`URANK`, `docKey`), sorted in the page.
- **Sidebar:** groups that fold (แจ้งซ่อมอาคารสถานที่, คลังพัสดุ, ระบบ; `data-fold`, saved in localStorage tk-nav-fold) and, on computers (> 820 px), the ☰ button
  narrows the sidebar to icons (`.shell.nav-mini`, saved in tk-nav-mini); a group button in the narrow mode opens the full sidebar. Phones keep the slide-in menu.
  Future services (จองห้องประชุม, ขอใช้รถ, งานความปลอดภัย) = one more `grp(...)` each in `nav()`.

## Next module: บริการกิจกรรม (event / service booking) — DESIGN ONLY, waiting for the owner's approval (8 Dec 2026)

- The owner pasted a long brief ("TK-ONE SERVICE MANAGEMENT SYSTEM" + "PRE-APPROVAL VALIDATION & EVENT MANAGEMENT") that says: no code before the
  ER diagram, workflow, data dictionary, security design and UI prototype are approved. Claude did Phase 1 (read-only look at the database) and
  wrote the review package: **docs/specs/2026-12-08-tk-one-service-booking-design.html** (also a private claude.ai page:
  https://claude.ai/artifact/ByurRq1cQMjGCsBcwHpVty). **Nothing was built and the database was not changed for this module.**
- Phase 1 facts it rests on: accounts = Supabase auth + profiles (no new user table); per-app roles pattern (repair_roles, sv_roles); `sv_rooms`
  (188 classrooms of the room-check app, no capacity) and `tt_slots`/`tt_periods` (timetable with places incl. โดม) can feed room conflicts;
  `inv_items` is consumable stock, not lendable equipment; notices + push_notify and private buckets + drive-sync exist.
- Proposed (ADR-01…08 in the page): module inside this site (js/svc.js, sidebar group), 16 new `svc_*` tables, svc_roles (unit × role), svc_rooms /
  svc_equipment new, holds with tstzrange + exclusion constraint (btree_gist) + advisory locks, check on submit / confirm on approve, gate
  READY_FOR_APPROVAL computed in the database with check_version invalidation, override only by an `override` role with a reason, svc_audit
  append-only, settings in svc_settings (nothing hard-coded). Delivery A (booking + checks + approval + calendar) → B (tasks, checklists, photos)
  → C (repair / inventory links — needs a column in repair_requests, ask first — reports).
- Open questions for the owner are listed at the end of the page (rooms + capacities, units and people, approval rules, lead times, who may override,
  whether student accounts may book).
- **Owner's answers, 8 Dec 2026 (design page updated, version 2):** the store (คลังพัสดุ) is used ONLY by repair requests — never link it to
  this module; bookable places = หอประชุมอินทนิลฮอล · ห้องประชุมพลอยอินทนิล · ห้องประชุมเพชรอินทนิล (owner typed "เพรช") · ห้องประชุมแก้วอินทนิล · TK Dome;
  book at least 7 and at most 30 days ahead; teachers / staff only (is_staff). Still open: ADR approval, room capacities / keepers / hours
  (and whether TK Dome = "โดม" in tt_slots), units and people, approval rule + who may override. Not started building.
- **Phase A BUILT and live (9 Dec 2026, owner: "เริ่มระยะ A ได้เลย"; ?v=20261209a):**
  - **Database** (migration file db/migrations/20261209090000_svc_phase_a.sql, applied in three parts svc_phase_a_1_tables / _2_helpers_checks / _3_rpcs —
    **never run the file again**; the owner once pasted it in the SQL Editor after part 1 and got "svc_settings already exists", nothing else changed):
    11 tables svc_settings (rules / units / kinds jsonb), svc_rooms (5 rooms seeded, capacity NULL until the admin enters it, tt_place NULL — "TK Dome =
    โดม" not confirmed), svc_equipment_cats (sound, screen, projector, mic → substitute mic_wired), svc_equipment (none seeded), svc_roles (unit × staff / lead,
    '*' × approver / override), svc_bookings, svc_booking_services, svc_holds (tstzrange; EXCLUDE gist room_id extensions.gist_uuid_ops + span where confirmed),
    svc_checks, svc_reviews (per check_version), svc_audit; private.svc_counters (EV-<พ.ศ.>-nnnn). RLS on all, select-only grants, zz_readonly_guard on all.
    Read: requester, or svc_reads_all (TK-ONE admin = repair_roles admin, approver, override, executive), or a staff / lead of a unit the booking needs
    (private.svc_unit_bookings, set-based); child tables = readers of the booking. Writes only: svc_save (create / edit / submit; lead time 7–30 days counted
    from submitted_at; key edits after sending → check_version+1, opinions expire, holds tentative, back to pending_review), svc_review (unit staff / lead or
    admin; room unit may set setup / teardown minutes), svc_decide (approve with advisory locks per equipment category + full recheck + confirm holds;
    reject / revise / info / modify need a reason; override only svc_roles override + reason ≥ 10; small room-only request ≤ small_max_people may be decided
    by the room unit lead; requester never approves own unless TK-ONE admin), svc_cancel, svc_recheck, svc_calendar (place / time / title only),
    svc_admin_room / _equipment / _roles / _rules (TK-ONE admin). private.svc_run_checks = info, lead time, room (confirmed overlap = CONFLICT or
    ALTERNATIVE_AVAILABLE + alternatives, other pending = PENDING_CHECK), capacity, opening hours, timetable (tt_slots when tt_place is set), equipment per
    category (free = active items − out of service − confirmed holds in the span; substitute category → ALTERNATIVE_AVAILABLE), unit opinions (missing =
    blocking), staff per unit (members − staff_needed of approved overlapping events). private.svc_refresh moves pending_review ⇄ ready_for_approval.
    Notifications via push_notify, tags svc-*, urls '#/repair/svc/r/<id>' (sw.js maps them to '#/svc/r/<id>').
    Rolled-back test 16 / 16 PASS (gate, reviews, other teacher cannot read, approve, conflict + insufficient after approval, gate refuses, exclusion stops a
    forced double room, 3-day request refused, edit after approval re-checks, parent account refused, anon none, no direct writes, audit). Advisors: only
    the accepted "authenticated can run definer function" kind for svc_*.
  - **Site:** js/svc.js (`window.Svc`, loaded BEFORE repair.js), routes #/svc (my requests / waiting on me / all I can see), #/svc/new + edit/<id> (form:
    title, unit, phone, date, start–end, room or other place, attendees, budget, service tiles with qty + detail, live hints for lead days and capacity),
    #/svc/r/<id> (overview + pre-approval dashboard: checks with blocking badges and alternatives, the room's day bar with setup / teardown and other events,
    unit opinions with the per-unit checklist `CHK`, decision buttons, history), #/svc/cal (week × rooms), #/svc/admin (rooms, equipment, people / roles via
    repair_staff_list, rules). repair.js: window.TK {Store, setPage, me, DEPTS, render}, sidebar group "บริการกิจกรรม", bell lines `Svc.waiting()`, notices
    filter includes svc%, Svc.init + loadList at boot. Checked headless with a fake database at 375 / 768 / 1280: no errors, nothing wider than the screen,
    review / modify dialogs open full-screen on phones.
  - **Before people use it:** the TK-ONE admin must enter room capacities (else "รอตรวจสอบ"), the equipment list, and the people of each unit + approvers
    (without unit people nobody can give the required opinions — except the admin). Not built (phase B/C): tasks, checklists after approval, photos,
    guests table, repair link, reports.

## State on 8 Dec 2026 and what is open

- Done and live: phase 1 (commit 3ac506b) + logo (a85e829). DB installed and checked.
- **Not tried yet:** a real sign-in here, a full request end to end with real accounts, a real phone, a real push, a real Drive copy. Nobody has a repair role yet.
- For the owner to do: set roles (ผู้ใช้และสิทธิ์); add `https://student69-debug.github.io/THK-Repair/**` to Supabase → Authentication → URL Configuration → Redirect URLs
  (needed for the Google sign-in button here); send the paper form + approval order.
- Not built (phase 1 non-goals / later): inventory (stock-out from repairs), procurement documents, e-mail, PDF archive of the finished form to Drive,
  QR verification on the print, a second signature (หัวหน้าอาคาร / งาน), the requester's check of the finished work, monthly report, a help-bot answer bank for this site.

## Round 6 (9 Dec 2026, ?v=20261209b, commit 76b1c85)

- Owner (two screenshots): the request form no longer shows the read-only **อีเมล** field (name is now the first field after ประเภทงาน);
  the home board header no longer has the school emblem and school name — only "งานอาคารสถานที่และสาธารณูปโภค / Facility & Utilities", left-aligned.
  The print still has the school logo (not asked). Checked headless at 375 / 768 / 1280: no error, nothing wider than the screen.

## Round 7 (9 Dec 2026, ?v=20261209c): บริการกิจกรรม → จองห้องประชุม

- Owner (picture of a meeting-room dashboard): rename the module **จองห้องประชุม**; rooms = หอประชุมอินทนิลฮอล · ห้องประชุมเพชรอินทนิล (owner types "เพรช";
  stored as เพชร) · ห้องประชุมแก้วอินทนิล · TK Dome (ห้องประชุมพลอยอินทนิล switched off, not deleted); goal = no double booking, extra services, the right
  people told and approving by role, a clear display page; date never in the past; time = period (เช้า 08:00–12:00 / บ่าย 13:00–16:30 / ทั้งวัน 08:00–16:30 /
  กำหนดเอง) + start / end in 30-minute steps; no budget field; services = ไมโครโฟน, เครื่องเสียง, ถ่ายภาพ, จอภาพ, จัดโต๊ะและเก้าอี้, อาหารและเครื่องดื่ม, รับรองแขก / วิทยากร.
- **Migration svc_meeting_rooms** (db/migrations/20261209120000_svc_meeting_rooms.sql, applied): PLOY active false + new sort; svc_settings.kinds = the 7 services
  (projector / video / stage / cleaning removed; no booking used them); check `svc_bookings_half_hour` (start / end on :00 or :30); every svc_* function's notice titles
  "บริการกิจกรรม:" → "จองห้องประชุม:" (rewritten from pg_get_functiondef: definer, search_path '' and grants kept). Rolled-back test 5 / 5 PASS
  (09:15 refused, 09:30 + mic saved, projector refused, PLOY refused, 4 active rooms).
- **Lead time:** the date picker's minimum = today + the admin's "จองล่วงหน้าอย่างน้อย" (still 7 days from the owner's 8 Dec answer), so a past date can never
  be picked; set it to 0 in ตั้งค่าห้องประชุม → เงื่อนไขการจอง to allow same-day booking. The database still checks it on submit.
- **Site:** `#/svc` = new dashboard (`dash()` in svc.js): 4 gradient cards (bookings today, rooms free now, rooms, waiting for a decision in 14 days),
  "ตารางการใช้ห้อง" = one day (‹ date › วันนี้), rows = active rooms, 07–18 h (widened for late events), pink = approved, amber stripes = waiting, red outline =
  mine, blue line = now; a tap on a free part opens the form with room / date / time (rounded to 30 min; past times refused); "การจองที่กำลังจะถึง" (next 8 in 14 days).
  Data = 1–2 calls of svc_calendar (title / time / room only; an event links to its page only for its requester, approvers, or people who already read it).
  My requests moved to `#/svc/mine`. Form: room required (no "other place" any more), period chips + two 30-minute selects, no budget (sent empty).
  Sidebar group "จองห้องประชุม": ภาพรวมห้องประชุม / จองห้องประชุม / คำขอของฉัน / รอฉันดำเนินการ / ปฏิทินรายสัปดาห์ / ตั้งค่าห้องประชุม.
  Checked headless (fake database) at 375 / 768 / 1280: no error, nothing wider than the screen (the timeline scrolls inside its card on phones, room names stay).

## Round 8 (9 Dec 2026, ?v=20261209d): book from today, no งานกิจการนักเรียน, notices by role

- Owner: "ตั้งจองล่วงหน้าเป็น 0 วัน · กลุ่มงาน / ฝ่าย ตัดการเลือกกิจกรรมนักเรียนออก · หลังจากที่อนุมัติและให้ความเห็นแล้ว แจ้งเตือนให้เจ้าหน้าที่ทราบตาม role".
- **Migration svc_notify_roles** (db/migrations/20261209140000_svc_notify_roles.sql, applied): rules.min_days_ahead = 0 (the date picker starts today; a past
  time is still a blocking check). Trigger `svc_review_push` on svc_reviews: an opinion tells the requester ("<ฝ่าย> ให้ความเห็นแล้ว (พร้อม / มีเงื่อนไข / ยังไม่พร้อม)")
  and the other staff / lead of that unit (not the one who wrote it); the old not-ready push in svc_review is switched off (`if false`). Trigger `svc_approved_push`
  on svc_bookings (status → approved): each unit's staff + lead get their own notice "อนุมัติแล้ว · <ฝ่าย>" with doc no, date / time, room and what to prepare
  (their services × qty; the room unit "เตรียมห้อง n คน"); svc_decide's approve push now goes to the requester only. Approvers are still told when a request
  passes the gate (svc-ready). Rolled-back test PASS (requester 1, colleague 1, reviewer 0; av got "ไมโครโฟน 2", room got "เตรียมห้อง 20 คน"; units got no duplicate).
- Site: the booking form's กลุ่มงาน / ฝ่าย list leaves out "งานกิจการนักเรียน" (the owner wrote "กิจกรรมนักเรียน"; the closest item; an old booking keeps its value);
  the repair form's list is unchanged. Lead-time text: "จองได้ตั้งแต่วันนี้ ถึง 30 วันข้างหน้า". Checked headless at 375 / 768 / 1280.

## Round 9 (9 Dec 2026, ?v=20261209e): home portal, repair board in the menu, room capacities

- Owner: capacities — TK Dome biggest, หอประชุมอินทนิลฮอล next, เพชร 80, แก้ว 50 (**Dome and Hall numbers not given yet**: only เพชร 80 / แก้ว 50 were set,
  by a direct update of svc_rooms; the admin page can set the other two); move the repair board (picture 1) into the repair menu; "design the home page".
- **`#/board` ภาพรวมงานซ่อม** = the old home (queue cards, building bars, donut, number cards, waiting table, my latest), first link of the repair group.
  The 60 s refresh reloads repair_dashboard on `#/` and `#/board`.
- **`#/` = TK-ONE SERVICE portal** (`home()` in repair.js, css `.hm-*`): greeting banner (date, name, buttons แจ้งซ่อม / จองห้องประชุม), push slot,
  "รอคุณดำเนินการ" = repair items waiting on me + booking requests waiting on me + low stock, in one list; "บริการ" tiles — แจ้งซ่อม (open jobs school-wide
  from repair_dashboard, my unfinished), จองห้องประชุม (bookings today, rooms free now), คลังพัสดุ (repair-role holders: items, low), ขอใช้รถ and
  งานความปลอดภัย greyed "เร็ว ๆ นี้" (placeholders for the next modules); "ห้องประชุมวันนี้" (svc_calendar of today, re-read at most once a minute) and
  "คำร้องแจ้งซ่อมล่าสุดของฉัน" (5). A new module = one more `tile(...)` and its waiting items in `waits`. Checked headless at 375 / 768 / 1280.
- The owner's message ended with "มีอีกงานที่กำลังจะทำเพิ่มคือ" (cut off) — ask what the next service is.

## Next: ขอใช้รถ + งานรักษาความปลอดภัย — DESIGN ONLY, waiting for approval (9 Dec 2026)

- Owner: "กำลังจะทำงานขอใช้รถ และงานรักษาความปลอดภัย ***เริ่มทำได้แต่ให้อนุมัติการสร้างก่อน***" → **nothing built, database untouched** (checked: no vehicle /
  security tables exist; Student Life's role `security` = the gate-TV account, not people).
- Design page: docs/specs/2026-12-09-vehicle-security-design.html (also private claude.ai page https://claude.ai/artifact/K3mg1U1pXKP83CdDMyiZbf).
  Vehicle: request → vehicle unit assigns vehicle + driver (exclusion constraints per vehicle and per driver, seats, maintenance, buffer) → approver → driver
  records mileage out / back; tables veh_vehicles / veh_requests / veh_trips / veh_roles / veh_audit; day timeline like the rooms; print the school's form.
  Security: parts ก duty roster + duty log, ข incident reports (+ send to repair), ค QR checkpoint patrol; tables sec_*. Shared rules: RLS, RPC-only writes,
  Drive copies, mobile-first, home tiles. Questions for the owner listed at the end; proposed order: vehicles first.

## Round 10 (9 Dec 2026, ?v=20261209f): Fernly-style theme in blue + home carousel

- Owner sent a "Fernly" dashboard screenshot: "หน้าแรกแสดงผลดีแล้ว … อยากปรับอารมณ์ของทั้งหมด เช่น tabs, card, sidebar, dropdown menu, modal, toast, switch, เพิ่ม carousel ด้วยก็ดี
  ให้เป็นตรีมสีน้ำเงินตามเดิม แต่ให้อิงตามแบบที่ให้".
- **css/theme.css** (new, loaded LAST, after styles.css + repair.css; looks only, no markup change needed): soft grey page (#F2F4F9), white sidebar with the active
  link as a navy-gradient pill, floating top bar with round icon buttons and a pill user chip, cards radius 20 + soft shadow, number cards in `.cards-row`:
  the FIRST is filled navy, every link card has a round ↗ at the top right; pill buttons (primary = navy gradient), tabs = segmented pill (`.on` and `.active`),
  chips / radio chips filled navy when chosen, inputs + selects radius 14 on #F8F9FC with a navy chevron, bigger switch with a navy gradient, dialogs radius 24
  without the top border (phones still full-screen, radius 0), dark-navy toast cards with a round coloured icon, light table heads. styles.css stays a copy of
  Student Life — **put THK-only look changes in theme.css, not in styles.css**.
- **Home carousel** (`carousel(id, slides)` + `bindCarousel(id)` in repair.js, css `.cr-*`): replaces the old greeting banner (`.hm-hero` css left unused).
  Slides: greeting + waiting count + buttons · repair (open jobs school-wide, mine unfinished) · meeting rooms (next booking today, bookings today, rooms free now;
  only when the room module is on) · "เร็ว ๆ นี้" vehicles + safety. Scroll-snap swipe, dots, ‹ › bottom-right on computers, arrow keys; NO autoplay (no new timer);
  the slide shown survives the 60 s redraw (`crPos`). All slide text goes through esc().
- **Phones (≤ 820 px): floating pill bottom bar** `#bnav` (index.html, filled by `nav()`): หน้าแรก / แจ้งซ่อม (board) / ห้องประชุม / เมนู (opens the slide-in sidebar);
  hidden while the menu or a dialog is open; `.content` gets 96 px bottom room so it never covers the last button.
- Checked headless (fake database) at 375 / 768 / 1280: 10 pages + 2 dialogs, no JS error, nothing wider than the screen. Note for testing: headless screenshots
  catch dialogs mid fade-in (opacity 0, looks see-through) — a test artifact, the real dialog is solid white. The scrim has no blur (cheaper on phones).

## Round 11 (10 Dec 2026, ?v=20261210b): aqua tone, home button, repair overview like the rooms, seating-plan file

- Owner (4 pictures + 2 PDFs): "ปรับภาพรวมของเว็บก่อนสร้างระบบจองรถ" — 1 home button in the navbar instead of the word หน้าแรก · 2 phone bottom bar without home, add ขอใช้รถ ·
  3 colours like picture 2 (Pantone 14-4812 Aqua Splash) · 4 seating-plan file for จัดโต๊ะและเก้าอี้ · 5 URL THK-Repair → TK One Services · 6 repair overview in the mood of
  ภาพรวมห้องประชุม · 7 no card / slide with "งานความปลอดภัย" · 8 vehicle booking (spec + school form + vehicle list).
- **Tone (theme.css):** the `--navy-*` scale of styles.css is re-pointed to deep teal (#0B3A42 … #1F7A87) with Aqua Splash #85CED1 as `--navy-300` / `--aqua`;
  page #EEF5F6; gradients, shadows, focus ring, carousel slides, select chevron, theme-color (index.html + manifest) follow. repair.css literals #111770 → var(--navy-800);
  red titles of the room dashboard → teal. Red stays for danger / "mine" outlines.
- **Home button:** round `.home-btn` in the top bar (index.html), filled when on `#/`; the sidebar no longer has หน้าแรก; the home page title is "TK-ONE SERVICE".
  Bottom bar = แจ้งซ่อม / ห้องประชุม / ขอใช้รถ (`#/veh`) / เมนู. Sidebar group "ขอใช้รถโรงเรียน".
- **`#/veh`** = placeholder page (steps of the planned system, "ยังไม่เปิดใช้"); home tile ขอใช้รถ links there with a "เร็ว ๆ นี้" badge; the safety tile is gone and slide 4 is about vehicles only.
- **`#/board`** = header like `#/svc` (title, date, คำร้องของฉัน / แจ้งซ่อม), gradient number cards (`.svc-st` blue / orange / purple / green / teal / red, `.rp-sts`
  auto-fit), the queue in a white card (category accent bar on the left, tinted by status), building bars + donut in two white cards (`.svc-dgrid`).
- **Seating plan (migration `20261210090000_svc_layout_file.sql`, applied; rolled-back test 9 / 9 PASS):** `svc_bookings.layout_file` / `layout_name`
  (check: `<id>/layout-<x>.(pdf|jpg|png)`), private bucket `svc-files` (PDF / JPEG / PNG, 10 MB), upload = requester while the booking can change (≤ 20 a day,
  `private.svc_upload_ok`), read = whoever reads the booking; `svc_set_layout(id, path, name)` (definer, requester only, needs the `tables` service, file must be
  the caller's own in that folder; null = remove; logged in svc_audit). Drive: `จองห้องประชุม/<พ.ศ.>/<doc_no>/<doc_no>_layout-<x>.<ext>` via the 15-minute retry
  (drive-sync's BUCKETS does not list svc-files, same as repair-files). Site: the จัดโต๊ะและเก้าอี้ tile shows "แนบผังการจัด" when ticked (images shrunk to JPEG 2400 px,
  PDF as is), uploaded after svc_save; the request page has a button that opens a 10-minute signed link.
- **URL:** not renamed yet — renaming the GitHub repo is the owner's step (see the reply of 10 Dec 2026). The code no longer hard-codes the repo name
  (push.js "เปิดลิงก์หลัก" uses the page's own address). After a rename: Student Life's `#/repair` forward, Supabase Redirect URLs, installed apps and
  notification sign-ups (service-worker scope) must be redone.
- **Vehicle booking:** design v2 → built in round 12 (below).
- Checked headless (fake database) at 375 / 768 / 1280: 10 pages, no JS error, nothing wider than the screen. Found + fixed on the way: push.js used `esc` (not defined there).

## Round 12 (10 Dec 2026, ?v=20261210c): ขอใช้รถโรงเรียน built, bigger sidebar text, aqua pastel cards

- Owner: sidebar font bigger · signatures: requester, head, deputy on screen, **director on paper in every case**, web notices to everyone involved by role ·
  no "งานกิจการนักเรียน" in the repair form's department list · whole app in Aqua Splash 14-4812 TCX · paler stat cards (text was hard to read) ·
  capacities TK Dome 5000, หอประชุมอินทนิลฮอล 500 · answers to the 5 vehicle questions (see the design doc v3) = go-ahead to build.
- **Look (css/theme.css, Round 12 block):** aqua gradients for filled surfaces with dark teal text (`--aqua-ink:#0B3A42`) — active menu link, primary buttons,
  active tab, chosen chips, home button, phone bottom bar, carousel; sidebar links 17 px (groups 14 px, brand 17 / 13); `.svc-st` number cards are pastel
  (blue / green / purple / orange / teal / red) with dark text, on ภาพรวมงานซ่อม, ภาพรวมห้องประชุม and คิวการใช้รถ.
- DEPTS (repair.js) no longer has งานกิจการนักเรียน — the repair form AND the room-booking form use it (svc.js keeps an old saved value).
- Room capacities: `db/migrations/20261210110000_svc_room_capacity.sql` (data only, applied): Dome 5000, Hall 500, เพชร 80, แก้ว 50, sorted by size.
- **ขอใช้รถ database** `db/migrations/20261210120000_veh_app.sql` (applied as migration veh_app): tables veh_settings (rules min / max days ahead, names printed on
  the form), veh_vehicles (plate, kind, seats, regular driver or none, fuel level, odometer, last hand-back), veh_roles (head + label / officer / deputy /
  director / admin), veh_requests, veh_holds (EXCLUDE per vehicle and per driver_user = no double booking, the first to be assigned wins), private.veh_counters
  (VEH-<พ.ศ.>-nnnn). RLS + select only + zz_readonly_guard. Writes only through veh_save / veh_action (submit, head_ok / head_no, officer, deputy_ok / deputy_no,
  director (recorded by an officer / admin from the paper), revise, cancel, return, return_ok) + veh_admin_vehicle / _roles / _settings; lists veh_heads,
  veh_staff, veh_calendar (no names). A veh admin = veh role admin or a repair admin; with no deputy role set, an admin may sign as deputy.
  Files: private bucket veh-files (memo PDF / image, signatures, fuel receipt), Drive `ขอใช้รถ/<พ.ศ.>/<doc_no>/…` by the 15-minute retry.
  Notices tag veh-*, url `#/repair/veh/r/<id>`. Seeds (DB only, not in the repo): 2 officers, 4 vehicles (seats set by the owner 10 Dec 2026: vans 10 / 10, truck 20, pickup 5 —
  confirmed), names on the form. Rolled-back tests 19 / 19 (flow, double booking, roles, anon) + 8 / 8 (return / fuel / close) PASS. Advisors: only the
  accepted "authenticated may run a definer function" kind for veh_*.
- **Site** `js/veh.js` (`window.Veh`, loaded before repair.js; uses `TK.signPad / signField / trimSignImg`, now exported): `#/veh` คิวการใช้รถ (pastel cards,
  day timeline per vehicle, upcoming, vehicle readiness cards with fuel), `#/veh/new` + `edit/<id>` (school-form fields, real-number note, memo file required,
  3–30-day window, 30-minute times, return date for overnight trips, head select, on-screen signature, live hints for date / seats), `#/veh/r/<id>`
  (steps, details, signatures, history; buttons by role: head sign / send back, officer vehicle + driver / shared trip by seats left / private / hire /
  bus / other + signature, warns about earlier unassigned requests; deputy ok / no + signature; officer records the director; hand-back dialog;
  check-in; print), `#/veh/mine|inbox|all`, `#/veh/admin` (vehicles, roles with head label, rules + names). Print = the school form
  "แบบขออนุญาตใช้รถยนต์โรงเรียนไปราชการ", TH Sarabun New 16 pt, dotted lines, director box left for a pen, PDF name `<doc_no> <requester> dd_mm_yyyy`.
  repair.js: menu group, home tile + slide, waiting list, bell lines, notices filter `veh%`, boot init, 60 s refresh reloads the vehicle list
  (skips veh/new, veh/edit, veh/admin), placeholder page removed.
- Checked headless (fake database, made-up data) at 375 / 768 / 1280: 10 pages + officer / return / director / cancel dialogs + the print, no JS error,
  nothing wider than the screen, names escaped. **Not tried: real accounts, a real upload / print, push to a real phone.**
- Still for the owner: give the deputy / director accounts the roles on ตั้งค่ารถ (until then an admin signs as deputy);
  set heads (role head + label) — requesters cannot send without one.
- **Round 12b (?v=20261210d, owner: "โหลดเฉพาะ 60 วันล่าสุด" + seats 10 / 10 / 20 / 5, set in veh_vehicles):** `Veh.loadList` reads only trips that start
  from 60 days ago on, drafts (no date) and every request still open (pending_*, approved, returned, needs_revision), whatever its date
  (`or(starts_at.gte…,starts_at.is.null,status.in.(…))`, indexed columns, ≤ 300 rows); an older request opened by link is read alone (`Veh.one(id)`).
  Lists say "เที่ยวรถ 60 วันล่าสุด และคำขอที่ยังไม่ปิดงาน". The filter was checked against the live API (parses; anon refused). Headless 375 / 768 / 1280 OK.

## Round 13 (10 Dec 2026, ?v=20261210e): จัดการระบบ (service switches + maintenance), monthly views + donuts, two fixes

- Owner (7 items + 6 screenshots). **Migration `20261210140000_tk_switches_fixes.sql` (applied as tk_switches_fixes; rolled-back tests 10 / 10 PASS):**
  - `private.tk_switch` (one row: repair / svc / veh = accepting new requests, maintenance, note ≤ 300, by_name, updated_at; RLS on, no policies).
    `tk_status()` (authenticated; returns the switches + `admin` = repair admin) and `tk_set_status(p)` (repair admin only, 42501 otherwise).
    Trigger `private.tk_gate` BEFORE INSERT OR UPDATE OF status on repair_requests / svc_bookings / veh_requests: a NEW request (insert, or draft /
    needs_revision being sent) is refused while its service is off or maintenance is on — **TK-ONE (repair) admins pass, so they can test**.
    Requests already in the flow keep moving (approvals etc. are not blocked).
  - **Fix (owner's screenshot "อัปโหลดรูปไม่สำเร็จ: new row violates row-level security policy" when approving):** `private.repair_upload_ok` still refused the
    approve signature (`sign-ok-*`) on one's OWN request although round 5 lets a repair admin approve their own — now allowed for repair admins.
  - **Fix ("column reference e is ambiguous" on ตั้งค่ารถ → บันทึก):** `veh_admin_roles` loop variable renamed `v_el` (it clashed with the alias `e`).
- **Site:** sidebar ระบบ → **จัดการระบบ** (`#/sys`, repair admins) above ผู้ใช้และสิทธิ์: three switches (แจ้งซ่อม / จองห้องประชุม / ขอใช้รถ), the
  maintenance switch, a note shown to users; each change asks with UI.confirm. Non-admins: a closed service's new / edit form shows "ปิดรับคำขอชั่วคราว";
  maintenance → the sign-in-style screen "ปิดปรับปรุงระบบชั่วคราว" (retry / sign out) at boot or within ≤ 1 min (the 60 s refresh reads tk_status;
  not while a form / dialog is open — the database refuses their send anyway); switched off → their page reloads. Admins see a yellow banner on every page.
  **"Stop the deploy":** GitHub Pages publishes every push; there is no pause switch on our side — use maintenance mode while changing things.
- Shared pieces in repair.js exported on `TK`: `donut(segs, big, small, foot)`, `kpiHead` (round 14; was kpiRow), `monthGrid(ym, events, {link, text, cls, dayHref})` (Sunday first; phones show a
  count per day, tap = day view), `thMonth`, `addMonth`, `monthRange` (= `monthDays`, ymd strings; the inventory page has its own `monthRange`), `PAL`.
- ภาพรวมงานซ่อม: building bars sorted most → least (ties by the form's order); donut card has KPI counters (all jobs full width + each type); donut centred on phones.
- ภาพรวมห้องประชุม / คิวการใช้รถ: tabs รายวัน / รายเดือน (`?v=m&m=YYYY-MM`), month grid, and a donut card "ภาพรวมการใช้ห้อง / การใช้รถ" for the month shown
  (bookings / trips per room / vehicle with hours; shared rides not counted) — one extra svc_calendar / veh_calendar call per page (≤ 31 days).
- Home carousel slide 1 has a third button **ขอใช้รถ**.
- Checked headless (fake database) at 375 / 768 / 1280: home, board, svc day + month, veh day + month, sys, maintenance screen, closed form — no JS error,
  nothing wider than the screen; the maintenance note is escaped. **Not tried with real accounts.**

## Round 14 (10 Dec 2026, ?v=20261210f): header counter, speed, review dialog fix

- Owner: the KPI row of round 13 was not wanted — "like the top right of picture 2" = the old board's small "จำนวนงาน" + big number in the card HEADER.
  `kpiHead(label, n, sub)` (exported on TK, css `.kpi-h`) sits at the right of the card head: สัดส่วนประเภทงานซ่อม "จำนวนงาน", ภาพรวมการใช้ห้อง
  "จำนวนการจอง · <month>", ภาพรวมการใช้รถ "จำนวนเที่ยวรถ · <month>". The kpi-row CSS is gone.
- **Bug "ความเห็นฝ่าย (ครั้งที่ 1)" dialog collapsed to a thin bar:** round 13's legend swatch class `.lg` matched `.dialog.lg` (styles.css's large dialog size).
  Legend rules are now `i.lg…`. **Never give a new element a class that styles.css already uses for a size / layout (`.lg`, `.grid`, `.sm`…).**
- **Speed (owner: "ข้อเสนอด้านความเร็ว คุณจัดการได้เลย"):**
  - migration `20261210160000_tk_incremental_refresh.sql` (applied): trigger `private.tk_touch` sets updated_at = now() on every UPDATE of
    repair_requests / veh_requests / svc_bookings (not callable by users) + an updated_at index on each.
  - repair.js `Store.loadNew()` = only rows with updated_at ≥ newest seen − 2 min (overlap: now() is the transaction start), merged by id, kept to 500 newest;
    used by the 60 s refresh and after every save / action (sign-in still reads the 500 newest). veh.js `V.loadNew()` the same (full re-read every 10 min,
    so trips that left the 60-day window drop out).
  - svc.js: the list is windowed like vehicles (60 days + drafts + every open status, ≤ 300; `S.one(id)` reads one booking + services + opinions for a link
    to an older one, after a re-check, an opinion or a decision — was the whole list each time); a page drawn again within 20 s reuses the list and shows
    no "กำลังโหลด…"; after a save the list is marked stale (`S.at = 0`).
  - Not done (next): one svc_calendar / veh_calendar call when the day range and the month range overlap; reading notices only when the bell count changed.
- Checked headless (fake database) at 375 / 768 / 1280: board, svc day / month / mine / detail + review dialog, veh day / month — no JS error, nothing wider.

## Round 15 (10 Dec 2026, ?v=20261210g): vehicle steps, print box, room-booking roles fix

- Vehicle request page: step 5 is "ผู้อำนวยการ" (no "(กระดาษ)"; also the status badge and the officer's button); step 6 "คืนรถ" shows only when the
  vehicle is a pickup (assigned car kind contains กระบะ, or want_kind รถกระบะ before assignment) and the requester gets the "บันทึกคืนรถ" button only
  for a pickup — vans / truck: the driver or an officer records the hand-back (the database still allows the requester; looks only).
- Vehicle print: the doc-number box at the top right is removed (the number stays in the PDF file name at the top). The repair print keeps its box.
- **Fix "column reference e is ambiguous" on ตั้งค่าห้องประชุม → บันทึกสิทธิ์:** migration `20261210180000_svc_admin_roles_fix.sql` (applied):
  svc_admin_roles loop variable `v_el`, alias `j` (same bug as veh_admin_roles in round 13). Rolled-back call as the admin = 4 roles saved.
- Owner asked: staff-1@example.invalid gets EVERY room-booking role to test (all 6 units staff + lead, approver, override = 14 rows, by_name
  'ตั้งค่าโดยระบบ (ทดสอบ)') — **to be narrowed later by the owner** on ตั้งค่าห้องประชุม → people.
- Round 15b (?v=20261210h, owner: "คำว่ากระดาษทั้งหมดในระบบ ขอใช้รถ ให้ใช้คำว่าเอกสารแทนทั้งหมด"): every "กระดาษ" in js/veh.js → "เอกสาร"
  (history labels บันทึกจากเอกสาร, detail ลงนามบนเอกสาร, the officer's notice); migration `20261210190000_veh_paper_word.sql` (applied) patched the one
  notice text in veh_action ("รอผู้อำนวยการลงนาม (เอกสาร)"; definer / search_path '' / no anon checked after). No stored log row had the word.

## Round 16 (10 Dec 2026, ?v=20261210i): owner's go-ahead on the open items + a security test

- **One calendar call:** `TK.calOnce(fn, ranges, startKey, endKey)` (repair.js) asks svc_calendar / veh_calendar ONCE for the span of all the ranges a page needs
  (next 14 / 30 days, the day shown, the month) when it fits the RPC's 62-day limit, and cuts the answer per range in the page (same overlap rule as the RPC:
  svc span_from / span_to, veh starts_at / ends_at); otherwise one call per range as before. Rooms / vehicle overview: 2–3 calls → 1.
- **Bell:** `Store.loadNotices()` on the 60 s refresh asks only for one id newer than the newest notice held; the 15-row list is read again only when there is
  one, and at least once an hour (the 30-day window moves on).
- **Vehicle badge:** `stBadge(x)` in veh.js — status `returned` shows as "อนุญาตแล้ว" unless the vehicle is a pickup, or the viewer is an officer / the driver.
  The owner confirmed that hiding the requester's return button for non-pickups stays page-only (the database still allows it).
- **Security test (owner pasted a 15-point checklist):**
  - catalog: every repair_ / inv_ / svc_ / veh_ / tk_ table has RLS on; `authenticated` = select only on public ones, nothing on private ones; anon nothing; `zz_readonly_guard` on all public ones.
    Every definer function has `search_path ''`; no anon execute. Buckets repair-files / svc-files / veh-files are private, with a size limit and MIME list.
    Read = whoever may read the record; upload only by step; no update / delete policies.
  - **Fixed:** private.svc_counters / private.veh_counters had RLS off (no grants, private schema not served, so nothing was open) → RLS on.
    Migration `20261210200000_tk_counters_rls.sql`. Numbering still works: the counters belong to postgres, like the functions.
  - rolled-back behaviour run, 20 / 20 PASS: a plain teacher sees 0 rows of others' repairs / bookings / vehicle requests / stock / audit / files (IDOR);
    a direct UPDATE, a self-grant of admin, the role RPCs, tk_set_status, approving or cancelling another person's repair, the deputy step and a stock move are all refused;
    anon is refused on a table, svc_calendar, tk_status and repair_dashboard.
  - live: http → 301 https, HSTS on (GitHub Pages); REST with the publishable key = 401 on every table and RPC tried; no secret in any commit of the repo
    (service-role / sb_secret / JWT / private key / LINE / client_secret patterns). XSS scan of repair / svc / veh js: every DB value is escaped (esc, textContent,
    or escaped downstream by UI.toast / UI.dialog title / UI.confirm / monthGrid).
  - **Added:** a Content-Security-Policy meta in index.html (only self, unpkg, jsdelivr, cdn.sheetjs, Google fonts, our Supabase https + wss; object-src none;
    base-uri / form-action self) + a referrer policy. **A new CDN or service must be added to that CSP or it will not load.** The harness strips the CSP
    (file:// pages).
  - advisors: only the accepted kinds (anon list = Student Life's allowlist; no TK function on it).
  - **Not fixed (owner / dashboard decisions):** "Confirm email" is off (`mailer_autoconfirm` true; staff are approved by hand in Student Life); MFA was required for TK-ONE admins in round 17 and removed again in round 23 (password only);
    there is no alert on unusual sign-ins (Supabase Auth logs exist, but nothing watches them); a backup restore was never tried (Pro daily backups, 7 days);
    CORS on the Supabase API is `*` (normal for Supabase: protection is RLS + the key, not the origin); GitHub Pages cannot send headers
    such as X-Frame-Options (a meta CSP cannot set frame-ancestors).
- **CSP checked on the live site (commit c73266d)** by driving headless Edge over its debugging port (CDP, real time). Results: the sign-in page draws,
  7 icons, Kanit + Sarabun load, getSession answers, Supabase fetch 200, cdn.sheetjs loads; a script from another site and a fetch to another site are
  both blocked. **Testing lesson:** `--screenshot --timeout` and `--dump-dom --virtual-time-budget` on the live github.io URL stay on "กำลังโหลด…"
  (getSession never finishes under headless timing). That made me pull the CSP for one deploy (commit ec439c0) for nothing.
  To check the live page, use CDP `Runtime.evaluate` after ~12 s of real time (a PowerShell ClientWebSocket snippet is in the 10 Dec transcript),
  or load a local copy with `<base href="https://student69-debug.github.io/THK-Repair/">` from file://.

## Round 17 (10 Dec 2026, ?v=20261210j): two-step sign-in (TOTP MFA) for admins — UNDONE in round 23

- Owner: "เปิด MFA ให้บัญชีผู้ดูแลระบบ".
- **Database** (migration `20261210210000_tk_admin_mfa.sql`, applied as tk_admin_mfa): `private.repair_has` counts a repair_roles `admin` row, and `private.veh_has('admin')`
  counts a veh_roles `admin` row, ONLY when the session's JWT claim `aal` = `aal2` (the person entered an authenticator code). Everything admin goes through these two
  (svc_admin, veh_admin, tk_status.admin, tk_set_status, repair_set_roles, approve-own, admin RPCs…), so skipping the screen gives no admin power.
  The same person's other roles (approver, technician, unit roles…) still work at aal1. Rolled-back test 10 / 10 PASS (aal1 refused for repair / svc / veh admin and
  tk_status; aal2 allowed; a non-admin vehicle role unaffected). Definer, search_path '', no anon unchanged.
- **Site** (repair.js `mfaScreen`, boot): an account with an admin row (repair_roles or veh_roles) whose session is not aal2 gets the screen before anything else:
  no verified factor → enrol (`sb.auth.mfa.enroll` TOTP, QR = Supabase's SVG data URL (CSP img-src data: allows it) + the secret for manual entry; old unverified
  factors are removed first) → 6-digit code → `challengeAndVerify` → boot again as aal2; with a factor → code only. "ใช้งานต่อโดยไม่ใช้สิทธิ์ผู้ดูแล" sets
  sessionStorage `tk-mfa-skip` (this tab only) and drops 'admin' from Store.roles. Sign-in to Student Life with the same account does NOT ask (Student Life
  has no check; out of scope).
- **Lost phone:** remove the factor in Supabase → Authentication → Users → the account → MFA factors (or `delete from auth.mfa_factors where user_id = …`); the next sign-in enrols again.
- Checked headless (fake auth.mfa in the harness) at 375 / 768 / 1280: enrol + code screens, nothing wider than the screen, buttons 44 px stacked.
  **Not tried with the real admin account / a real authenticator app** (also not confirmed that TOTP is enabled in the project's Auth settings — it is by default;
  if enrol fails the screen says so and the admin can carry on without admin rights).

## Round 18 (10 Dec 2026, ?v=20261210k): loading card with the logo + dot loader

- Owner (phone screenshot of the plain "TK-ONE SERVICE / กำลังโหลด…" card + the GeneralAffairs logo): put the logo on the loading screen and a dot loader.
- index.html `#gate` first paint = `.boot-card`: `img/logo-full.png` (whole logo, 180 px), TK-ONE SERVICE, `.dot-loader` (three dots teal / blue / gold bouncing,
  CSS only, stopped by prefers-reduced-motion), กำลังโหลด…; css in repair.css. Replaced as soon as boot draws the sign-in / app. Checked 375 / 768 / 1280 (screenshots).

## Round 19 (11 Dec 2026): vehicle deputy = an executive account

- Owner: "เพิ่ม email staff-2@example.invalid เข้าฐานข้อมูล และตั้งเป็นสิทธิ์รองผู้อำนวยการในงานขอใช้รถ". The account already existed (Student Life role **executive**).
  Added veh_roles `deputy` (by_name 'ตั้งค่าโดยระบบ (คำสั่งเจ้าของระบบ)'); the earlier deputy row stays → **2 deputies** (either may sign; the owner may remove one on ตั้งค่ารถ).
- Executives are read-only everywhere through `private.readonly_guard` (fires inside veh_action too), so the deputy step would have been refused.
  Migration `20261211090000_veh_deputy_executive.sql` (applied as veh_deputy_executive): exception like ปค.03 / sv_room_checks — an executive may
  UPDATE veh_requests and DELETE veh_holds only while holding the veh `deputy` role (veh_action still checks the step; no direct write grants).
  Rolled-back test 7 / 7 PASS (refused before the role; allowed with it; veh_holds insert and other tables still refused; not a veh admin). No site change.

## Round 20 (11 Dec 2026, ?v=20261210l): building-head signature for จัดซื้อ-จ้าง, phone-style home, vehicle notes lower

- Owner: "เมื่อไม่สามารถซ่อมได้ ต้องมีการจัดซื้อ-จ้าง หรือซื้ออะไหล่ อยากให้มีการเซ็นชื่ออิเล็กทรอนิกส์ของหัวหน้าอาคาร/งาน ด้วย หากไม่มีการจัดซื้อจ้างไม่ต้องผ่านหัวหน้าอาคาร"
  · "ปรับหน้า ui/ux ให้เหมือนรูปที่แนบ ให้คงสีโทนเดิมไว้" (a phone home screen) · "เอกสารขอใช้รถ เลื่อนบรรทัดหมายเหตุ 2 ข้อลงมาอีก".
- **Database** (`db/migrations/20261211100000_repair_proc_head_sign.sql`, applied as repair_proc_head_sign; rolled-back test 18 / 18 PASS):
  new repair role **`bhead`** (หัวหน้าอาคาร/งาน; tick it on ผู้ใช้และสิทธิ์); columns proc_head_by / _name / _at / _sign (`<id>/sign-head-*`) / _ok / _note.
  `private.repair_name_key` (strips "(…)", title, spaces), `private.repair_bheads(head)` = bhead accounts whose name matches the request's
  หัวหน้าอาคาร/งาน, else every bhead (e.g. "ส่วนกลาง"), `private.repair_head_can(head)` (+ repair admin at aal2). repair_action: `wait` (→ จัดซื้อ-จ้าง)
  clears the head's decision and pushes "รอหัวหน้าอาคาร/งานลงนามจัดซื้อ-จ้าง" to those heads (admins when none); new action **`proc_head`** {ok, note, sign}:
  signature required, reason ≥ 3 when refusing; ok → stays จัดซื้อ-จ้าง and `done` becomes possible; refuse → back to in_progress (internal repair);
  requester, technician and approvers are told. `done` from จัดซื้อ-จ้าง is refused until proc_head_ok. A bhead may read the requests waiting on them
  (read policy) and upload only their `sign-head` file. Also fixed: an approver could not upload after photos / the done signature in จัดซื้อ-จ้าง.
  **Jobs already in จัดซื้อ-จ้าง on 11 Dec now need the head's signature before บันทึกผล.** Head names must match the HEADS list (else every head may sign).
- **Site:** `canHead(x)` (admin, or bhead whose name key = the request's head, or a bhead with no other repair role — the DB decides), bell / home waits,
  detail "หัวหน้าอาคาร/งาน" line (รอลงนาม / เห็นชอบ / ไม่เห็นชอบ + name, time, note) and the signature picture, button "ลงนาม (หัวหน้าอาคาร/งาน)" → dialog
  (เห็นชอบ / ไม่เห็นชอบ, note, signature pad) → upload `sign-head` → `proc_head`; "บันทึกผล (จัดซื้อ-จ้างเสร็จ)" only after เห็นชอบ; print: the head's
  signature on the หัวหน้าอาคาร/งาน line when เห็นชอบ. `Store.staff()` ignores `bhead` (a head alone gets no repair / store staff menus). Roles page column หัวหน้าอาคาร/งาน.
- **Home (`home()`):** greeting by Bangkok time (สวัสดีตอนเช้า / บ่าย / เย็น) + big name + date; aqua card "แจ้งเตือนใหม่ n รายการ · กดเพื่อดูรายการใหม่"
  (n = the bell count, filled by `bell()` into `.hm-notif-n`; tap = open the bell); "แอปของฉัน" grid of white rounded icon tiles (4 per row on phones; red
  count badges on รออนุมัติ / งานของช่าง / คลังพัสดุ; role-based tiles); then push slot, carousel (without the old greeting slide), waiting list, rooms
  today, my latest. The "บริการ" tiles section is gone (the app grid replaces it; `tiles` is still computed but unused).
- **Phone bar (`#bnav`, ≤ 820 px):** หน้าแรก · ค้นหา · round raised **เมนู** (opens the sidebar) · แจ้งเตือน (bell, red count `.bn-n`) · ฉัน; active item = dark
  text + red bar above. New pages: **`#/search`** (`searchPage`: over the lists already loaded — repair, bookings, vehicle trips; ≥ 2 letters, 60 rows,
  no new request) and **`#/me`** (`mePage`: name, email, roles in Thai incl. room / vehicle roles, push slot, MFA state from listFactors, Student Life
  link, sign out). The top-bar home button stays.
- **Vehicle print:** css/repair.css `@media print{.rq2.vq{display:flex;flex-direction:column;min-height:268mm}.rq2.vq .foot{margin-top:auto}}` = the two
  หมายเหตุ lines sit at the bottom of the A4 page (still 1 page).
- Checked headless (fake database) at 375 / 768 / 1280: home, request detail with the head button, head dialog, search, me, bell — no JS error, nothing
  wider than the screen (the slide-in sidebar links are off-screen by design). **Not tried with a real bhead account or a real signature upload.**
  Testing note: `history.replaceState` with a relative `#/…` URL throws under the harness's `<base href>` — use `location.href.split('#')[0] + '#/…'`.
- **Round 20b (?v=20261210m, owner: "ลบส่วนการ์ดบริการที่ไม่ใช้ออกเลย"):** the unused "บริการ" tile code (`tile` / `tiles` in home()) and its CSS
  (`.hm-tile*`, `.hm-tiles`, plus the old `.hm-hero` / `.hm-acts` / `.hm-btn` / `.hm-date` from round 9) are deleted from repair.js, repair.css, theme.css.

## Round 21 (11 Dec 2026, ?v=20261210n): procurement jobs close in two steps + รายงานข้อมูล (data tables / pivot)

- Owner: for จัดซื้อ-จ้าง jobs the technician's result (work note, result, materials) must NOT finish the job — it stays จัดซื้อ-จ้าง until the
  technician comes back after the purchase / hire and sets ซ่อมเสร็จ or จัดซื้อจัดจ้างเสร็จแล้ว. Plus data tables / pivot for 1 repair (budget for spare parts
  and procurement), 2 vehicles (use statistics, allowance on public holidays + Sat / Sun), 3 meeting rooms (use, plan maintenance in free time) —
  **visible only to the system admin and the deputy director**.
- **Migration `20261211120000_repair_proc_close_reports.sql`** (applied as repair_proc_close_reports; rolled-back test 16 / 16 PASS):
  repair_requests + `proc_rec_at`, `proc_close` (fixed | procured). repair_action `done` while waiting_procurement keeps the status, sets proc_rec_at,
  log 'proc_record', notice "บันทึกผลแล้ว · รอจัดซื้อ-จ้างเสร็จ" (it can be recorded again = edited); `wait` clears both; new action **`proc_close`** {close, note}
  (needs the record; assigned technician or an approver / admin) → completed, done_at = now(), requester + approver told.
  Reports: `private.tk_report_ok()` = staff and (repair admin at aal2, veh admin, or veh **deputy**); `tk_report_access()` (bool for the menu),
  `tk_report_repair(from, to)` (by submitted_at; cost, materials value / count, proc kind = wait_note before ':', proc_close), `tk_report_veh(from, to)`
  ({rows: trips overlapping, no drafts; holidays}), `tk_report_svc(from, to)` ({rows, rooms}); range ≤ 731 days; `private.tk_holidays` (day, name; RLS, no grants)
  written by `tk_set_holidays(jsonb)` (same access, replaces all, ≤ 400). All definer, search_path '', no anon. Names are in the rows (who asked / drove) —
  only these roles get them.
- **Site:** repair.js detail: in จัดซื้อ-จ้าง the head-approved job shows "บันทึกผลการดำเนินงาน" (then "แก้ไขผลการดำเนินงาน", prefilled) and, once recorded,
  "อัปเดตสถานะ: จัดซื้อ-จ้างเสร็จ / ซ่อมเสร็จ" (dialog: the two choices + note); กลับมาซ่อมต่อ only before the record; badge "บันทึกผลแล้ว · รอจัดซื้อ-จ้างเสร็จ";
  `PCLOSE` labels. **js/report.js** (`window.Rep`, loaded before repair.js) = `#/report?t=repair|veh|svc` (menu group รายงานข้อมูล + home tile, only when
  `Store.reportOk`, from tk_report_access at boot): date range (default fiscal year from 1 Oct; chips ปีงบประมาณนี้ / เดือนนี้ / 12 เดือนล่าสุด / 90 วันข้างหน้า for rooms),
  pastel number cards, a pivot (row / column / value selects: count or sum; totals; CSV) and a data table (search over all columns, redrawn + re-paged; CSV of all rows).
  Repair: scope จัดซื้อ-จ้าง only / all; cost, materials. Vehicles: trips split per day as วันทำการ / เสาร์-อาทิตย์ / วันหยุดนักขัตฤกษ์, allowance table per driver
  (weekend / holiday days + dates), holiday list editor (textarea "YYYY-MM-DD ชื่อ", button to add the fixed-date holidays of the years in range — **moving holidays
  (Buddhist days, Songkran substitutes…) must be typed in by the admin each year**). Rooms: hours per room per day / month, longest free weekday runs per room
  (from today) for maintenance. Data cached 60 s per range.
- Checked headless (fake database) at 375 / 768 / 1280: the three report pages, the pclose and record dialogs — no JS error, nothing wider than the screen;
  `<b>` / `<i>` in made-up data shows as text. Read-only catalog check of the new functions OK. **Not tried with real accounts / real data.**

## Round 21b (11 Dec 2026, ?v=20261210o): report totals made in the database

- Owner: "ทำข้อรวม pivot ในฐานข้อมูลเลย" (Claude's proposal after round 21).
- **Migration `20261211140000_tk_report_server_side.sql`** (applied as tk_report_server_side; rollback file next to it; rolled-back test 18 / 18 PASS:
  counts equal the old functions, bad dimension / sum / limit / range / kind refused, a teacher refused (42501), anon has no execute, tk_fact not callable by users):
  `private.tk_fact(t, from, to, scope)` = one jsonb per item (repair = request, veh = trip-day with work / we / hol from private.tk_holidays, svc = room-day with hours),
  codes not labels; `private.tk_rep_args` = access (tk_report_ok) + kind + scope (all | proc | used) + range ≤ 731 days.
  `tk_report_sum` (cards; veh: drivers' weekend / holiday days + dates and the holiday list; svc: rooms with hours + used dates for the free-weekday runs),
  `tk_report_pivot(t, from, to, scope, r, c, v)` = [{r, c, v}] grouped in the database — r / c / v must be in a fixed list per report (read with ->>, no dynamic SQL),
  `tk_report_list(t, from, to, scope, q, limit ≤ 5000, offset)` = {total, rows} newest first, q = plain text match over every value of the row (strpos, ≤ 100 chars).
- **Migration `20261211150000_tk_report_drop_old.sql`** drops tk_report_repair / _veh / _svc (whole lists of names in one call) once the new page is live.
- **js/report.js** rewritten: 3 calls per tab at once (sum, pivot, first page); changing a pivot select re-asks only the pivot; the data table is 25 rows a page
  (own pager, `data-no-page`), search waits 350 ms then asks the database; CSV = up to 5,000 rows (toast when there are more); labels put on in the page (`lab()`);
  month / weekday / day type in calendar order. The 60 s refresh in repair.js no longer redraws `#/report…`.
- Checked headless (fake database computing the same pivot / paging) at 375 / 768 / 1280: no JS error, nothing wider than the screen, pager 1–25 → 26–50,
  `<b>` / `<i>` in made-up data shown as text.

## Round 22 (11 Dec 2026, ?v=20261210p): หัวหน้างานโสตทัศนศึกษา sets up the loan equipment

- Owner: "เพิ่มสิทธิ์ staff-3@example.invalid ตั้งค่าห้องประชุมได้เฉพาะ อุปกรณ์ที่ให้ยืม (ไม่เกี่ยวกับคลังพัสดุ) และเป็น เจ้าหน้าที่, หัวหน้าฝ่ายงานโสตทัศนศึกษา และสิทธิ์ อนุมัติห้องได้ เท่านั้น".
- **Migration `20261211160000_svc_av_lead_equipment.sql`** (applied as svc_av_lead_equipment): svc_roles for that account = av staff, av lead, '*' approver
  (by_name 'ตั้งค่าโดยระบบ (คำสั่งเจ้าของระบบ)'; the account is Student Life role teacher, no repair / vehicle role). `svc_admin_equipment` now allows
  `private.svc_admin()` **or `private.svc_has('lead', 'av')`** — a rule by role, not by e-mail, so any future หัวหน้างานโสตทัศนศึกษา gets it.
  Rooms, people / roles, booking rules, system switches stay TK-ONE admin only. Rolled-back test 8 / 8 PASS (roles present; not svc_admin; add + edit equipment ok;
  room / roles / rules / tk switches refused; a plain teacher refused on equipment).
- **Site:** svc.js `S.canSettings()` (admin or av lead) opens `#/svc/admin`; `eqOnly()` (av lead, not admin) = one tab "อุปกรณ์ที่ให้ยืม" whatever `?tab=` says;
  sidebar link reads "อุปกรณ์ที่ให้ยืม" for them (repair.js nav), the ตั้งค่า button on the room pages too. Checked headless at 375 / 768 / 1280.

## Round 23 (14 Dec 2026, ?v=20261210q): admin MFA removed

- Owner: "ตัดการตั้งค่าของ MFA ของผู้ดูแลระบบออกให้หมด" — round 17 is undone.
- **Database** (`db/migrations/20261214090000_tk_admin_mfa_off.sql`, applied as tk_admin_mfa_off + tk_admin_mfa_off_leftover): `private.repair_has` /
  `private.veh_has` no longer look at the JWT `aal` claim — an admin row counts in any signed-in session (so tk_report_ok, svc_admin, veh_admin, tk_status.admin
  work at aal1). Every authenticator factor of repair / vehicle role holders was deleted from auth.mfa_factors (none left). Rolled-back test: repair admin and
  veh admin at aal1 = admin everywhere; a teacher = nothing, tk_set_status refused; definer + search_path '' + no anon unchanged.
- **Site:** `mfaScreen`, the boot aal check, sessionStorage `tk-mfa-skip` (and the unused `ss` helper), the "การยืนยันสองขั้นตอน" card on `#/me`, the `.tk-mfa` CSS
  and the "(ยืนยันสองขั้นตอน)" words of the report lock are gone. Student Life never asked for MFA (unchanged).
- Admin accounts now rely on the password only (+ Supabase's leaked-password check). The entry "TK-ONE" in an admin's authenticator app can be deleted.

## Round 24 (14 Dec 2026, ?v=20261210r): a service switched off is hidden from the site

- Owner (screenshot of จัดการระบบ): "ปรับหน้าจัดการระบบ ให้ปิดการรับข้อมูล และหน้าต่างซ่อนจากเว็บไปเลย และเปิดใหม่ถึงแสดงขึ้นมา".
- **Database** (`db/migrations/20261214100000_tk_service_off_hides.sql`, applied as tk_service_off_hides): `private.tk_gate` now runs BEFORE INSERT OR UPDATE (any column)
  on repair_requests / svc_bookings / veh_requests and, while that service is off, refuses EVERY change by a signed-in non-admin ("งาน… ปิดให้บริการชั่วคราว"):
  new requests and steps on requests already in the flow. TK-ONE (repair) admins pass; work without a signed-in user (cron / service role) passes.
  Maintenance keeps the old rule (only new requests refused). Rolled-back test 7 / 7 PASS (teacher refused while off, allowed while on; other service unaffected;
  admin allowed; system allowed; maintenance in-flow allowed; definer + search_path '' + no execute for anon / authenticated).
  Note: an executive account with a repair admin row is still refused by Student Life's read-only guard (not related).
- **Site:** `hid(k)` (repair.js) = service k is off and the person is not a TK-ONE admin. Hidden for them: its sidebar group, its report link / tab (report.js TABS),
  home apps, carousel slide, "รอคุณดำเนินการ" lines, the home cards (ห้องประชุมวันนี้ / คำร้องแจ้งซ่อมล่าสุดของฉัน; the other one spans the row),
  bell lines and its notices (by tag repair… / svc… / veh…, also no toast), search results; every route of it (also `#/r/<id>` from an old notice) shows
  "งาน… ปิดให้บริการชั่วคราว" + the admin's note. Its data is not loaded at all (Svc / Veh init, repair dashboard). When a switch changes, a user's open page
  reloads within 1 minute (not while a dialog is open) so the service disappears / comes back. Admins still see everything; the sidebar group says "(ปิดอยู่)".
  จัดการระบบ wording: "การให้บริการ (แสดง / ซ่อนจากเว็บ)", badges เปิดให้บริการ / ปิด · ซ่อนจากเว็บ, confirm texts say what users will see.
- The inventory menu (คลังพัสดุ) is NOT hidden with repair (own menu). Checked headless at 375 / 768 / 1280 (user with repair off, user with rooms off, admin):
  no JS error, nothing wider than the screen.

## Round 25a (16 Dec 2026, ?v=20261216a): repo renamed, required vehicle fields, room min / max people, names on the vehicle calendar

- Owner renamed the GitHub repo to **TK-ONE_SERVICE** → site https://student69-debug.github.io/TK-ONE_SERVICE/ ; clone that URL for deploys.
  Still open: redirect repo for the old /THK-Repair/ link, Supabase Redirect URL for the new path, Student Life's `#/repair` forward (`../THK-Repair/`).
- Plan of this round: docs/specs/2026-12-16-veh-svc-log-speed-design.md + docs/superpowers/plans/2026-12-16-veh-svc-log-speed.md (tasks 2–5 still to do:
  room services + auto-approve, vehicle allocation rules, history page, load speed).
- **Migration `20261216090000_veh_required_svc_capmin.sql`** (applied as veh_required_svc_capmin; rolled-back test PASS): veh_action submit requires
  ตามบันทึกข้อความ, เขต/อำเภอ, จังหวัด; svc_rooms.cap_min (check ≤ capacity): โดม 1000–4500, อินทนิลฮอล 200–500, เพชร 100–200, แก้ว 20–40;
  svc_save refuses attendees over the maximum; under the minimum = a non-blocking check note "(จองได้)"; svc_admin_room stores cap_min;
  veh_calendar (every staff member) now returns requester name, district, province — still no phone / purpose / passengers / files (full details only for the
  vehicle roles through the request's read policy).
- Site: required marks + checks in the vehicle form; calendar / upcoming show where + who; rooms show "min–max คน" (form, timeline, week, admin), the form hint
  warns under min and blocks over max; room dialog has จำนวนคนขั้นต่ำ.

## Round 25b–e (16 Dec 2026, ?v=20261216b): room services + auto-approve, vehicle allocation, history page, faster start

- **25b room services** (migration `20261216100000_svc_auto_approve.sql`, applied as svc_auto_approve; rolled-back test PASS): services are only
  งานโสตทัศนูปกรณ์ (ไมโครโฟนและเครื่องเสียง, จอภาพ, เจ้าหน้าที่ถ่ายภาพ) and งานสถานที่ (จัดโต๊ะเก้าอี้ + seating-plan file); old kinds kept `active:false`
  (an old booking still shows them as "(ยกเลิกแล้ว)"). The room unit gives no opinion any more. Opinion = พร้อม / ไม่พร้อม + note (required for ไม่พร้อม);
  no checklist. **All opinions พร้อม → approved automatically** (decided_name 'อนุมัติอัตโนมัติ (ความเห็นครบ)', holds confirmed under the same locks / rechecks as a
  manual approval; a booking without services is approved at once). **Any ไม่พร้อม → needs_revision** with the unit's note, holds released, requester told
  (owner: "ส่งกลับให้ผู้จองแก้"). Approvers keep reject / override for edge cases.
- **25c vehicle allocation** (migration `20261216110000_veh_allocation.sql`, applied as veh_allocation; rolled-back test PASS): a vehicle with a trip in the
  slot cannot be given again (exclusion constraint, as before); a shared ride only when the rider's whole time lies inside the host trip's time and seats are left;
  the officer's list sorts hosts by same อำเภอ → same จังหวัด → start time; new action `no_car` (officer / admin, reason) = "จัดรถให้ไม่ได้" → back to the requester;
  when a host trip is cancelled / rejected / sent back, its riders return to "รองานยานพาหนะจัดรถ" (trigger `veh_host_left`). The form shows which vehicles are free
  in the chosen time (one veh_calendar call per range, cached).
- **25d ประวัติการใช้งาน** (migration `20261216120000_tk_audit.sql`, applied as tk_audit; rolled-back test PASS: teacher 42501, range > 62 days refused,
  role save dedupe, search, anon no execute): `#/log`, sidebar ระบบ → ประวัติการใช้งาน, TK-ONE admins only. `tk_audit(from, to, service, q, offset)` (definer,
  repair admin) merges repair log, vehicle log, svc_audit, stock moves and the new `private.tk_admin_log` (trigger `private.tk_admin_audit` on the role / room /
  equipment / vehicle / settings / switch tables: who gave or removed which right, changed a room, turned a service off…; a role removed and given back in the same save
  is not logged). 100 rows a page, ≤ 62 days, filters date / service / text; a document number links to its request. Not redrawn by the 60 s refresh.
- **25e speed:** boot = two rounds of requests instead of five (profile, roles, switches, report access and the room / vehicle settings at once, then the lists and
  notices at once); sw.js caches stamped program files (`tk-static`, cache-first, older stamp deleted, localhost skipped, no data) — a second visit downloads
  ~0 KB of js / css / fonts. **Limits told to the owner:** the first visit still downloads everything; the database answers in ~0.1–0.3 s per round, the rest
  is the phone's network; Supabase compute / region and GitHub Pages are not ours to speed up; the repair list still loads the 500 newest rows at start.
- Checked: Edge syntax parse of svc / veh / repair / sw = OK; the history page layout at 375 / 768 / 1280 (nothing wider than the screen, buttons 44 px).
  **Not tried with real accounts:** auto-approve with real unit staff, no_car, the history page with live data, the service-worker cache on a real phone.
- **Round 25f (16 Dec 2026, ?v=20261216c):** room-booking list tables (คำขอของฉัน / รอฉันดำเนินการ / ทั้งหมดที่ฉันเห็น, every role) sort by document number,
  newest on top (EV-<พ.ศ.>-nnnn: year then number); drafts without a number come first, newest draft first (owner's screenshot). Page only.

## Round 27 (16 Dec 2026, ?v=20261216e, commit 4a6faa4): name TK ONE SERVICES
- Owner: "แก้ไขชื่อ TK-ONE SERVICE เป็น TK ONE SERVICES ในทุกที่ยกเว้น Repo".
- Changed: page title, sidebar, top bar, manifest, sw notification title, sign-in / maintenance texts, every "TK-ONE" in js / css / docs/gate-api-th.md.
- Database (migration 20261216190000_rename_tk_one_services): admin error messages of svc_admin_room / _rules / _equipment / _roles, tk_set_status, tk_audit (definer + search_path '' + no anon checked after) and help_faq 423–428.
- Kept: repo and URL TK-ONE_SERVICE, older notes in this file. Student Life has the old name only in code comments (unchanged).

- **Logos as WebP (same day, ?v=20261216f):** img/logo-full.webp (400×317, 128 KB → 17 KB), logo.webp (256, 35 → 7 KB), school-logo.webp (240, 95 → 27 KB; repair-request print header); the three PNGs removed. Encoded with headless Edge canvas.toDataURL("image/webp", 0.9) (no converter on this PC), transparency kept. favicon / apple-touch-icon / icon-192 / icon-512 stay PNG (iOS and the PWA manifest need PNG).

## Round 28 (17 Dec 2026, ?v=20261217a): student-teacher accounts refused
- Owner (via the TK HR session): "บัญชีน้องฝึกสอน เข้า TK-repair THK academic TK student life ไม่ได้" = Student Life role `intern` (นักศึกษาฝึกประสบการณ์, made 16 Dec 2026 for TK HR) must not use this site.
- repair.js boot: role intern → sign-in screen with "บัญชีนักศึกษาฝึกประสบการณ์ใช้ได้เฉพาะเว็บ TK HR …" (before the pending / parent check). The database already refuses them: intern is not `is_staff`, and every repair / svc / veh helper that lists 'pending' also lists 'intern' (TK HR migration hr_intern_role).

## Round 29 (17 Dec 2026): old /THK-Repair/ address forwards here
- Owner: "สร้าง repo THK-Repair ส่งต่อลิงก์เก่าเลย". New PUBLIC repo student69-debug/THK-Repair (created through the GitHub API with the git credential stored on this PC; `gh` is not installed), Pages main / root, commit 6dd9947. Files: index.html + 404.html (same page) = `location.replace("/TK-ONE_SERVICE" + rest of path + search + hash)`, so `#/…` routes, `#access_token…` sign-in / recovery links and ?query survive; noscript meta refresh; small Thai card with a 44 px link while it moves; sw.js = unregisters an old installed THK-Repair worker and clears its caches; README; .nojekyll. Nothing else may go in that repo.
- **Creating a repo with the old name ends GitHub's rename redirect for git URLs:** any clone whose remote is …/THK-Repair.git now pushes to the forward-only repo. Fixed for f:/thk one service/claude/THK-Repair (remote set to TK-ONE_SERVICE.git); check `git remote -v` in any other old clone.
- TK Life (owner, 17 Dec 2026): its บริหารทั่วไป tile now links ../TK-ONE_SERVICE/ with img/logo.webp (TK-Life commit fc16f93). Student Life main.js still forwards #/repair to ../THK-Repair/ (owner said not to change it) = two hops, works.

## Round 30 (17 Dec 2026, ?v=20261217b): hub-menu.json for TK Life + combined คำขอของฉัน page
- Owner (TK Life screenshot of the บริหารทั่วไป section): "ให้แสดง แจ้งซ่อม จองห้องประชุม ภาพรวมห้องประชุม ขอใช้รถ คิวการใช้รถ และคำขอของฉัน เท่านั้น"; asked which page คำขอของฉัน opens, the owner chose a NEW combined page.
- **hub-menu.json** (site root) = TK Life's contract (TK-Life docs/specs/2026-12-17-dept-menu-sections-design.md): [{label ≤40, icon = lucide name, route after #/, words}], ≤24 items, read live by TK Life (no-cache) and it REPLACES TK Life's own fallback list (js/menus.js) for บริหารทั่วไป, also in its menu search. Six items: new, svc/new, svc, veh/new, veh, my. **When a route here is renamed, fix hub-menu.json in the same commit.**
- **#/my = myAllPage (js/repair.js):** own repair requests (Store.list) + own bookings (Svc.list) + own car requests (Veh.list), newest created first, tabs ทั้งหมด / แจ้งซ่อม / ห้องประชุม / ขอใช้รถ with counts (`?s=repair|svc|veh`), buttons to file each, 100 rows max, a hidden service (hid) left out; rooms / cars show only what those lists hold (recent window + still open), said on the page. svc.js / veh.js export `badgeOf` + `whenOf` for it. Linked from the "ฉัน" page. Not in the sidebar (each service keeps its own คำขอของฉัน).
- Checked: syntax (Edge), JSON parse, the page rendered with sample rows and the real CSS at 375 / 768 / 1280 (page never wider than the screen; at 375 the tab bar scrolls sideways as everywhere; text escaped). Not tried with a real account.

## Round 31 (17 Dec 2026, ?v=20261217c): way back to TK Life
- Owner pasted the school-wide request "เพิ่มทางกลับไปหน้าเลือกฝ่ายของ TK Life" (same as Student Life / THK-Academic).
- Sidebar: first item `a.nav-hub` "กลับไปหน้าเลือกฝ่าย" (arrow-left, href ../TK-Life/, title "กลับไปหน้าเลือกฝ่าย (TK Life)"), then a NEW sidebar item "หน้าแรก" (#/) so this site's home stays one tap away on phones (menu button) too; theme.css `.nav a.nav-hub` = navy-50 tint + 6 px below (the Student Life white tint would not show on this light sidebar).
- Bottom bar (phones / tablets): "หน้าแรก" now always links ../TK-Life/ (same icon / text, title set). The top-bar house button and the brand still go to #/.
- The guard tablet keeps its own nav (no TK Life link: it is a shared gate device).
- Checked: syntax (Edge), sidebar + bottom bar with the real CSS at 375 / 768 / 1280 (page not wider, bottom หน้าแรก 48 px, back link 44 px). This site has no test suite and no "มีอะไรใหม่" page.

## Round 32 — car owner's name in the car registration dialog (owner, 18 Dec 2026)
Owner: "ส่วน modal ของการลงทะเบียนรถ อยากให้มีชื่อของเจ้าของรถด้วยเพื่อติดตามได้ง่ายขึ้น".
- js/sec.js carForm: required field "ชื่อเจ้าของรถ" (name owner_name, 2–100 chars), prefilled with the signed-in person's name (Store.profile.name) for a new car, the stored owner_name when editing; saveCar sends owner_name. รถของฉัน table shows "เจ้าของ: …" under the plate. รถทั้งหมด already showed owner_name.
- Migration db/migrations/20261218090000_sec_vehicle_owner_name.sql (applied 18 Dec 2026; patches sec_vehicle_save in place with checked replace()): p.owner_name 2–100 chars, missing (old open pages) = private.sec_actor() as before; on edit, empty keeps the old name. Function still definer + search_path '' + no anon. Rolled-back test as a teacher: insert / update keep the given name, 1 letter refused, no name = account name.
- owner_name is free text (the owner may be a family member); the account that registered stays in owner_user / by_user.
- ?v=20261218a. Checked: syntax (Edge), dialog at 375 (frame) / 768 / 1280 with the real CSS: nothing wider than the screen, owner field 44 px.

## Round 33 — performance phase 2 (owner, 18 Dec 2026: "ทำทั้งหมดเลย" on the shared-database audit)
- js/sec.js `S.startAlert`: the emergency banner listens on the **private Broadcast topic `sec-alert`** (`sb().channel('sec-alert', { config: { private: true } }).on('broadcast', { event: 'change' }, …)`) instead of `postgres_changes` on sec_incidents. A DB trigger `zz_rt_ping` on sec_incidents sends the ping (`private.rt_ping`, migration perf_phase2 in the Student Life db/migrations); realtime.messages policy "staff receive app pings" lets only staff read `sec-alert` / `dc:%`. The 60 s refresh of sec_active stays as the fallback. Commit 2e61275, ?v=20261218b.
- The supabase_realtime publication is now EMPTY (discipline_checks, sec_checkins, sec_incidents removed). **A new live feature = Broadcast from a trigger + a topic added to that policy, never postgres_changes.**
- **Never raise errcode 40001** (PostgREST retries it forever; 15–17 Dec 2026 it held the CPU at 100% for two days): use PT409. Check after every migration: db/tests/no_retry_errcode.sql (expects 0 rows).
- Not tried with a real emergency on two devices; syntax checked in headless Edge.

## Round 34 — room booking roles, trial cleanup, vehicle sort + driver push, move-car removed (owner, 18 Dec 2026)
Commit 32fdb49, ?v=20261218c; migration tk_trial_cleanup_driver_push (Student Life private git db/migrations/20261218120000_…).
- **Room-booking roles dialog (svc.js `roleDialog`, `liveUnits()`, `unitHelp()`; css .sv-h / .sv-roles / .sv-role):** follows the rules since round 25b. Three sections: (1) ให้ความเห็นความพร้อม = only the live units (av, facility), staff / lead ticks, AV lead also sets up loan equipment; (2) การอนุมัติ = หัวหน้างานห้องประชุม (`room` lead: small bookings without services, ≤ small_max_people), ผู้อนุมัติ (`*`/approver), ผู้อนุมัติแทน / override (`*`/override); (3) สิทธิ์เดิมที่ไม่ได้ใช้แล้ว (media, catering, reception, room staff): ticked by default, untick = removed on save. People table shows old roles as grey "· ไม่ได้ใช้แล้ว" badges. Save = `svc_admin_roles` as before (database unchanged). The svc list sort by doc number (desc) already existed (round 25f).
- **Trial records removed:** svc_bookings EV-2569-0001…0011 and veh_requests VEH-2569-0001…0005 (children by cascade). Every row was backed up first in **private.tk_trial_backup** (src, doc_no, row jsonb, at; RLS on, no grants): svc_bookings 11, services 33, holds 33, checks 102, reviews 24, audit 73, veh_requests 5, veh_holds 3. Counters NOT reset: next numbers EV-2569-0013 / VEH-2569-0007. Storage files of those records stay in their buckets (storage can't be deleted from SQL).
- **Vehicle lists (veh.js listPage):** every tab sorted drafts first, then by doc number highest first (year × 1e6 + number), then created_at.
- **Pickup driver notified:** trigger `private.veh_driver_push()` (definer, search_path '', no execute grants) AFTER UPDATE OF driver_user, status on veh_requests, only mode school, share_of null, driver_user set: new / changed driver → veh_notify "คุณได้รับมอบหมายให้ขับรถ (รออนุมัติ)"; status → approved → "เที่ยวรถที่คุณขับได้รับอนุมัติแล้ว" (url #/repair/veh/r/<id>, tag veh-driver; errors swallowed). Only vehicles without a regular driver (pickup กง5976) have a driver_user; vans / truck drivers have no account. Rolled-back test: allocation 1 notice, approval +1.
- **แจ้งย้ายรถ removed:** sec.js (no sec_move_requests read, routes / pages / bell / overview cards / gate-tablet list gone; an old #/sec/move link opens the overview), repair.js (nav, bottom nav, home tile). Database: execute on sec_move_request / sec_move_action revoked from public, anon, authenticated; table, functions and old rows kept (nothing deleted).
- Not tried with real accounts: the role dialog (syntax-checked in Edge only, not opened in a browser), the driver's phone notification.
- **Car owner name = the teacher (owner, 18 Dec 2026: "ให้ใส่เป็นชื่อของครูเพื่อผูกกับชื่อในฐานข้อมูลได้ ไม่ต้องเป็นเจ้าของ"; migration sec_vehicle_owner_is_teacher, commit 6f7f050, ?v=20261218d):** sec_vehicle_save now stores the caller's profile name on a new car (typed name ignored) and, when a linked car is edited, the linked teacher's profile name; only a car without owner_user (imported) keeps a typed name. Form field "ชื่อครู (ผู้ใช้รถ)" is read-only (`.input.locked`) unless the car is unlinked; list labels "เจ้าของ" → "ครู". Rolled-back test: typed another name → stored = teacher's profile name. 93 of 262 linked cars still carry an older different name (not changed; owner decides).

## Round 35 (20 Dec 2026) — sidebar / home simplified, night mode, move-car back (commit c7c6b42, ?v=20261218e)
Owner, with 3 phone screenshots: "drop down ที่ sidebar ให้มีเฉพาะชื่อ เมนูที่ให้บริการ … ตัดปุ่มขีด 3 ขีด … ใส่โหมดกลางคืนแทนกระดิ่งด้านบน ใช้กระดิ่งด้านล่างแทน … hero เพิ่มงานรักษาความปลอดภัย … card การขอใช้รถ แบบแจ้งซ่อม แจ้งย้ายรถ … แอปของฉันเฉพาะแบบฟอร์มขอใช้บริการ … ป้อมยามให้ครูทั่วไปเห็นเพื่อค้นหารถครู … ปุ่มหน้าแรกด้านล่างเปลี่ยนชื่อเป็นหน้าหลัก".
- **Sidebar (repair.js `groups()` / `nav()`):** flat, one link per service (หน้าแรก, แจ้งซ่อม, จองห้องประชุม, ขอใช้รถ, งานรักษาความปลอดภัย, คลังพัสดุ, รายงาน, ระบบ) — no dropdowns, `navFold` gone. Every page of a service shows the service's own pages as a pill row `<nav class="svc-sub">` (`subNav()`, only when the group has ≥2 items; one scrolling row of 44 px pills on phones). A new page must be added to its group's `items` and `re` in `groups()`. Guard device unchanged (ป้อมยาม + แจ้งเหตุฉุกเฉิน only).
- **Top bar:** hamburger `menu-btn` removed; `data-action="theme"` moon / sun button → `setTheme()` (localStorage tk-theme, meta theme-color). `js/theme-init.js` in the head applies the stored theme before paint (no flash). **css/dark.css** = `html[data-theme="dark"]` variables + dark variants of pastel parts (badges, notices, hero slides s2–s5, nav active, hm-notif); printed forms (.pk22, .pk03, .rp-preview, sign pad, #print-sheet) stay white. New pastel components need a dark variant in dark.css. On ≤820 px the top bell button is hidden (the bottom-bar bell opens the same box).
- **Home:** hero slide s5 = งานรักษาความปลอดภัย (live incident headline / my cars / open move requests; buttons แจ้งเหตุฉุกเฉิน or ศูนย์สั่งการ, แจ้งย้ายรถ, ป้อมยาม). แอปของฉัน = forms only: แจ้งซ่อม, จองห้องประชุม, ขอใช้รถ, แจ้งย้ายรถ, ป้อมยาม (last two when sec is on). Cards: ห้องประชุมวันนี้, คำร้องแจ้งซ่อมล่าสุดของฉัน, คำขอใช้รถของฉัน (`Veh.list` own, top 5), แจ้งย้ายรถ (`Sec.myMoves()`, top 5). Bottom bar first item label = "หน้าหลัก" (still ../TK-Life/).
- **แจ้งย้ายรถ restored** (round 34 removal reverted with `git apply -R` of the 32fdb49 sec.js diff); RPC grants restored in migration **sec_move_back_teacher_find** (claude/db/migrations/20261220100000_…).
- **ป้อมยาม for every teacher:** `#/sec/gate` = guards → gatePage (sec_lookup, photo, log); others → `findPage` = `sec_find(p_plate)` (SECURITY DEFINER, search_path '', `private.is_staff()`, ≥3 chars, active cars only, returns kind / plate / province / sticker / teacher name / dept — no photo, status or gate log; anon none) + "แจ้งย้ายรถ" link per hit. Rolled-back: teacher 1 hit, parent refused 42501, anon no execute.
- Checked with the fake-data harness at 375 / 768 / 1280, light + dark: nothing wider than the screen. Not tried with real accounts / a real phone. Open: 93 linked cars whose owner_name differs from the account name — owner not answered, unchanged.

- 20 Dec 2026 later (owner: "เพิ่มภาพรวมงานแจ้งซ่อม"): แอปของฉัน has a tile ภาพรวมงานซ่อม (#/board, a2, only when repair is on) after แจ้งซ่อม; ?v=20261218f.

- 20 Dec 2026 later (owner: "เพิ่มเมนูป้อมยามข้างแจ้งย้ายรถ · แถบสีขึ้นตรงรูปบ้านเมื่ออยู่หน้าแรก"): security overview head has ป้อมยาม for every teacher when vehicles are on (blue for guards, secondary for others → findPage); setPage toggles `.topbar .home-btn.on` only on หน้าแรก (style already in theme.css). dark.css: dark variants for `.svc-st` number cards and `.cards-row .stat:first-child`. ?v=20261218g.

- 20 Dec 2026 later (owner: "ขยายการ์ดให้เต็มแถว · ป้อมยามให้เฉพาะบัญชี รปภ. ที่ให้สิทธิ์บันทึกเข้าออก ครูทั่วไปเห็นข้อมูลอย่างเดียว · ฝ่าย/กลุ่มจากงานแจ้งซ่อม · แจ้งย้ายรถบังคับรูป ส่งถึงเจ้าของรถและหัวหน้างาน"; migration **sec_gate_guard_only_move_photo**, ?v=20261218h): `sec_gate_log` now needs `private.sec_has('guard')` (= sec_roles guard on a profile with role security) — heads / admins / teachers only view (page shows "ดูข้อมูลอย่างเดียว" instead of the in / out buttons, `S.isGuardDevice()`); **no guard account existed on 20 Dec 2026 (1 head only)**, so nobody can record until the admin gives a security account the guard role. sec_move_requests.photo (check `<id>/move-*.jpg`); page uploads to sec-files `<new uuid>/move-<t>.jpg` (private.sec_upload_ok branch: staff, unused folder, 20 files a day), then `sec_move_request(p {id, photo, …})` requires that file owned by the caller; storage policy "sec move photos read" = may read the move row (reporter, car owner, sec_reads_all) or the uploader. Linked car → owner AND sec heads notified ("แจ้งย้ายรถ (แจ้งเจ้าของแล้ว)"); unlinked → guards + heads as before. moveDetail shows the photo (`.mv-pic`). Car form ฝ่าย / กลุ่มสาระ = select of `TK.DEPTS` (old typed value kept). `.cards-row>.stat:only-child` spans the row. Not copied to Drive (sec-files car photos are not either). Rolled-back: teacher gate_log refused, move without photo refused, with photo found + 2 notices, upload rule true / false.

- 20 Dec 2026 (owner: "เปลี่ยนชื่อรถ 93 คันให้ตรงกับบัญชีครูเลย"): sec_vehicles.owner_name set to profiles.name for the 93 linked cars that differed (data change, run as one transaction). Old names backed up in private.tk_trial_backup src = sec_vehicles_owner_name_20261220 (doc_no = vehicle id, row = {id, owner_name}); undo = update from that backup. After: 264 linked cars, 0 differ. Unlinked (imported) cars untouched.

- **No real e-mail addresses in this repo (owner, 20 Dec 2026):** it is public. The 3 staff addresses in this file and in 4 migrations were replaced by staff-1..3@example.invalid. Those migrations are already applied; the database was not touched. To run them again on another database, put the real address in by hand and never commit it.

## Round 36 (20 Dec 2026, branch `five-s`, ?v=20261220a) — กิจกรรม 5ส. — BUILT, **DATABASE INSTALLED + SITE LIVE 20 Dec 2026, SWITCH OFF**
- Owner approved the design + plan (20 Dec 2026). Still to be confirmed one by one by the owner: merging / pushing to `main`, switching it on.
- **Trial run on the real database (20 Dec 2026, owner approved, everything rolled back; nothing left behind, checked after):** all three migrations install and their undo steps give back the 4 shared functions unchanged. fs_core 56 / 58 (2 = same-statement snapshot in the test itself), fs_inspect + fs_reports 88 / 89 (the miss: the executive picked by the test also holds repair role `admin`, and the item had no version, so it was answered as a conflict without a write; a plain executive was not tried). Covered: roles, photos (storage policies), notices, conflict / resend, confirm / return / edit / cancel, relink, two accounts with one name, reports, switch off, rights. With 18,204 reports in the term: feed 12 ms, board 4, submit 35 rooms 9, month 39, mine 32, person 327 (875 KB), year 290. `fs_today` was replaced by a fixed Monday for this run. Not covered: real accounts in a browser, real uploads, push on a phone. Test script (not in the public repo): THK-Repair/db/tests/five-s-rolled-back-test.sql.
- **Installed on the real database 20 Dec 2026 (owner approved), switch OFF.** Recorded there as 20261220125316 fs_core, 20261220125506 fs_inspect, 20261220125510 fs_reports (the files here keep their planned numbers). Checked after: all 56 function bodies equal these files (only comments left out), all SECURITY DEFINER + search_path, anon runs none, only the 2 photo checks of `private` are callable, 8 tables RLS on / no grants / readonly guard, bucket private; a teacher gets `fives: false` and `fs_me` off. The full Student Life security-check was not run. Merged and pushed to `main` the same evening (owner approved). Next, each needs the owner: data + team, switch on. Rooms / terms / team are still empty.
- Database (prefix `fs_`, our schema objects only): `20261220120000_fs_core` (terms, places, owners, last-period teachers, team, Excel import, switch `private.tk_switch.fives` default off), `…130000_fs_inspect` (reports, confirm / return / edit / cancel, results, bucket `fives-files`), `…140000_fs_reports` (monthly / person / year). Each has a `.rollback.sql`. Tables have RLS on and no grants: everything goes through `fs_*` RPCs that check the role.
- Site: `js/fives.js` + `css/fives.css` load only when a `#/5s` page opens. Pages: `5s` results, `5s/check`, `5s/confirm`, `5s/me`, `5s/report` (A4 + Excel), `5s/team`, `5s/setup`. Hooks in `js/repair.js` (`fivesOn`, `loadFives`, `fivesPage`, `Store.student`). `tk_status().fives` undefined (not installed) = nothing shows at all.
- Student accounts (role `parent`) get in only while the switch is on and then see only 5ส. pages (every other route → `#/5s`, no other lists are asked). They sign in at the Student Life student page first. Nothing was changed in Student Life (owner: no button there).
- Rules: owner, last period and advisor are counted apart, never added; several owners each count once; only confirmed reports count; a head's own report is confirmed at once, an inspector's waits; "ไม่สะอาด" needs two photos; responsible people are saved with the report when it is sent.
- Unsent rooms and photos stay in memory while the site is open (leaving the page asks; closing the tab warns). Nothing is kept on the device.
- Photos are not copied to Google Drive yet: Student Life's `drive-sync` would need the bucket `fives-files` (their repo, ask them). Draft request: `docs/fives-drive-request.md`.
- After the independent review (20 Dec 2026): `fs_person_set` (admin picks the account of a name: two accounts with one name, or a name written differently; applies to that name in every room of the term and its reports), `fs_choices` keeps such choices through a new Excel import, `fs_shared` marks names with two accounts, `fs_link` also fills the empty account of reports sent before the teacher signed up. Team page takes `?t=<term>` so a draft term gets its team before it is opened. Renaming an area keeps the advisors of a class that left it.
- Known and left as they are: after the term's end date the inspector is told only when sending; a resend after midnight is refused although the first send was saved; a head's edit of a returned report replaces the shown return reason; a one-letter teacher name in the form gives a raw database message; two different teachers with exactly the same name in one term cannot be told apart.

## Round 37 (20 Dec 2026, branch `building-heads`, ?v=20261220b) — building heads from the order 621/2569
- Data of term 2/2569 was imported by the owner and compared with the files: 170 rooms, 144 areas, 247 room owners, 214 advisors, all rows equal. The term is still a draft and the switch is off.
- Written to the database on the owner's order: 20 head duties (18 people, 2 per building) in `fs_team`; 5 new `bhead` repair roles (13 existed). Logged in `private.tk_admin_log` and `registry_history`.
- Buildings 3 and 8 have one head per floor group on paper; 5ส. has no floor level, so both heads may confirm the whole building.
- `HEADS` in repair.js: both heads of every building (21 choices). The spelling must match the teacher's account, because `repair_bheads` finds the signer by name (the building 7 entry was misspelt, so any head could sign). A remembered choice that is no longer in the list is dropped.

## Round 38 (21 Dec 2026): ป้อมยาม + 5ส. on TK Life's first page
- Owner (TK Life screenshot of the บริหารทั่วไป card): "เพิ่มเมนูป้อมยาม และ 5ส มาที่หน้าแอพแรกด้วย".
- hub-menu.json now has 8 items (TK Life SHOW = 8, so all show, no "ดูทั้งหมด"): after คิวการใช้รถ → ป้อมยาม (scan-line, sec/gate) and กิจกรรม 5ส. (sparkles, 5s); คำขอของฉัน stays last. No `roles` filter: teachers see ป้อมยาม as on this site's home (view only; only guard accounts record, the database decides).
- While the 5ส. switch is off, #/5s falls back to this site's home for everyone but admins. No site code changed, so no ?v= bump.

## Round 39 (21 Dec 2026) — ผู้มาติดต่อ + ไม้กั้นใช้งานไม่ได้ + เครื่องยิง QR (?v=20261221a)

- Owner: "ตรวจสอบไฟล์ข้อมูลรถที่นำเข้าไปใหม่ และทำสติกเกอร์ออนไลน์ หรือ โค้ด ใช้เมื่อไม้กั้นชำรุด" + "ดำเนินการตามข้อเสนอ" (visitors). Migration 20261221090000_sec_visitors_broken_gate (+ rollback), applied; rolled-back test 27/27 PASS.
- **public.sec_visitors** (RLS: security / executive or the teacher being met; select only; zz_readonly_guard; cron purge-sec-visitors 365 days). Writes: `sec_visitor_save(p)` (guard; refuses a registered active plate / a live duplicate; until = now+10 min … now+24 h; photo `<id>/visit-*.jpg` in sec-files owned by the caller; 300/day; gate event in; notice to meet_user tag sec-visitor), `sec_visitor_out(id, gate)`, `sec_meet_find(q)` (guard, staff names ≤10).
- **Camera:** `api_gate_check` → reason `VISITOR` (allow) for a live visitor; dir out closes the visit. Both api_gate_check and api_gate_list now return `until` (api_gate_list dropped + recreated, same grants; visitors of the last 2 days).
- **`sec_gate_broken(code, note)`** (guard): closure now → 23:59 Bangkok, new pass codes, notifies owners + heads. `sec_gate_open` now guard too (was head only).
- Site (sec.js): gate page card = บันทึกผู้มาติดต่อ · ไม้กั้นใช้งานไม่ได้ / กลับมาใช้ได้แล้ว · box for a USB QR scanner (#gt-pass → #/sec/pass/<24 hex>) · ผู้มาติดต่อวันนี้; not-found result has "บันทึกเป็นผู้มาติดต่อ"; route + menu `#/sec/visitors?d=` (S.canVisitors = readsAll; teachers reach it from the notice, RLS shows only their own).
- Defaults chosen by Claude (owner said "ดำเนินการตามข้อเสนอ"): open automatically on the way out, right until 17:00 (or now+2 h when later), car photo optional, no ID-card photo, met teacher notified.
- Vehicle file of 21 Dec 2026 (Downloads, not in repo): every plate already in the DB (456 distinct), 1 bad plate row, 1 car/moto conflict, many duplicate rows; the file's ลำดับ is not the sticker number. Unlinked cars get no online pass until the owner presses "นี่คือรถของฉัน".
- Company document: docs/gate-api-th.md updated (VISITOR, until, speed advice, broken gate, PC note); copy + PDF in "f:/thk one service/เอกสารบริษัทไม้กั้น/".
- Checked: harness 375 / 768 / 1280 (no overflow, dialogs open, text escaped); advisors = accepted kinds only.
- Same day (owner: "ทำข้อโหลดรายชื่อครูครั้งเดียวเลย"; migration 20261221100000_sec_meet_find_all + rollback, ?v=20261221b): `sec_meet_find(null)` returns every staff id + name (guard only, ≤2000, 244 rows ≈7 ms); visitDialog loads it once (`meetList()`, memory 10 min, failed load not kept) into the datalist, typing filters in the browser — was one request per typed name. Rolled-back test: head 244 rows, search still 10 max, teacher / anon 42501.
- Same day (owner: "ทำข้อบันทึกออกลบแถวในหน้าเลย"; ?v=20261221c, page only): บันทึกออก removes only that row (empty table → empty notice) + toast, no T().render() — one request instead of a whole gate-page reload. Tested in the harness at 375 / 1280.

## Round 40 (22 Dec 2026) — ค้นหาป้ายทะเบียน + ลงทะเบียนรถ on the home page (?v=20261222a, page only)

- Owner: "เปลี่ยนปุ่มกดที่ชื่อป้อมยาม เป็นชื่อค้นหาป้ายทะเบียน · เพิ่มการลงทะเบียนรถ แอพลงในหน้าแรกของ TK one ด้วย". Home tile + sidebar item for #/sec/gate now read "ค้นหาป้ายทะเบียน"; page titles inside and the tablet nav keep ป้อมยาม; hub-menu.json (TK Life) NOT changed — needs its own order.
- New home tile "ลงทะเบียนรถ" (a7, circle-plus) → #/sec/my?add=1: myPage(q) opens the add-car dialog at once and replaces the address with #/sec/my so a redraw does not reopen it. Same rights as before (sec_vehicle_save).
- Checked in the harness at 375 / 768 / 1280: 8 tiles in 2 rows on a phone, dialog opens, no overflow.

## Round 41 (22 Dec 2026) — เบอร์โทรรถ + ชื่อเมนู TK Life (?v=20261222b)

- Owner (TK Life screenshot): "แก้ชื่อให้ เป็นค้นหาป้ายทะเบียน · การลงทะเบียนให้ใส่เบอร์โทรด้วย · ผมจะนำเข้าข้อมูลที่มีเบอร์โทร ด้วย". hub-menu.json item sec/gate label → "ค้นหาป้ายทะเบียน" (words keep ป้อมยาม).
- Migration 20261222090000_sec_vehicle_phone (+ rollback): sec_vehicles.phone (^0[0-9]{9}$, column grant select to authenticated; RLS = owner / claimer / security / executive; NOT in sec_find for every staff); private.sec_phone (first 10-digit number from 0, 9 digits → 0 added); sec_vehicle_save stores / keeps phone (bad phone refused); sec_import takes phone and also updates the phone of cars already in the system (returns phones); sec_lookup returns phone (dropped + recreated, authenticated only). 20261222091000_sec_vehicle_phone_required: new cars need a phone (applied after the site was live so an old cached page never failed). Rolled-back tests passed (owner save, bad phone, edit keeps, other teacher 0 rows, head / lookup read, import new + existing + idempotent, teacher import / lookup / anon refused).
- Site: car form phone field (UI.numAttrs phone, required); all-cars list + gate result show a tel: link (telHtml, digits only); search matches phone; import reads a เบอร์/โทร/phone/tel column (phoneOf = same rule) and reports "ใส่ / ปรับเบอร์โทร n คัน". Harness 375 / 768 / 1280.

## Round 42 (22 Dec 2026) — นำเข้ารถ: ตรวจก่อนลงข้อมูล (?v=20261222c)

- Owner: "ผมนำเข้าไฟล์ไปแล้ว ให้ตรวจสอบ รายการที่มีครูเจ้าของแจ้งยกเลิกแล้ว และทีมีครูลงทะเบียนเข้ามาใหม่ให้ตรวจก่อนจะลงข้อมูล". Found: the import of 22 Dec 10:38 Bangkok re-added the 5 cars teachers had set "เลิกใช้" (21 Dec) as new active rows with new sticker numbers (old check looked only at live rows); 0 phones were stored by that import (the page sent no phone column — likely the old cached page or an unrecognised header); the 5 teacher-registered (self) cars were not duplicated. The 5 re-added rows were NOT changed — waiting for the owner.
- Migration 20261222110000_sec_import_check: sec_import(p_rows, p_dry default false) (old 1-arg dropped; old calls still work): a plate whose only rows are retired / rejected is skipped (cancelled + cancelled_plates from the file); an existing self-registered car keeps the phone the teacher typed (self_kept), empty phones are filled; p_dry only counts. Rolled-back test: dry wrote nothing, real run added 1, cancelled plate stayed retired, self phone kept, import phone set, teacher / anon 42501.
- Site importTab: after choosing a file the page runs the dry run and shows a table (new / existing + phones / self kept / cancelled skipped / bad) + CSV of cancelled plates; นำเข้า asks with the counts, then runs for real. Harness 375 / 768 / 1280.

## Round 43 (22 Dec 2026) — ค้นหาป้ายทะเบียน ทุกที่ + เบอร์ตอน "นี่คือรถของฉัน" (?v=20261222d)

- Owner (screenshot of the gate page): "เปลี่ยนจากป้อมยาม ให้เป็น ค้นหาป้ายทะเบียนทั้งหมด · ตอนยืนยัน นี่คือรถฉันให้ใสเบอร์โทนด้วย". Page title / heading of #/sec/gate (guard and teacher view) and the guard-tablet top nav = "ค้นหาป้ายทะเบียน" (tablet bottom bar "ค้นหาทะเบียน", short). Kept on purpose: "แท็บเล็ตป้อมยาม" (the device / pairing tab) and comments.
- Migrations 20261222130000_sec_claim_phone (+ 20261222131000 required, applied after the site was live): sec_vehicles.claim_phone (check, column grant; same RLS); sec_vehicle_claim(plate, province, p_phone) (old 2-arg dropped): bad phone refused; claim stores claim_phone; an owner claiming their own car ("mine") updates the phone; sec_vehicle_decide claim_ok → phone = coalesce(claim_phone, phone), claim_no clears it (patched in place, 3 points checked). Rolled-back test: bad phone, claimer + head read claim_phone, other teacher 0 rows, claim_ok moves the phone, owner mine sets phone, anon 42501.
- Site: claim dialog phone field (required, phoneOf), all-cars claim badge shows the claimer phone (tel link). Harness 375 / 768 / 1280.
- Same day (owner: "เปลี่ยนรถ 5 คันเป็นเลิกใช้เลย"): the cars re-added by the 10:38 import set to retired (decided_name "ระบบ (ครูแจ้งเลิกใช้แล้ว)", note "นำเข้าซ้ำ 22 ธ.ค. 2569 · ครูแจ้งเลิกใช้ไว้แล้ว"); 4 changed by this update, the 5th had already been set เลิกใช้ again at 11:10 (by its teacher / a head). After: 0 live cars over a cancelled plate, 455 active, 12 retired. Rows kept (no delete).

## Round 44 (22 Dec 2026) — no "ป้อมยาม" left on any button / text (?v=20261222e, commit 01ce036)
- Owner (screenshot of the security overview): "ปุ่มกด หรือข้อความที่เป็นคำว่า ป้อมยาม ให้เปลี่ยนเป็นคำว่า ค้นหาป้ายทะเบียน ทั้งหมด". Page-head button, home card button + its text ("ค้นหารถครูด้วยป้ายทะเบียน"), "กลับหน้าค้นหาป้ายทะเบียน", and the guard tablet = "แท็บเล็ตค้นหาป้ายทะเบียน" (settings tab, pairing card, device page, revoke confirm); placeholder "แท็บเล็ตประตูหน้า". Code comments, routes (#/sec/gate, #/sec/device) and the DB are unchanged. New text must not use the word ป้อมยาม.
- Phone check after the owner's new import (same day, counts only): file had phones for 98 plates, 94 in the DB; missing = 1 cancelled car, 2 non-mobile numbers (9 / 11 digits), 1 lost because a later duplicate row of the same plate had no phone. Offered (not built): keep an earlier row's phone on duplicates; admin CSV of cars without phone / shared numbers.

## Round 45 (23 Dec 2026) — แจ้งเหตุฉุกเฉิน on both home pages + phone check (?v=20261223a)
- Owner (TK Life + TK ONE screenshots): "ทำทั้ง 2 ข้อเลย · เพิ่ม ปุ่มกด แจ้งเหตุฉุกเฉิน ลงในหน้า tk life และ tk one". TK Life shows only 8 items per department (its js/app.js SHOW = 8, the 9th hides under "ดูทั้งหมด"); asked, owner: "ตัดภาพรวมห้องประชุมออก แล้วเอาไว้หน้าสุด" → hub-menu.json = แจ้งเหตุฉุกเฉิน (siren, sec/sos) FIRST, ภาพรวมห้องประชุม removed (its words moved to จองห้องประชุม; the page itself is unchanged in TK ONE), still 8 items. TK ONE home "แอปของฉัน": tile a9 (red) แจ้งเหตุฉุกเฉิน → #/sec/sos first whenever the security app is loaded.
- Import: duplicate plates still newest-row-wins, but the phone of an earlier row is kept when the newest row has none (S.importRows).
- รถทั้งหมด: head / admin button "ตรวจเบอร์โทร" (blue) → dialog with counts of live cars (not retired / rejected) without a phone and numbers used by more than one car (+ how many have different owner names, spaces ignored), each with a CSV download (`S.phoneSets(list)`). Built from the list the page already has (same RLS: guard / executive / head read all cars); no DB change. Harness 375 / 768 / 1280: button 44 px on phones, dialog full width, no overflow; merge + sets checked with made-up rows.

## Round 46 (23 Dec 2026) — แจ้งผู้มาติดต่อล่วงหน้า (?v=20261223b)
- Owner asked how the system handles 3 barrier cases (registered car / plate told in advance / walk-in). Registered + walk-in already worked; "told in advance" only through a guard and ≤ 24 h. Owner: "ทำเลย ครูแจ้งได้เลย เผื่อก่อน 30 หลัง 60 นาที".
- Migration 20261223090000_sec_visitor_booking (+ rollback; applied with apply_migration): sec_visitors + valid_from, booked, arrived_at (default now(); old rows = in_at), cancelled_at, check valid_from < valid_until, index on by_user where booked. **`sec_visitor_book(p)`** any staff (private.is_staff): plate / name / purpose / optional phone, from–to ≤ 12 h, ends in the future, starts ≤ 30 days ahead, not an active registered plate, no overlapping live row of the same plate, 20 bookings a day per teacher; stored with in_at = valid_from = start − 30 min, valid_until = end + 60 min, meet_user = the booker (so RLS shows it to them). **`sec_visitor_cancel(id)`** booker or sec_head, before arrival (sets cancelled_at + out_at). Patched in place (checked replace): api_gate_check (visitor only when valid_from ≤ now; first "in" sets arrived_at + notifies the booker "ผู้มาติดต่อที่คุณนัดมาถึงประตูแล้ว"), api_gate_list (allow false before the window), sec_visitor_save (a later booking does not block a walk-in). **Bug fixed on the way: private.sec_notify used `u <> auth.uid()`, which drops every receiver when there is no signed-in user (camera calls as anon) → now `is distinct from`.**
- Rolled-back tests 20 + 2 PASS (overlap / 31 days / 13 h / bad phone refused, other teacher sees 0 and cannot cancel, camera before window NOT_FOUND, in window VISITOR, arrival notice once, cancel after arrival refused, cancelled plate denied, head cancels, anon refused, no anon grants). Advisors = accepted kinds.
- Site: ผู้มาติดต่อ menu for every staff member (S.canVisitors = true): button "แจ้งผู้มาติดต่อล่วงหน้า" (bookDialog; `#/sec/visitors?book=1` opens it), table badges นัดล่วงหน้า / นัดไว้ / รอมาถึง / ไม่ได้มาตามนัด / ยกเลิกนัด, time = booked window + "ไม้กั้นเปิด" window, ยกเลิกนัด (booker / head), card "นัดล่วงหน้า (ตั้งแต่พรุ่งนี้)"; gate page "ผู้มาติดต่อวันนี้" now excludes later days' bookings; บันทึกออก only after arrival. docs/gate-api-th.md: VISITOR row + note (company program unchanged). Harness 375 / 768 / 1280 OK, text escaped. Not tried with a real camera / real accounts.

## Round 47 (23 Dec 2026)
- hub-menu.json (owner: "แทนที่ปุ่มกด ลงทะเบียนรถ มาแทน คิวการใช้รถ"): item 5 คิวการใช้รถ → ลงทะเบียนรถ (circle-plus, route `sec/my?add=1` = opens the add-car form; TK Life's cleanMenu allows `?=`). Still 8 items. คิวการใช้รถ remains inside the app (#/veh). TK Life devices keep the old menu up to 6 h.
- 5ส. report, tab รายเดือน (owner: "ให้เลือกช่วงเดือนได้ ตั้งแต่เดือน - จนถึงเดือน"): js/fives.js reportPage has selects ตั้งแต่เดือน (`m`) / ถึงเดือน (`m2`, omitted from the address when equal); swapped if reversed; more than 12 months → start moved to 12 months before the end (fs_report refuses > 366 days). Print title "ประจำเดือน X" for one month, "ระหว่างเดือน X – Y" for a range; file name carries the range. No DB change (fs_report already took from / to). Harness 375 / 768 / 1280: rpc from/to right, 13-month request cut to 12, no overflow, controls 44 px.
- 24 Dec 2026 (owner: "นำที่ระงับการใช้งานออกจากฐานข้อมูลเลย ทั้งเจ้าของเองยืนยันเอง"): deleted the 3 sec_vehicles rows with status suspended (incl. the 2 old digits-only plates of 23 Dec and the owner-linked ones); none had gate events or move requests. Left: 456 active, 12 retired (ยกเลิกแล้ว, not deleted — waiting on the owner).
- 24 Dec 2026 (owner: "ลบ 12 คันที่ยกเลิกแล้วด้วยเลย"): deleted the 12 retired sec_vehicles rows (none had gate events / move requests). sec_vehicles now = 456 active only. Note: the scratchpad deploy clone broke overnight (missing objects / files); work continues in scratchpad/deploy2 (fresh clone).

## Round 48 (25 Dec 2026) — 5ส.: roles per kind, last period from the timetable, search, summary report (?v=20261225a, commit b1a98f5)
Owner's 10 items + "อนุมัติ ทำตามที่เสนอได้เลย ใช้ข้อแนะนำทุกข้อ". Migrations 20261225090000_fs_rules_timetable_summary (+ .rollback.sql = old bodies from fs_inspect / fs_reports) and 20261225093000_fs_tt_last_fast (same output by md5, 2.2 s → 626 ms for every room; one room 33 ms). 5ส. switch still OFF.
- **Who checks what (DB refuses otherwise):** staff on the team = rooms only (building heads); student team accounts = areas only, results wait for the 5ส. admin to confirm. fs_team_save and fs_submit refuse the wrong kind (5ส. admins excepted). Page: team form offers only the allowed kind; results page shows "สิทธิ์ของคุณ: …" (`myRoleText`).
- **Photos:** any issue (dirty, light, fan, air-con, TV left on) needs the wide + close photo (fs_check). Hint "ไม่เลือกข้อใดเลย = สะอาด เรียบร้อย".
- **Last-period teacher = THK-Academic timetable** (read-only tt_slots, current year/term): `private.fs_tt_last(places[])` → manual fs_last_teachers rows first (a manual entry for a room + day wins), else the room's last taught period (tt_slots.place matched to fs_places.code; breaks / no-teacher slots skipped; no PLC rows exist), Wednesday ชุมนุม after the last taught period → room owner. 155 of 170 rooms matched; the 15 unmatched need names typed in 5ส. → ตั้งค่า → ห้องเรียน. Used by fs_board and fs_copy_people. `fs_tt_cover(term)` (5ส. admin) → setup column "ตารางสอน n วัน · กรอกเอง m วัน". Timetable errors fall back to manual only.
- **Results search:** fs_feed(…, p_q) (6 args; old 5-arg dropped): room code, building / level or a stamped person name (`\ % _` escaped, ≤60 chars). Filter "เขตพื้นที่ / อาคารเรียน".
- **Report tab "สรุปผู้รับผิดชอบ"** (fs_report 'summary' → `private.fs_rep_sum`): 9.1 building heads' days not reported (Mon–Fri when another building reported and this one sent nothing), 9.2 teachers by role and count, 9.3 rooms / areas with homeroom / owners + last period. Heads: own building only. PDF / Excel like the other tabs.
- **Menus:** setup → เทอม "ทีมงาน" button is now a link (was dead); student team: side menu = Fives.menu(), bottom bar ผลการตรวจ + ตรวจ 5ส. + bell + logout.
- **Drive (prepared, NOT applied, kept outside this public repo: THK-Repair/db/ready/20261225120000_tk_drive_folder.sql + rollback):** repair / vehicle / 5ส. files to the general-affairs folder the owner named, as <app>/<year>/<folder>/<file>; 5ส. folder = building or "เขตพื้นที่ ม.x". Needs first: the folder's owner sets it to Restricted and adds the school Drive account as Editor; the owner pastes + deploys the updated Apps Script (prefix "TK:" = second root). Dry-run rolled back 25 Dec: OK. Existing 5ส. photos will then be copied by the 15-min retry; old repair / vehicle copies stay.
- **TK Life button (item 6):** not ours; request text given to the owner for TK Life's developer.
- Tested: rolled-back DB runs per role (head / student / admin / anon); harness at 375 / 768 / 1280. Not tried with real accounts on phones.
- **Stamping once per send (owner, 25 Dec 2026: "ทำข้อหาครูคาบสุดท้ายครั้งเดียวต่อการส่งเลย"; migration 20261225140000_fs_copy_people_once + rollback):** `private.fs_copy_people_many(reports[])` stamps keepers + last-period names for every new report of one fs_submit in ONE statement with ONE fs_tt_last call; fs_copy_people(uuid) now wraps it. Rolled-back check on all 32 reports: same 48 rows (md5), 498 → 53 ms; a head sending 22 rooms of อาคาร 8 = 182 ms for the whole send, 20/20 last-period names. Not callable by users (revoked).
- **Timetable cache per term (owner, 25 Dec 2026: "ทำข้อเก็บผลตารางสอนไว้ต่อเทอมเลย"; migration 20261225160000_fs_tt_cache + rollback):** `private.fs_tt_cache(term_id, sig, rows, built_at)` (RLS on, no grants) holds the timetable rows (`private.fs_tt_base` = the old query without the manual override). `private.fs_tt_sig(term)` (≈8 ms: hash sums of tt_slots + tt_teachers of the term's year/term, the term's fs_places and fs_keepers) — same sig = read the cache, else live compute (always correct). pg_cron **fs-tt-cache** */5 → `private.fs_tt_refresh()` rebuilds only changed terms. Manual names still win (checked). All rooms 626 → 25 ms, one building 14 ms, stale fallback 635 ms; same 844 rows (md5).
- **Room-usage PDF (ตารางใช้ห้อง 30 พ.ย. 69, 49 scanned pages, 4 rooms a page, teachers by first name only):** same data as THK-Academic tt_slots (checked rooms 111 / 112 cell by cell; tt_slots is newer: one extra period). Rooms 115 / 116 are not in it; the 15 unmatched 5ส. rooms have no classes, so importing it adds nothing — not imported (owner told).
- **Room booking: จัดโต๊ะเก้าอี้ needs plan file + detail (owner, 25 Dec 2026, chose "บังคับเฉพาะจัดโต๊ะเก้าอี้"; migration 20261225170000_svc_tables_required + rollback, ?v=20261225b):** svc_save takes p.layout_file / layout_name (own file in `<id>/layout-…`, checked like svc_set_layout) and refuses to send (or keep sent after an edit) a request with the tables service when its detail is empty or there is no plan file. Page: required marks, checks before saving; a new request is first saved as a draft (the file needs the request to exist), then the file is uploaded, then svc_save sends with the path. Rolled-back test 5/5 (draft ok, no detail / no file / missing file refused, with file → pending_review); harness 375 / 1280.
- **Stickers (owner, 25 Dec 2026):** the 9 active vehicles without a sticker number (all from imports) got the next numbers per kind in registration order via private.sec_next_sticker: cars 353–356, motorcycles 186–190. 2 car numbers are still used twice (not changed). Since migration 20261225190000_sec_import_stickers, sec_import numbers new imported vehicles without a number itself (after the whole batch is inserted, so a number written in the file is never taken by an automatic one of the same batch; a later batch of the same file could still name a number an earlier batch gave out automatically); result new_stickers shown in the import preview / result. Rolled-back test: file 357 kept, auto car 358, moto 191.
- Lesson: a leftover `: ''` after editing a template line broke fives.js and the headless harness just hung with no output — read the console (`--enable-logging=stderr`) first when the harness prints nothing.

## Round 49 (25 Dec 2026) — จองห้องประชุมหลายวัน + ช่วงยาวต่อเนื่อง (?v=20261225c)

- Owner: "อนุมัติ สร้างจองหลายวันและช่วงยาวต่อเนื่องได้เลย" (chose "ทั้งสองแบบ"). Migration 20261225180000_svc_multi_day (+ rollback; applied).
- **Long span:** one booking may last up to 7 days (constraint svc_bookings_check1 and svc_save; was 24 h). The form has "วันที่สิ้นสุด"; the end time belongs to that day. svc_run_checks' timetable check now walks every day of the span (generate_series), dates shown when the span is longer than a day. when() shows "start date time – end date time"; weekly calendar shows a long booking on each day it covers (month grid / day timeline already did).
- **Multi-day set:** svc_bookings.series_id / series_no (1–10, both or neither, index). `public.svc_series_save(p)` (definer, search_path '', authenticated only) = the usual svc_save fields + series_id + items [{id, starts_at, ends_at}] (2–10, different days, each within one day) + submit: pass 1 saves every member (layout only on #1) and stamps the set, pass 2 submits in order; only the caller's own members of that set may be reused; members dropped from the set while still drafts are cancelled. Doc numbers: #1 EV-yyyy-nnnn, others EV-yyyy-nnnn/2 … (svc_save; list sort keeps them together). The tables plan file on #1 counts for the whole set.
- **Whole-set actions:** svc_review / svc_decide / svc_cancel are now wrappers; the old bodies are private.svc_review_one / svc_decide_one / svc_cancel_one (no grants). After acting on one member they repeat on every other open member of the set (review: pending_review / ready_for_approval members that use the unit; decide: approve / reject / revise / info / modify on pending members; cancel: everything not done / rejected / cancelled). Any member failing (e.g. approve with a blocking check) rolls back the whole call. Editing a member (date, time) stays per day.
- Page (svc.js form): "รูปแบบการจอง" chips วันเดียว / หลายวัน (เวลาเดิมทุกวัน: ตั้งแต่วันที่ – ถึงวันที่ + "ไม่รวมวันเสาร์–อาทิตย์", hint lists the days) / ช่วงยาวต่อเนื่อง. Detail page: card "คำขอชุดหลายวัน" with every day, number, status and links.
- Rolled-back DB test 11/11 (3-day set EV, EV/2, EV/3 pending; same day twice / one day refused; 3-day long ok, 8-day refused; another teacher can't take over or cancel; approver's send-back and owner's cancel hit all 3; anon none; definer). Harness 375 / 768 / 1280: form modes, 1-day refusal, 5 weekdays sent with the form id first, 9-day long refused, detail series card. Not tried with real accounts.

## Round 50 (25 Dec 2026) — ความเห็น / ข้อเสนอแนะ / ร้องเรียน (?v=20261225d)

- Owner: feedback / complaints about repair, room booking, vehicles, security and 5ส. as a popup on the TK ONE home page. Chose: sent to each service's admins ("ส่งตามงาน"), sender may hide their name, rating popup after the sender's own job is finished, button always on the home page.
- Migration 20261225200000_tk_feedback (+ rollback; applied). Table public.tk_feedback (svc repair|svc|veh|sec|fives|other, kind rate|suggest|complain|skip, ref_id, ref_label, rating 1–5, message ≤2000, anonymous, by_user, by_name, status new|answered|closed, answer*, created_at); unique (by_user, svc, ref_id); RLS on, no policies, no grants, zz_readonly_guard. Readers = private.tk_fb_reader(svc): TK admin (repair_has('admin')) or svc → svc_has('approver'), veh → veh_admin(), sec → sec_admin(), fives → fs_admin(); repair / other = TK admins only.
- RPCs (definer, search_path '', authenticated only): tk_fb_send(p) (staff; rating needs stars, suggest/complain ≥3 chars; ref_id must be the caller's own finished job: repair completed, svc approved..done and ended, veh returned/done or approved and ended; one per job; 20 a day; push to readers, url #/fb?box=in), tk_fb_pending() (≤3 own jobs finished in 14 days without feedback), tk_fb_list() ({reader_of, mine, inbox}; by_name null when anonymous, by_user never returned), tk_fb_answer(id, answer, close) (reader of that service only; empty answer allowed only with close; push to the sender).
- Page js/fb.js (window.Fb, loaded before repair.js): Fb.open() dialog (service, type chips, stars when rating, message with counter + inline error, "ไม่แสดงชื่อ"); Fb.checkPending() once per page load from home() (popup only if still on home and no other dialog; "ภายหลัง" = not again this browser session via sessionStorage tk-fb-later, "ไม่ต้องถามงานนี้" = kind skip); Fb.page(q) route #/fb (?box=mine|in, ?st=new|complain|answered): reader cards, items with stars / service / status / sender or "ไม่แสดงชื่อ" / answer, answer dialog + close (UI.confirm). List cached 60 s. Home tile "ความเห็น / ร้องเรียน" (a8, opens the dialog), sidebar group fbg (items fb?box=mine, fb?box=in with new count once loaded).
- CSS prefix **tkf-** (styles.css already owns .fb-* from the Student Life mascot — do not reuse). Phone buttons 44 px.
- Tests: rolled-back DB test passed (pending, send, twice refused, other's job refused, teacher inbox 0 / answer refused, admin inbox, anonymous name hidden, no by_user, answer pushed, anon refused). Harness 375 / 768 / 1280 (+ dark 375): popup, no-star refused, 4 stars sent anonymous, tile dialog, short message error, complaint sent, inbox escape (<b>, <img> stay text), answer + close sent, page never wider than the screen.
- Not tried with real accounts or a real push.
- **Same day, owl instead of popup (owner, screenshot of Student Life's owl: "ทำกล่องความเห็น / ร้องเรียน เป็นรูปการตูนที่ยืนอยู่หน้าแรก เฉพาะหน้าแรก … งานไหนก็ได้ทั้งหมด เลยไม่เอา popup แบบเป็นงานแบบนี้"; ?v=20261225e):** the per-job rating popup (Fb.checkPending) and the home tile are gone; `Fb.mascot()` = the same owl SVG as Student Life (own classes tkf-head / tkf-eyes / tkf-look / tkf-wing / tkf-spark, reusing the global @keyframes fb-* from styles.css) + bubble "ติชม / ร้องเรียน", drawn inside #content by home() only (so every other page has none), `Fb.bindMascot` opens Fb.open() (service select = every service). Fixed bottom-right (20 px; ≤820 px: 84 px above the bottom bar, z 45 over .bnav 40), hidden while a dialog / the phone menu is open, `.content:has(.tkf-owl)` gets 104 px (180 px on ≤820) bottom room so no button ends under it; prefers-reduced-motion stops it. tk_fb_pending stays in the DB unused (not dropped). Harness 375 / 768 / 1280: owl 56 / 64 / 64 px, 0 buttons under it at the page end, page never wider, no popup.

## Round 51 (25 Dec 2026) — names out of the code, CSP / SRI, eagle (?v=20261225f)

- Owner: "ย้ายรายชื่อไปฐานข้อมูล และแก้ CSP / SRI ด้วยเลย · เปลี่ยนจากรูปนกฮุก เป็น นกอินทรีย์ … มุมมองสูง ความรวดเร็ว ฉับไว · ตัด ความเห็น / ร้องเรียน ตรง sidebar ออกไปเลย".
- **Names out of the public code:** migration 20261225210000_tk_org (committed, no names) = public.tk_org (kind building_head | work_head | deputy, code AIR/ELEC/PLUMB/PLACE for work_head, name, title, sort; RLS select for is_staff, no write grants, zz_readonly_guard) + `tk_org_set(kind, items)` (definer, search_path '', TK admin = repair_has('admin') only, ≤60 items, 1 deputy, history line 'รายชื่อแบบฟอร์มแจ้งซ่อม'). **The data (26 rows: 21 building heads, 4 work heads, 1 deputy) was applied as migration tk_org_data and is kept ONLY in THK-Repair/db/ready/20261225210100_tk_org_data.sql — never commit it.** repair.js: HEADS / WORK_HEAD / DEPUTY are now `let`, filled by `Store.loadOrg()` at start (not for students); a failed load leaves the select with only the saved value and blank names on the print. จัดการระบบ has a card "รายชื่อในแบบฟอร์มแจ้งซ่อม" → dialog (textarea of building heads, name + title per work type, deputy) → three tk_org_set calls. CLAUDE.md lines that named the work heads were replaced with "<ชื่อใน tk_org>". **Git history still contains the old names** (commits before this one) — removing them needs a history rewrite + force push; not done (ask the owner). Rolled-back DB test: teacher reads / cannot set or insert, parent 0 rows, admin set 2 rows, 2 deputies refused, bad code refused, executive refused, anon no select / execute. Advisors = accepted kinds.
- **CSP pinned + SRI:** script-src now lists the 4 exact files (lucide 0.460.0, supabase-js 2.45.4, qrcode-generator 1.4.4, xlsx 0.20.3) instead of whole hosts; lucide + supabase script tags and the qrcode (sec.js) / xlsx (ui.js) loaders carry sha384 `integrity` + `crossorigin="anonymous"` (all 4 CDNs send ACAO *). **Changing a library version = new URL in the CSP AND a new sha384 (openssl dgst -sha384 -binary | openssl base64 -A) in the tag / loader, or the page breaks.** Checked with a local server + headless Edge: both scripts load, xlsx + qrcode load, a wrong hash is blocked, another file on the same CDN (lodash) is blocked by CSP. Also svc.js openLayout / veh.js openFile set `w.opener = null`.
- **Eagle instead of owl:** Fb.mascot's SVG is now an original flat eagle (white head, keen brows, yellow beak / eyes, brown body, raised wing that flaps (tkf-flap), speed lines (tkf-dash), red badge with a lightning bolt); classes renamed tkf-mascot. Harness 375 / 768 / 1280: 56 / 64 / 64 px, above the bottom bar, nothing under it, only on home.
- **Sidebar:** the ความเห็น / ร้องเรียน group is gone. The feedback dialog has links "ความเห็นที่ฉันส่งและคำตอบ →" / "ความเห็นที่ส่งถึงงานที่ฉันดูแล →"; the #/fb page draws its own two pills (svc-sub look) for readers; push links still open #/fb.
- Node.js 26.15.1 is installed on this PC since 25 Dec 2026 (`/c/Program Files/nodejs/node`, not yet on the Bash PATH of open sessions): use `node --check` on every changed js. Project MCP config f:\thk one service\.mcp.json = playwright (Edge, --isolated) + context7; needs a Claude Code restart + approval.

## Round 52 (25 Dec 2026) — 5ส. student menu follows the team (?v=20261225g)
- Owner: "เมนู 5ส ของนักเรียนที่เป็นทีมงาน ถ้าต่อไปเมื่อครูเพิ่มนักเรียนที่เป็น 5ส. ก็ให้เพิ่มอัตโนมัติเลย หากออกจากทีมงาน 5ส. ก็ให้เมนูหายไป".
- Migration 20261225220000_fs_team_notify (+ .rollback.sql; applied): fs_team_save, for a STUDENT account (role parent) in an ACTIVE term, compares the areas before / after and, when they differ, calls private.push_notify (tag `fives-team`): added "คุณเป็นทีมงาน 5ส. แล้ว" (#/repair/5s/check), changed "หน้าที่ตรวจเปลี่ยน", removed "ออกจากทีมงาน 5ส. แล้ว" (#/repair/5s). Same areas saved again = no notice. Teachers are not notified; draft terms send nothing. Rolled-back test: 3 notices for add / same / change / remove, teacher 0, still definer + search_path '' + no anon.
- Site: js/fives.js `Fives.refresh()` = reload fs_me; if the menu changed → TK.nav(); a page no longer allowed (e.g. 5s/check) → #/5s; on #/5s the page redraws (ตรวจ button). repair.js checkNotices calls it when a fresh notice has tag fives-team (the 60 s timer already reads notices for students) — no new timer, about ≤ 1 minute. `menu()` returns [] for a student who is not on the team while "ให้นักเรียนทั่วไปดูผล" is off; the student bottom bar then hides ผลการตรวจ too (bell + logout stay); the results page says the menu comes back by itself when a teacher adds them.
- Harness act `team5` (as=student; fake.js `window.__over` overrides an RPC): 375 / 768 / 1280: start = ผลการตรวจ + ตรวจ; removed → on #/5s, menu empty, bottom bar bell + logout; added again → menu + ตรวจ button back; no overflow. Teacher menu unchanged. Not tried with a real student account / phone.

## Round 53 (25 Dec 2026) — ทั้งหมดที่ฉันเห็น: oldest number first + search (?v=20261225h)
- Owner (screenshots of svc / veh "ทั้งหมดที่ฉันเห็น"): "จัดเรียงตามเลขที่ น้อยไปมาก และให้มีช่องค้นหาได้". Only the `all` tab changes (mine / inbox keep newest first). svc: EV-<year>-nnnn then /2, /3 of a series (`up()`); veh: VEH-<year>-nnnn; drafts last. Search box `.tk-q` (#svc-q / #veh-q) filters the already loaded list in the browser (number, title / destination, requester, room / vehicle, date); the text is kept in `allQ` across redraws. Harness 375 / 768 / 1280: order right, search filters, empty message, box 44 px on phones, no overflow.

## Round 54 (25 Dec 2026) — ประกาศ / ข่าวสาร + แบบสำรวจ in the sidebar, switches news + saraban (?v=20261225i)
Owner: "การประกาศเพิ่มที่ sidebar ได้เลย และ togle เปิดปิด / ระบบงานสารบรรณ เพิ่มที่ side bar ได้เลย และ togle เปิดปิด". Design: docs/specs/2026-12-25-tk-news-survey-design.md.
- DB migration tk_news (applied; file + rollback in db/migrations): switches `news` / `saraban` in private.tk_switch (default OFF, tk_status / tk_set_status), repair roles + news (ผู้ลงประกาศ), clerk (ธุรการกลาง), director (ผู้อำนวยการ) — repair_roles_role_check replaced to allow them. Tables public.tk_news (news|survey, title, body, category normal|urgent|event, pinned, ends_at, files ≤8 in bucket tk-news `<id>/…`, questions ≤20 single|multi|text|scale, anonymous, show_results, closes_at, status draft|published|hidden, pushed once) and public.tk_survey_answers (anonymous = user_id null, at truncated to the day); private.tk_news_reads / tk_survey_done. RLS on, no write grants, zz_readonly_guard. RPCs (definer, search_path '', no anon): tk_news_list(p_manage), tk_news_unread, tk_news_save (news role / admin; own items unless admin; questions locked once answered), tk_news_publish(id, push) (push to every staff once, tag `news`, url #/repair/news?id=), tk_news_hide, tk_news_delete (drafts only), tk_news_read, tk_survey_answer, tk_survey_results (texts / rows / unread names only for the owner or admin). Bucket tk-news private 10 MB jpeg/png/webp/pdf.
- Site js/news.js (`News`): #/news list (chips ทั้งหมด / ยังไม่อ่าน / ด่วน / แบบสำรวจ + search), #/news?id= detail (marks read, text escaped then URLs linked, signed links for files, survey form / results), #/news/manage, editor dialog (files, question builder, save as draft / publish / publish + push), results dialog + CSV. Sidebar group before 5ส. with the unread count; home tile megaphone + home card (3 newest); notice tag `news` refreshes the count. CSS prefix `nw-`. Hidden for non-admins while the switch is off (admins see "(ปิดอยู่)").
- สารบรรณ: only the switch + roles exist; no menu yet (phase 1 = memo flow, see docs/specs/2026-12-25-tk-saraban-design.md).
- Checked: rolled-back role test (teacher cannot post, parent sees nothing, anonymous answer stores no user, re-publish refused, question change after answers refused, anon no execute, bucket private); harness 375 / 768 / 1280 (escape of title / body / author, filters, survey payload, editor save + publish, no page wider than the screen). Not tried with real accounts or a real push.

## Round 55 (25 Dec 2026) — news pages without the repair buttons + speed set ข (?v=20261225j)
- Owner (screenshot of ประกาศ / ข่าวสาร showing ภาพรวมงานซ่อม … ทุกรายการ): "ตัดปุ่มกดของงานแจ้งซ่อมออกไปเลย". Cause: the repair group's route pattern `/^(board|new|…)/` also matched "**new**s", so subNav() drew the repair buttons on every news page. Now anchored: `/^((board|new|mine|approve|work|all)(\/|\?|$)|r\/)/`. News pages show only their own sub-menu (ประกาศทั้งหมด / จัดการประกาศ, for people who may post). **Lesson: every group `re` must end with `(\/|\?|$)`.**
- Speed set ข (owner: "เลือกชุด ข."): (1) lucide 0.460.0 is served from js/vendor/lucide-0.460.0.min.js (same bytes, SRI hash unchanged and verified), unpkg removed from the CSP — one less outside host on every page load; to update lucide put the new file under a new name and change the hash. (2) tk_org is no longer read at sign-in: `Store.orgReady()` (one shared promise) runs when r/…, edit/…, new or sys opens; render shows "กำลังโหลด…" once, then draws; a failed read still draws (names blank, as before). sysPage's save keeps calling Store.loadOrg() directly.
- Manage table "เปิด" buttons 44 px on phones (`.nw-man`).
- สารบรรณ numbering approved by the owner: "ที่ ธค. xxxx/ลำดับ" (xxxx = code still to be given). Phase 1 not built yet.
- Checked in the harness at 375 / 768 / 1280: news without repair buttons, repair board keeps its 6 buttons, the repair form gets the building heads after the lazy load, no page wider than the screen.

## Round 56 (25 Dec 2026) — ประกาศ first in the sidebar; who may post (?v=20261225k)
- Owner: "ย้าย ข่าวสาร/ประกาศ ตรง sidebar ไว้บน แจ้งซ่อมอาคารสถานที่ ไว้ล่าง หน้าแรก": the news group is now the first group in groups() (sidebar: กลับไปหน้าเลือกฝ่าย · หน้าแรก · ประกาศ / ข่าวสาร · แจ้งซ่อมอาคารสถานที่ …).
- Owner: "ให้เฉพาะสิทธิ์ ผู้ดูแลระบบ รองผอ. หัวหน้างาน ผู้อนุมัติ สามารถลงประกาศได้": migration tk_news_posters (applied; file + rollback) — `private.tk_news_poster()` = is_staff and (TK admin = repair_roles admin, NOT Student Life admins · repair role approver · the deputy director / work heads in public.tk_org matched by name with private.repair_name_key). Replaces repair_has('news') in tk_news_edit_ok / tk_news_folder_ok / tk_news_list / tk_news_save (patched in place). `public.tk_news_me()` = {unread, can_post} (definer, search_path '', no anon); news.js loadUnread uses it (one call, as before) and `News.canPost()` = can_post. The role 'news' (ผู้ลงประกาศ) gives nothing now; its column is gone from ผู้ใช้และสิทธิ์ (nobody had it). Changing who is deputy / work head = edit the lists in จัดการระบบ (names must match the accounts).
- Rolled-back test before install: teacher false + save refused, approver true + save ok, work head true, deputy true, parent false, anon no execute, no repair_has('news') left; after install a TK admin = true. Harness 375 / 1280: order right, admin sees ลงประกาศ + จัดการประกาศ, teacher does not.
- สารบรรณ number: owner wrote "ที่ ธค. 0123/45" (the same digits as my example — confirm whether 0123 is the real code; make it admin-editable).

## Round 57 (25 Dec 2026) — งานสารบรรณ phase 1: บันทึกข้อความภายใน (?v=20261225l)
Owner: "ใช่ 0123 เริ่มทำงานสารบรรณได้เลย" (number "ที่ ธค. 0123/<ลำดับ>"). Design docs/specs/2026-12-25-tk-saraban-design.md (phase 1 only).
- DB migration sb_memo (applied; db/migrations/20261225250000_sb_memo.sql): public.sb_units (dept / group tree, head_id = deputy of a dept / head of a group, admin sets, no names in code), public.sb_docs (kind memo now; in / out / order / announce reserved), private.sb_settings (prefix 'ธค. 0123', admin edits), private.sb_counters (memo per พ.ศ. year, restarts 1 ม.ค.). RLS: units = staff read; docs = owner, named head / deputy, or office (repair roles clerk / director / admin). No write grants, zz_readonly_guard on both public tables. Bucket sb-files (private 10 MB, jpeg/png/webp/pdf/doc/docx): `<memo id>/att-…` (owner while draft), `sign-own|head|dep|dir-…` (only the person of that step); read = may read the memo.
- RPCs (definer, search_path '', no anon): sb_me() {waiting, returned, clerk, director, admin, prefix}, sb_unit_save / sb_unit_delete (hides when referenced) / sb_settings_set (repair role admin only), sb_memo_save(p) (owner; submit needs the own signature file; status = head, or deputy when the writer is the group head, or clerk when the writer is the deputy; refuses when the group / dept has no head), sb_memo_action(id, cancel|return|sign|register|decide, p) (the person of the current step only; clerk / director = EXACT repair role via private.sb_role — a TK admin reads but does not act as ธุรการ / ผอ.; register takes the next number under the counter row lock; return needs a reason ≥ 3 and sends the memo back to draft), sb_memo_delete (never-sent drafts). Switch tk_status().saraban (off = only TK admins write, maintenance too). Push via push_notify, url #/repair/sb?id=, tag `saraban` (next person; owner + deputy when ผอ. decides; owner on return).
- Site js/sb.js (`Sb`, CSS prefix srb-): sidebar group "งานสารบรรณ (n)" after ขอใช้รถ (ประกาศ stays directly above แจ้งซ่อม), routes #/sb (cards + waiting + mine), #/sb/new + edit/<id> (form, attachments, signature, save draft / send / delete draft), #/sb/mine, #/sb/inbox, #/sb/reg (office: numbered memos, search, CSV), #/sb/units (TK admin: units, heads from repair_staff_list, prefix), #/sb?id= (the memo as an A4 บันทึกข้อความ sheet with every signature + opinion boxes, history, the step's buttons with sign dialogs, print in TH Sarabun via #print-sheet). Bell line + home tile + notice tag refresh; sb_me loaded at start when installed.
- Checked: rolled-back flow on real accounts (draft → submit → head returns → resubmit → head → deputy → clerk "ที่ ธค. 0123/1" → ผอ. approve; outsider 0 rows / 0 files; out-of-turn, unsigned, someone else's signature, fake attachment, bad file name, edit after submit, late cancel, double decide, admin as clerk, switch off = refused; anon no execute; no table writes). Harness 375 / 768 / 1280 with made-up memos: escaping (subject, body, return note, unit / staff names, file names), signatures shown, submit order (draft → signature upload → send), head sign dialog payload, empty return refused, units dialog, register + CSV button, no page wider than the screen, table buttons 44 px on phones. Advisors = accepted kinds only.
- Not done yet: Drive copy of signed memos (drive_sync_target branch), PDF archive, หนังสือรับ / ส่ง, คำสั่ง / ประกาศ, monthly register print. Nobody has clerk / director yet and there are no units: the admin must set ฝ่าย / กลุ่มงาน + heads, then turn the switch on. Not printed on paper; not tried with real accounts in the browser.

## Round 58 (25 Dec 2026) — สารบรรณ: Drive copy of finished memos (?v=20261225m)
- Owner: "ทำสำเนาบันทึกลง Google Drive ก่อน" (before หนังสือรับ / ส่ง).
- Migration sb_drive_copy (applied; rollback file next to it): `private.sb_upload_ok` also allows `<id>/memo.pdf` when the memo is `done` and the caller is its owner, clerk / director of that memo, or has the clerk / director / TK-admin role (null-safe: coalesce on clerk_id / director_id); storage policy "sb memo pdf replace" (UPDATE, same rule) so sending again replaces the file. `public.drive_sync_target` got an `sb-files` branch and `private.drive_retry_list` the bucket name, both through a checked replace (shared with Student Life and other sites: only ADDED, nothing else changed): only `memo.pdf` of a done memo with a number → Drive `งานสารบรรณ/<พ.ศ.>/บันทึกข้อความ/<เลข 4 หลัก>_<เรื่อง>.pdf`, replaced (not numbered). Attachments and signature pictures are not copied.
- drive-sync (Student Life's edge function) does NOT list sb-files, so the browser call fails quietly and the 15-minute retry copies the file (≈15–30 min). Not changed: that function is not ours.
- Site: html2canvas 1.4.1 + jsPDF 2.5.1 self-hosted in js/vendor (checked byte for byte against the npm tarballs, whose sha512 matched the registry), loaded only when a PDF is made — no CSP change. sb.js `memoPdf(x)` draws `sheet(x)` in an off-screen A4 stage (`.srb-pdf`, 794 px, beats the phone CSS), scale 2, JPEG pages into an A4 PDF; `toDrive(x)` uploads `<id>/memo.pdf` (upsert) + invokes drive-sync. Runs automatically in the director's browser right after สั่งการ (memo now done), and button "ส่งสำเนาเข้า Google Drive" (green, `canDrive`) on done memos for owner / clerk / director / admin to send again.
- Checked: rolled-back test (owner draft false, owner done true, stranger false, sub-folder / other name / attachment false; target row right with / : * cleaned; attachment and not-done memo → no target; retry list includes sb-files and runs). Harness 375 / 768 / 1280: button only on the done memo, 44 px on phones, real PDF made (%PDF-, ~180 KB, 1 page) and uploaded to m3/memo.pdf with upsert, drive-sync called, stage removed, no page wider than the screen.
- Not tried with a real memo end to end (no memo is done yet), the PDF not opened by eye, not printed. Old memos finished before this get a copy only through the button.

## Round 59 (25 Dec 2026) — สารบรรณ phase 2: หนังสือรับ / หนังสือส่ง (?v=20261225n)
- Owner: "เริ่มทำหนังสือรับ / ส่งได้เลย". Asked first; owner picked all 4 recommendations: หนังสือส่ง has its OWN running number "ที่ <prefix>/n" (counter kind 'out', separate from memos) · หนังสือรับ "เลขรับ n" new series each พ.ศ. (counter 'in') · teachers may ask for an outgoing letter, the clerk checks and numbers it · ชั้นความลับ ปกติ / ลับ.
- Migrations (applied; rollback file 20261225270000_sb_in_out.rollback.sql): **sb_in_out** — sb_docs + secret, from_org, ext_no, ext_date, recv_at, send_method (post/email/hand/eoffice/other), sent_on, send_note, done_at; status adds 'assign' / 'send'. Table **sb_doc_people** (doc_id, user_id, user_name, unit_id, role assign|cc, status new|ack|done, result, at; RLS = may read the letter; select only; zz_readonly_guard). Read policy of sb_docs: owner / head / deputy, `private.sb_desk()` (exact clerk / director roles), `not secret and sb_office()` (so a TK admin does NOT read ลับ), or named in sb_doc_people (`private.sb_my_docs()`). `sb_io_save(p)` (in = clerk only, scan required to ลงรับ → number at once → status director; out = any staff, 60 a day → status clerk; a returned letter keeps its number). `sb_io_action(id, cancel|ack|done|return|register|decide|dispatch, p)`: register (out, clerk) → director; decide (director, signature `sign-dir-*` required) — in: assign list ≤30 people (unit = its head; a group's deputy gets a 'cc' row when not secret), empty = ทราบ → done; out: approve → send / reject → done; dispatch (clerk at send) needs a `signed-*` file uploaded by the clerk + method + date (≤60 days back); ack / done by the assignee (done needs a result); all assignees done → done + push clerk / director. sb_memo_save / sb_memo_action now refuse non-memo rows (checked replace). sb_upload_ok + `signed-*` (out, status send, clerk). sb_me waiting counts send (clerk) + my open assignments. **sb_in_out_names**: sb_doc_people.user_name stamped at assignment; `public.sb_staff()` = id + name (no e-mail) for clerk / director only (the assign picker). Drive target: หนังสือรับ scans (`att-*` once numbered) → งานสารบรรณ/<พ.ศ.>/หนังสือรับ/<เลข>_<เรื่อง>_<file>; หนังสือส่ง signed copy → …/หนังสือส่ง/… (fixed names, not numbered: the Apps Script's numbered mode always appends .jpg).
- Site: js/sbio.js (`Sb.io`, uses `Sb._` helpers exported from sb.js): #/sb/in (office: register + CSV; others: letters assigned to me), #/sb/in/new|edit (clerk form, scans), #/sb/out (office: register + CSV; others: my requests), #/sb/out/new|edit, detail via #/sb?id= (sb.js hands non-memo rows to Sb.io.detail): info list, director block with signature, assignees with status / result, dispatch line, history; dialogs: decide (unit / person pickers → chips, signature, confirm when nobody assigned), dispatch (file + method + date), done / return (reason required). sb.js: menu + หนังสือรับ / หนังสือส่ง, list badge (หนังสือรับ / ส่ง, ลับ), new statuses, overview buttons ลงรับหนังสือ (clerk) / ขอเลขหนังสือส่ง, "บันทึกของฉัน" / memo register stay memo-only, loads sb_doc_people with the list. Bell text "เรื่องรอคุณ".
- Checked: rolled-back test on real accounts with clerk / director given inside the test (27 checks): teacher can't ลงรับ; no scan refused; เลขรับ 1 → director; outsider 0 rows / 0 files / can't decide; TK admin 0 rows of a ลับ letter, 1 of a normal one; unsigned decide refused; assignee reads letter + files, waiting = 1; done without result refused; done → finished; done twice refused; teacher can't number; memo RPC on a letter refused; "ที่ ธค. 0123/1" → director → send; director can't upload the signed copy; dispatch without file refused → done; other teacher 0 rows; Drive targets for scan / signed copy, none for a signature; anon no execute; names stamped, sb_staff 0 rows for a teacher. Advisors: only accepted kinds (anon list unchanged at 17). Harness 375 / 768 / 1280 (made-up letters with `<b>` / `<img>` in every text): escaping, decide payload (unit head + person, signature first), dispatch payload, teacher done / out request payload (secret true), teacher locked out of ลงรับ, no page wider than the screen, page buttons 44 px on phones.
- Not done: คำสั่ง / ประกาศ (phase 3), monthly register print, teachers asking for a number without the clerk, forwarding by an assignee. Nobody has clerk / director roles yet (admin sets them at ผู้ใช้และสิทธิ์). Not tried with real accounts in the browser.

## Round 60 (27 Dec 2026) — home buttons, ผู้มาติดต่อ shortcuts, สารบรรณ below 5ส. (?v=20261225o)
- Owner asked with 4 screenshots; chose "ทั้งคู่ไปหน้าแรก TK ONE": the phone bottom-bar "หน้าหลัก" now goes to `#/` (lit on home), like the top-bar house. TK Life stays reachable from the side menu link "กลับไปหน้าเลือกฝ่าย".
- Security page head: button ผู้มาติดต่อ (`#/sec/visitors`) right after แจ้งย้ายรถ (only when the sec switch is on, like the other car buttons; `S.canVisitors()`).
- Home "แอปของฉัน": tile ผู้มาติดต่อ (class a8) between ค้นหาป้ายทะเบียน and กิจกรรม 5ส.
- Sidebar: group งานสารบรรณ moved below กิจกรรม 5ส.
- Page only, no DB change. Answered the owner: feedback is read at `#/fb?box=in` (eagle on the home page → "ความเห็นที่ส่งถึงงานที่ฉันดูแล") + bell / push; readers = `private.tk_fb_reader`.
- Checked headless 375 / 768 / 1280: no page wider than the screen, head buttons 44 px on phones.

## Round 61 (27 Dec 2026) — speed: สารบรรณ this year + open, news shared (?v=20261225p)
- Owner approved both proposals ("อนุมัติ เพิ่มความเร็วทั้ง 2 ข้อเลย"). Page only, no DB change.
- js/sb.js `load()`: sb_docs = created this calendar year (Bangkok) OR status not done / cancelled, with `sb_doc_people(...)` embedded in the same request (was a separate 3,000-row read); one running request shared (`pending`); sb_units kept 10 min (`S.unitsAt`, cleared after a unit save). Button "แสดงปีก่อนหน้า" (`S.olderBtn()`, `[data-sb-older]` → `S.allYears`) on ทะเบียนบันทึกข้อความ and the office's หนังสือรับ / ส่ง. `S.one(id)` reads one older item when a link / notice opens something not in the list (RLS decides). Requests per สารบรรณ page: 3 → 2.
- js/news.js: one running `tk_news_list` shared by the home card and the ประกาศ page; `loadUnread` skips `tk_news_me` when the list is < 60 s old. The boot call to tk_news_me stays (it also says who may post).
- Checked: PostgREST parses the or-filter (real API answered 42501 for anon, not a parse error); the DB has 1 sb item so nothing is hidden today; harness admin / teacher 375 / 1280 for memo + in / out flows unchanged (escape, payloads, locks). Harness fake.js now embeds sb_doc_people.

## Round 62 (27 Dec 2026) — icons: only the ones the site uses (?v=20261225q)
- Owner approved. `js/vendor/lucide-sub.js` (≈42 KB, 197 icons) replaces the 356 KB `lucide-0.460.0.min.js` in index.html (SRI hash in the tag). Same `window.lucide.createIcons()` API and the same svg output (class `lucide lucide-<name>` + the `<i>`'s classes and attributes), so ui.js / CSS are unchanged.
- **After adding a new icon name: run `node tools/mklucide.js`, then put the new sha384 in the index.html tag** (`openssl dgst -sha384 -binary js/vendor/lucide-sub.js | openssl base64 -A`) and bump `?v=`. If it is forgotten, the page still works: a name not in the subset loads the full file once (kept in js/vendor, same SRI) and draws with it. The script finds names as string literals in js/*.js + index.html (a name built from pieces at run time would be missed → fallback).
- Checked: headless crawl of 62 pages (admin) / 39 (teacher) at 375 / 768 / 1280: 0 undrawn icons, full file never loaded, no page wider than the screen. Known harness-only error: #/sec/admin roles tab (fake DB has no staff list).

## Round 63 (27 Dec 2026) — วิธีใช้งาน: home banner + step-by-step guide (?v=20261225r)
- Owner chose "แบนเนอร์ + หน้าแนะนำเมนูทีละขั้น … ภาพหน้าจอ … ข้อมูลสมมติเท่านั้น". js/guide.js (`window.Guide`): `Guide.banner()` on the home page above "แอปของฉัน" (✕ hides it on that device: localStorage tk-guide-hide; toast says where to find it again), side-menu link "วิธีใช้งาน" under หน้าแรก, route `#/guide` = 14 topic cards, `#/guide?t=<id>` = screenshot + numbered steps + tip + "ไปที่เมนูนี้" + previous / next. Topics of a service switched off for the person are hidden (`TK.hid`). Texts are fixed in guide.js (no DB); all through esc().
- Pictures: img/guide/<id>.jpg (375×640, JPEG q72, ≈15–28 KB each, ≈325 KB total, one loaded per topic, lazy). Made in the scratch harness: fake DB with `?clean=1` (strips the escape-test markup), harn/shot.html = 375 px frame, Edge headless `--screenshot --window-size=375,640`, then PowerShell System.Drawing → JPEG. Made-up names only. **Retake a picture when its page changes, and bump `V` in guide.js.**
- Fixed on the way: svc.js leadText showed "undefined วันข้างหน้า" when the max_days_ahead setting was blank → `|| 30` (same default as the date picker).
- Lucide subset rebuilt (198 icons) with the new SRI.
- Checked headless 375 / 768 / 1280 (teacher): banner, nav link, 14 cards, topic picture 375×640 shown at 260 / 300 px, steps, go button 44 px on phones, next link, ✕ hides; nothing wider than the screen.
- hub-menu.json (owner, 27 Dec 2026: "เป็นปุ่มที่ 9"): item 9 วิธีใช้งาน (book-open, route guide). TK Life shows 8, so it sits under "ดูทั้งหมด" and in TK Life's menu search ("วิธีใช้งาน คู่มือ สอนใช้ …").
## Round 64 (27 Dec 2026, ?v=20261227a) — งานสารบรรณ replaced by the school's central number register
- Owner: the old memo / in-out system (rounds 57–61) "ยังไม่ใช่แบบนั้น … ลบของเขาหมดเลย". New design docs/specs/2026-12-27-saraban-register-design.md, plan docs/superpowers/plans/2026-12-27-saraban-register.md. Who asked for the cross-site work: the owner, recorded in the design.
- Database: migration **sb_old_drop** (old sb_* tables / functions / storage policies dropped; drive_sync_target's sb-files branch stubbed) then **sb_register** (+ .rollback.sql, check db/tests/sb_register_check.sql = 24 PASS rolled back). Tables sb_entries (one row = one number in one register: out / memo / order / ann / cert / in; exclusion constraint = no number twice, ranges for certificates), sb_routes, sb_history, sb_people (main / clerk / dept_clerk / dept_head / dept_deputy), sb_settings (number formats + start numbers). RPCs sb_me, sb_save, sb_withdraw, sb_clerk (approve / return / cancel / restore / edit / route / unroute), sb_direct, sb_people_list, sb_people_set, sb_settings_set, sb_staff — all definer, search_path '', no anon. A request needs the finished document attached; the central clerk approves → the number is issued in the database (year = พ.ศ., restarts each year by itself). Incoming letters: clerk registers → รอ ผอ. → records the director's order and the departments → dept clerk / head / deputy notified and may read.
- Notices: clerk side tag `saraban` (this site's bell), url #/repair/sb?id=; departments get theirs on their own site (hr-saraban / acad-saraban / sb). private.push_notify now also routes tag `acad-%` to THK-Academic.
- Site: js/saraban.js + css/saraban.css (**SHARED FILES, this repo = master**; the same bytes go to TK HR, Student Life, THK-Academic). Old js/sb.js + js/sbio.js deleted. repair.js: `Sb.init({ …, site: 'onestop', dept: 'gen', tabs: false })` after the roles load (this site draws the sub-menu from `Sb.menu()`, which now returns whole routes 'sb', 'sb/new' …; other sites use the page's own tabs); bell line → #/sb/queue.
- The main clerk (ธุรการกลางหลัก) is set by a TK ONE admin on ตั้งค่าสารบรรณ; nobody has it yet. Switch `saraban` is ON.
- Checked with a fake database at 375 / 768 / 1280 (clerk + teacher): no JS error, page never wider than the screen (fixed: the page grid grew to the table width on phones → `grid-template-columns:minmax(0,1fr)`), buttons 44 px on phones, approve / route dialogs full-screen with the right payloads, text escaped. Not tried with real accounts.
- Same round, after rebasing on rounds 62–63 of the other session: guide topic `sb` rewritten for the request → clerk-approves flow, img/guide/sb.jpg retaken (fake data, `V` = 20261227b), Lucide subset rebuilt (196 icons, new SRI in index.html). Harness tip: a CRLF checkout of a vendor file breaks its SRI locally (icons blank) — rebuild or hash the served bytes.

## Round 64 (27 Dec 2026) — วิธีใช้งาน removed (?v=20261227b)
- Owner: "ลบวิธีการใช้งานออกไปเลย ผมดูแล้วมันยังไม่ตอบโจทย์". The guide is gone: js/guide.js, img/guide/* (incl. the สารบรรณ topic picture another session added on 27 Dec), the home banner, the side-menu link, the #/guide route, the gd-* CSS and hub-menu.json item 9 (back to 8). Kept: the svc.js "undefined วันข้างหน้า" fix. Lucide subset rebuilt + new SRI. If a guide comes back, ask the owner first what it must do.
- Note: this round was rebased onto the other session's สารบรรณ register commits (7a127bf); only the guide parts were removed, their files untouched.

## Round 65 (27 Dec 2026) — announcements in one call + ผู้มาติดต่อ on the TK Life card (?v=20261227c)
- Owner approved "หน้าแรกใช้ตัวเลขประกาศจากรายการเลย". Migration **tk_news_feed** (db/migrations/20261227300000_tk_news_feed.sql + .rollback.sql, applied): `public.tk_news_feed()` = `{list: tk_news_list(false), can_post: tk_news_poster()}`, definer, search_path '', staff only (42501 otherwise), authenticated only (anon no execute). tk_news_list / tk_news_me unchanged (other sites may call them). news.js `load()` uses the feed (sets N.list, N.unread from is_read, N.can) and falls back to tk_news_list for the rest of the page session if the feed errors; `loadUnread()` = the list (fresh < 60 s, else load(true)), tk_news_me only if that fails. Boot + home card: 2 calls → 1. Trade-off: a person who opens TK ONE on a page other than home now downloads the list (≤300 rows) instead of the small count.
- Rolled-back test on real accounts: teacher keys list + can_post, list = tk_news_list, unread = tk_news_me, can_post = tk_news_me; parent refused 42501; anon no execute; definer + search_path "" confirmed.
- hub-menu.json (owner: "เพิ่มเมนูผู้มาติดต่อ ก่อนคำขอของฉัน ถ้าถึง 8 แอพแล้ว ให้กดดูทั้งหมดเอาได้"): item 8 ผู้มาติดต่อ (user-round-check, sec/visitors); คำขอของฉัน is item 9 under TK Life's "ดูทั้งหมด".

## Round 66 (27 Dec 2026) — งานสารบรรณ tables keep readable columns (?v=20261227d)
- css/saraban.css (master; copied byte for byte to TK HR, Student Life, THK-Academic): `.srb-tbl th, td {min-width:110px}` (last column 0) so a table on a tablet scrolls inside its box instead of squeezing a department name to one word per line (found by the TK HR layout crawl at 768 px). No database change.

## Round 67 (27 Dec 2026) — vehicle return explained, lighter security list, VibeSec check (?v=20261227e)
- VEH-2569-0006 ("กดคืนรถไม่ได้"): working as designed. school / shared car with a driver, not pickup → only the driver's account, งานยานพาหนะ officers or the veh admin may record the return (UI and `veh_action` 'return' agree; owner rule 10 Dec). That trip's driver has no account, so the officers / admin record it from their inbox. veh.js now shows the requester a notice on the detail page ("รถคันนี้มีพนักงานขับรถ … ผู้ขอไม่ต้องกดคืนรถ").
- Speed: `Sec.loadList(light)` — away from #/sec the home / 60 s refresh reads only `id, owner_user, claim_user, status, kind, plate_text, plate_norm` (security / admin accounts: 460 rows ≈368 KB → a fraction); entering any #/sec page with a light list reloads the full columns first (`S.light`). repair.js secSig uses only id / status / claim_user. Teachers read only their own cars either way (RLS).
- News trimming (approved proposal 1) not built: tk_news has 0 rows, nothing to trim yet — revisit when announcements exist.
- VibeSec audit (skill installed in ~/.claude/skills/vibesec): 46 TK tables RLS on, no anon / direct-write grants, zz guard on all, no anon-executable TK definer, all definer have search_path; buckets private, no SVG / HTML types; client href / innerHTML sinks esc'd or `#/`-clamped; CSP no unsafe-inline. get_advisors security: TK only accepted kinds (definer RPCs checking roles inside, rls_no_policy on RPC-only tables). No exploitable finding. Open owner decision: no frame-ancestors (meta CSP cannot set it; frame-busting would break the school frameset).
- Harness: fake.js records `select()` columns in `window.__sel`; `?vehpast=1` makes v2 started; act r66. Checked 375 / 768 / 1280, admin + teacher.

## Round 68 (27 Dec 2026) — speed: vehicle list only when changed, table photos per shown page (?v=20261227f)
- sec.js `vehRows(light)`: before reading sec_vehicles, one tiny request `select updated_at, count exact, order updated_at desc limit 1` (same RLS); signature = count|newest updated_at (`S.vsig`; tk_touch stamps updates, inserts are newer, deletes change the count). Same signature and the columns held are enough (light wanted, or full already held) → list kept, only moves / incidents refreshed. A light→full switch still reads the full columns. Failed check → normal read.
- js/ui.js (TK copy, differs from Student Life here): `hydratePhotos` skips `img[data-pic]` inside `tr.pg-hide`; the pager's `shown(t)` signs the newly shown page. repair.js setPage now paginates before hydrating; sec.js gate visitors box paginates before hydrating. Visitors / any table with pictures: 5 photos per page instead of all.
- Harness act r68: repeat loadList = CHK only; full after light = CHK,FULL; 12-row picture table → 5, next page → 10. 375 / 768 / 1280.

## Round 69 (27 Dec 2026) — speed: move-car / incidents only when changed, home cards load when seen (?v=20261227g)
- sec.js `changedOr(table, filter, read)`: sec_move_requests (14-day window) and sec_incidents (180-day window) get the same check as the vehicles — count + newest updated_at inside the same window (tk_touch on both); unchanged → list kept (`{keep:true}`). Active incidents still come from `Sec.checkActive()` every minute, unchanged.
- repair.js home: today's room bookings (`svc_calendar`, card `#hm-cal` + carousel) and the repair dashboard (`loadDash`, carousel) load when `#hm-cr` / `#hm-cal` first comes on screen (IntersectionObserver, `lazyHome` / `watchHome`, `homeSeen` cleared on leaving home). Once seen, redraws and the 60 s refresh load them as before; the refresh skips loadDash on home until seen (#/board unchanged). No IntersectionObserver → loads at once.
- Lesson: Edge headless with --virtual-time-budget never fires IntersectionObserver — test lazy loading with the Playwright MCP browser over a local server (scratchpad srv.js, port 5191). A debug <pre> appended to body widens the page in such tests (harness-only).
- Checked: 375 at top = no calendar / dashboard request, scrolling to the carousel / card loads them; sec loadList repeat = 3 small checks only; 375 / 768 / 1280 no overflow, no errors.

## Round 67 (27 Dec 2026) — งานสารบรรณ follows the clerk's sheet (?v=20261227h)
- Owner sent the sheet tabs ("ยึดตามลิงก์นี้", the central clerk's Google Sheet): registers in the sheet's order บันทึกข้อความ · หนังสือเข้า · คำสั่ง · รับนักเรียน · หนังสือออก · ประกาศ · เกียรติบัตร; หนังสือรับ / หนังสือส่ง renamed หนังสือเข้า / หนังสือออก. New register `adm` = รับนักเรียน (own running number, format {n}). Migration **sb_sheet_registers** (db/migrations/20261227400000_sb_sheet_registers.sql: reg check + sb_reg_th + sb_save / sb_direct / sb_settings_set patched in place + formats.adm). Form fields per register follow the sheet columns (memo / adm: ลงวันที่ จาก ถึง เรื่อง หมายเหตุ, no ชั้นความเร็ว; out: ชั้นความเร็ว ลงวันที่ จาก ถึง เรื่อง; order: ผู้ลงนาม; ann / cert: จาก + ผู้ลงนาม); the free-text การปฏิบัติ field is gone from requests (the sheet's การปฏิบัติ = the department). Register columns = the sheet's, with รับวันที่ = when the number was given. Circulars keep sharing the หนังสือออก run (checked in the sheet: 124 → ว125 → ว126 → 127). Rolled-back check: adm and memo each start at 1, sb_ functions still definer / search_path / no anon. Harness 375 / 768 / 1280 clean.
- Same day (owner: "กด หนังสือลับ … การเลือกไฟล์จะหายไปทันที", ?v=20261227i): the file was kept, but the native file box re-read "ไม่ได้เลือกไฟล์" right after each pick (the form redraws), so it looked lost. Now a button เลือกไฟล์ / เพิ่มไฟล์ (input stretched over it, opacity 0) + a line "แนบแล้ว n ไฟล์" above the chips. Also repair.js: the minute refresh and the maintenance switch no longer redraw #/sb/new or #/sb/edit (a change in the repair list wiped a half-filled request). Checked headless on all 4 sites: pick → tick ลับ → switch register keeps the file; 375 / 1280 clean.
- Same day (owner: "ถ้ากดติ๊ก หนังสือลับ … ไฟล์เอกสาร … จะหายไปทันที เอาแบบนี้ ยังไงธุรการกลางก็ไม่ได้เก็บเอกสารออนไลน์อยู่แล้ว", ?v=20261227j): a secret letter needs no file. Page: ticking หนังสือลับ hides the file box and drops chosen files; save sends files []. Migration **sb_secret_no_file** (db/migrations/20261227410000): sb_save / sb_direct store no file for secret (files sent are dropped) and do not require one. Rolled-back check: secret without file sent + approved, secret with a file stored 0 files, normal without file still refused, direct secret incoming without file ok, sb_ functions still definer / search_path / no anon. Headless on all 4 sites at 375: box hides / returns, payload files []. Help answer 565 extended.

## Round 70 (27 Dec 2026) — งานโภชนาการและอนามัย (food shops), switch OFF (?v=20261227n)
- Owner: ~23 food shops + 1 welfare shop + 1 outside café, 5,300 students; purpose = cleanliness / hygiene; teachers check weekly (one teacher per check), pass / fail per item + score + level; students report problems, may stay anonymous, see only their own reports (never check results); team = head + teachers the head adds; design approach ก (own system, 5ส. pattern). Spec docs/specs/2026-12-27-nutrition-design.md, plan docs/superpowers/plans/2026-12-27-nutrition.md.
- **DB (migration nt_core, installed 27 Dec 2026 on the owner's approval; rollback file next to it, not dry-run tested; test db/tests/nt_core_test.sql 43 PASS 0 FAIL):** private.tk_switch.nutrition (default false; tk_status / tk_set_status / tk_audit patched by checked replace). Tables nt_shops, nt_items (20 seed items, 5 groups), nt_team (head | inspector), nt_checks (answers jsonb, score + level computed in the DB: ≥90 excellent, ≥75 good, else improve; author may edit 24 h), nt_reports (by_user always kept, student_id only when named) — all RLS on, no grants, zz_readonly_guard. RPCs (definer, search_path '', no anon): nt_me, nt_board(week) → {week, items, shops}, nt_check_save (failed item needs its own photo in <check id>/), nt_shop, nt_reports_list, nt_report_answer (push nt-answer to the student), nt_summary(from, to ≤400 days), nt_settings / nt_shop_save / nt_item_save / nt_team_set (head; only TK admins set heads), nt_shops_public, nt_report_send (5 a day), nt_my_reports. Bucket nt-files (private JPEG 5 MB; upload private.nt_upload_ok, read staff or own report). Executive-role TK admins are read-only (readonly_guard) — they cannot set it up.
- **Photos stay in Supabase Storage** (owner, 27 Dec 2026: "ใช้เก็บในฐานข้อมูลเลยทั้งหมด เด๋วจะมาจัดการเรื่องนี้ทีหลัง"): no Drive copy yet; the TK Drive folder fix (Restricted + Apps Script deploy + THK-Repair/db/ready/20261225120000_tk_drive_folder.sql) is postponed.
- **Site:** js/nutrition.js + css/nutrition.css (class prefix nt-), loaded only when a #/nt page opens. repair.js: TKS.nutrition (switch page / banner / reload), menu group "งานโภชนาการและอนามัย" + home icon "ตรวจร้านอาหาร" for team members only, `Store.loadNtMe` (nt_me only when the switch is on or for TK admins), nt-* notices refresh the menu / board. Pages: #/nt (cards, week picker, shop grid coloured by level), #/nt/check?shop= (20 items, 44 px pass / fail, photo for each fail, live score, uploads one by one then nt_check_save), #/nt/shop/<id> (score bars, frequent fails, history, reports), #/nt/reports?tab=new|checking|done (answer dialog), #/nt/report?from=&to= (nt_summary only after ดูรายงาน; A4 print with signature lines), #/nt/settings?tab=shops|items|team (head; พิมพ์ QR = A4 2 per page, qrcode-generator same file + SRI as sec.js).
- **Student path (owner 27 Dec 2026: QR at each shop + a นักเรียน tab; replaces the 8 Dec "no student tab" rule):** sign-in tabs ครู / บุคลากร | นักเรียน; the student tab = student id 5 + national id 13 → Student Life's parent-activate + verifyOtp (Student Life unchanged), 5 tries with random 2–8 s waits on network / 5xx / 408, none on 4xx; #/nt/... opens the student tab by default, the address is kept in sessionStorage tk-after. Store.student = parent AND (fives OR nutrition on) (Store.stuFives / Store.stuNt); student nav = 5ส. pages when on + "แจ้งปัญหาร้านอาหาร" (#/nt/send?shop=); both off → "ยังไม่เปิดให้นักเรียนใช้งาน"; staff on #/nt/send → #/nt. The form loads nt_shops_public + nt_my_reports in one round, never nt_board.
- Checked (harness, made-up data): acts r70a–r70d + team5 (5ส. student unchanged when only 5ส. is on) at 375 / 768 / 1280, no overflow, escape of shop names / reports / answers, no browser pop-ups. **Not tried:** a real student account, a real phone camera, a real push, a printed QR sheet, many students at once. The switch is OFF until the owner turns it on (#/sys).

## Round 71 (28 Dec 2026) — feedback notices reach the bell (?v=20261228a)
- Owner: "ความเห็นที่ถูกส่งมาข้อเสนอแนะ ดูได้ตรงไหน ไม่เห็นเลย". tk_fb_send notifies the readers (private.tk_fb_readers: TK admins + the unit of that service) with tag **tk-fb**, url #/fb?box=in — but Store.loadNotices filters tags and tk-fb was not in TAGS, so the bell never showed them (DB 28 Dec: 7 tk-fb notices for 3 readers, 0 matched the old filter). Fixed: TAGS + tag.eq.tk-fb; a fresh tk-fb notice clears Fb.data so #/fb reads again.
- Where feedback is read: the page #/fb?box=in (tab "ส่งถึงงานที่ฉันดูแล"), reached from the eagle on the home page → links under the form, or now from the bell. No sidebar item (the owner removed it on 26 Dec). Owner 28 Dec 2026: "ใช้กระดิ่งอย่างเดียว" — no home card, no sidebar item; do not add one unless asked.
- Lesson: every new notice tag sent by push_notify for TK ONE must be added to TAGS in loadNotices (and to noteShown when its service has a switch).

## Round 72 (28 Dec 2026) — picture previews in ประกาศ / ข่าวสาร (?v=20261228b)
- Owner: "ในประกาศ/ข่าวสาร หากมีไฟล์รูปภาพให้แสดงรูปตัวอย่างด้วย". Page only, no SQL.
- js/news.js: `isImg(f)` (image/* type or .jpg/.jpeg/.png/.webp; detail uses it too), `imgsOf(x)`, `thumb(x, cls)` = first picture + "+n" when more; list item gets `.has-pic` (grid: text | 132 px 4:3 picture, 88 px on ≤640 px), home card "ประกาศล่าสุด" (`.nw-home`) gets a 52 px (44 px phone) square in each row.
- `fillThumbs(root)` (also `News.fillThumbs`): ONE createSignedUrls call per draw for paths not in `urlCache` (Map path → {url, at}, reused 50 min; `signed()` fills it, so the detail page seeds it too); no link / failed image → the picture box is removed (no broken icon). Pictures `loading="lazy"`; paths go through esc() into data-nwt.
- Harness: n1 in fake.js has two pictures (one path with a quote) + `sign:<n>` in __req; ACTs r72 / r72d in dbg.js; sh2.sh rebuilt (prints the whole result block; run with MSYS_NO_PATHCONV=1 or Git Bash rewrites "/news").
- Checked 375 / 768 / 1280: list 1 picture box, "+1", one signing call, no overflow, title XSS inert; detail still 2 pictures + 1 document; home card 52 px at 768.

## Round 73 (29 Dec 2026) — micro-interactions (?v=20261229a)
- Owner sent a "15 micro-interactions" list: "เพิ่ม micro interactive เพื่อให้หน้าแอพ มีความมืออาชีพมากขึ้น"; chose 8: 1 press, 2 toggle, 3 stepper, 4 focus ring, 5 inline validation, 7 loading button, 8 skeleton, 10 badge bump, 11 copy. NOT built (my advice, owner agreed): password meter (no password page), optimistic UI (the database decides), hold-to-confirm / undo toast (UI.confirm + password + bins), swipe / pull-to-refresh (clash with table scroll and the browser).
- New css/micro.css (loaded last, prefix mi-) + one block in js/ui.js ("micro-interactions"); page only, no SQL, no new timer / request.
  - 1: `.btn` position:relative, scale .97 on :active, ripple span `.mi-rw > i` added on pointerdown (CSSOM style, CSP-safe); link cards scale .985.
  - 2: `.switch` knob overshoot. 4: inputs / buttons transition box-shadow (focus ring fades in).
  - 3: `steppers(root)` in the a11y pass wraps every `input[type=number]` once (`data-mi`) in `.mi-step` with − / + (`data-mi-step`, tabindex -1, 44 px on phones); skipped inside `td` and readonly; empty + → min (or 0); fires input + change. `.svc-kd` column widened for it.
  - 5: Thai `vmsg(el)` under the field (`small.mi-err`, `.mi-bad`) after the person typed and left the field, or on the `invalid` event (preventDefault = no browser bubble; first bad field focused + scrolled). Checkboxes / radios / files / hidden fields keep the browser's own message. customError (UI.numAttrs) and pattern use the field's own Thai title.
  - 7: `UI.busyOn / busyOff`; a `.btn` just clicked (or the form's submitter) that turns disabled gets `.mi-busy` (label transparent, CSS spinner); enabled again with no error toast since = `.mi-ok` tick 0.9 s; 30 s safety stop. UI.dialog and UI.confirm(run) use them: spinner, tick, close after 0.45 / 0.4 s (button stays disabled during the tick). Their old "กำลังบันทึก…" / "กำลังดำเนินการ…" text is gone.
  - 8: `skeletons(root)` turns any `.muted` leaf in #content / #dialog-root whose text is exactly "กำลังโหลด…" into `UI.skeleton(n)` (shimmer bars + sr-only text). fb.js already called UI.skeleton.
  - 10: `UI.bump(key, els, n)` (bell(): `.bell-n` + `.bn-n`). 11: `UI.copied(btn)` (API key copy in sec.js; also an error toast when copying fails).
  - prefers-reduced-motion: no ripple / bump / shimmer / press scale / overshoot, slow spinner, no tick delay.
- Lesson: when a new class marks state (busy / ok), never put `display:none` on it in the reduced-motion block (first draft hid the bell number).
- Checked in the harness (ACTs r74 / r74b / r74c): stepper 44×44 at 375, 38 px at 768 / 1280; required + max messages, cleared on typing, first bad field focused; dialog spinner → tick → close, sent once; confirm spinner → tick; error toast = no tick; skeleton 3 bars; bump; copied. Crawl: 15 pages × 375 / 1280 + 9 × 768 + student + dark: nothing wider than the screen, no script error. Not seen on a real phone.
- Same day (owner: "ทำติ๊กถูกในฟอร์มแจ้งซ่อมด้วย", ?v=20261229b): `UI.doneTick(btn)` = busyOff with tick + wait 0.4 s (none when motion is reduced). Repair form (#/new): บันทึกร่าง and ส่งคำร้อง call `UI.busyOn` themselves (the send goes through UI.confirm, which takes the "last press", so the generic watcher would miss it), then `await UI.doneTick(btn)` before `location.hash`; on error busyOff without tick. Harness ACT r75 (draft path, 375 / 768 / 1280): busy → tick → page moves; error = no tick, button enabled. The send path (photo + signature) was not run in the harness; same code shape.

## Round 74 (29 Dec 2026) — กล่องงานของฉัน (Unified Inbox) (?v=20261229c)
- Owner: "คำขอของฉัน / งานรอฉันอนุมัติ (Unified Inbox) รวมสถานะจากทุกโมดูล … ให้หัวหน้าฝ่ายกดอนุมัติรวมได้ทันที"; approved way ก (one signature for all chosen) and "inbox first, unified calendar later" ("โอเคร สะดวกเลย"). Design: docs/specs/2026-12-29-unified-inbox-design.md. Page only, no SQL, no new rights.
- js/inbox.js (`window.Inbox`): `#/inbox` (old `#/my` opens it too; `myAllPage` kept as the fallback) tabs `t=mine` (my repair / room / vehicle requests, filters `f=open|back|all`, module `s=`) and `t=wait` (repair waitsOnMe, Svc.waiting, Veh.waiting — same as the bell); every row has a step line `.ib-steps` (done / now / later; rejected & cancelled grey).
- Bulk: ticks only where `canBulk` — repair `canApprove` (upload sign-ok + repair_action approve with sha256, no technician), room `ready_for_approval` + canDecide (svc_decide approve), vehicle `pending_head` of mine (head_ok) / `pending_deputy` + deputyOk (deputy_ok, upload sign-head / sign-dep). Dialog: list, one note for all, one signature (TK.signPad) when a chosen kind signs; sent ONE BY ONE through the module's own action (the database checks each); progress "กำลังอนุมัติ i / n"; then the three lists reload once, a toast with counts, and a result dialog listing failures with the database's reason (escaped). Successful ones leave the selection.
- Hooks: repair.js `TK.rep = { canApprove, waitsOnMe, sha256, badge }`, route `inbox` / `my`, menu group "กล่องงานของฉัน (n)" first, home app "กล่องงาน" with the waiting count, "เปิดกล่องงาน →" on the home card รอคุณดำเนินการ; svc.js `Svc.inbox` (steps, at, where, canBulk, approve); veh.js `Veh.inbox` (steps, at, canBulk, sign). CSS ib- in repair.css. Students never get the menu (student nav is separate).
- Checked in the harness (ACTs r76 / r76b / hm76): mine 4 rows with steps; wait: 3 ticks (repair + made-up room + vehicle), empty signature refused with no call, then 2 ok + 1 failing (room) → result dialog shows the reason as text (no markup run), toast counts; 375 / 768 / 1280 nothing wider than the screen; teacher with nothing waiting; `#/my` opens the inbox; student has no inbox link. Not tried with real accounts: the real repair / vehicle RPCs and storage uploads of a bulk run.
- Next (approved order): ปฏิทินกลาง (rooms + vehicles + school events + holidays, warn on big events) — needs its own design and a new table.
- Same day (owner approved the speed-up, ?v=20261229d): bulk approval uploads the signature files first, 3 at a time (`up` per module: repair `S.upload sign-ok`, vehicle `Veh.inbox.upload`), then sends the approvals one by one (`run(x, signPath, sha, note)`; `Veh.inbox.act`); an upload failure marks only that request as failed. ACT r76b: order vup, up:sign-ok, then the actions; result unchanged.

## Round 75 (29 Dec 2026) — database for ปฏิทินโรงเรียน + พัสดุถึงโรงเรียน (no page yet)
- Owner: "ตกลงทั้งสองแบบ ใช้ทาง ก เขียน SQL ได้เลย" then "เริ่มทำต่อ" (= install). Migration db/migrations/20261229100000_tk_cal_mail.sql (+ .rollback.sql), applied as tk_cal_mail + tk_mail_people_aka_fix (`profiles.aka` is text[]: search with array_to_string).
- Switches `private.tk_switch.cal` / `.mail` (default on) in tk_status / tk_set_status / tk_audit ('cal', 'mail' service names). New repair role **`calendar`** (ผู้จัดทำปฏิทินโรงเรียน) in repair_roles check + repair_set_roles (list + label).
- **Calendar:** public.tk_events (title, starts_on / ends_on ≤ 60 days, optional start / end time, place, big, note). `tk_cal(from, to)` (staff, ≤ 100 days) = {editor, events, holidays from private.tk_holidays}; `tk_event_save(p)` / `tk_event_delete(id)` / `tk_event_import(rows ≤ 500, all-or-nothing, same title + start day skipped)` = calendar role or TK admin; logged in private.tk_admin_log service 'cal'. A big event only WARNS bookings (owner: "ให้แค่ระบบเตือน แต่ยังจองได้") — the warning is page work.
- **Mailroom:** public.tk_mail (client-made id, to_user or to_name, carrier, kind, place guard|office, photo `<id>/<name>.jpg` in private bucket **tk-mail** (JPEG 5 MB), status waiting → received | handed | returned, claim_*, done_*, receiver, reminded_at). Loggers = `private.mail_logger()` = repair clerk / sec guard / head / admin / TK admin. `tk_mail_me()` counts, `tk_mail_list(mine|unknown|all)` (unknown board = every staff member, way ก; all = loggers), `tk_mail_people(q)` (loggers, id + name, 20), `tk_mail_save(p)` (push 'mail-new' to the teacher, url '#/mail'), `tk_mail_action(id, receive|claim|unclaim|assign|hand|return, {text,user})` (claim → push 'mail-claim' to every logger; hand needs a receiver name, return a reason). pg_cron **tk-mail-remind** 01:00 UTC = 08:00 Bangkok: one push 'mail-remind' per teacher with parcels waiting > 3 days, ≤ once per 20 h. Photos stay in the database (no Drive copy, owner's standing order).
- Both tables RLS on, no policies, no grants, zz_readonly_guard; functions definer + search_path '' (cal_check is a private plain helper), anon none.
- Rolled-back role test 28 / 28 PASS (teacher reads calendar but cannot write; calendar role writes; bad time / bad import row refused, duplicate skipped; parent refused; teacher cannot log / search people / read all / hand; head logs → teacher notified; bad photo path refused; receive once; unknown board → claim, second claim refused, assign → claimer, hand; reminder once; anon none). Advisors: only accepted kinds. Nothing left behind.
- **Still to build (page):** js/cal.js (month grid, colours, editor page + Excel template, warnings in svc / veh forms), js/mail.js (logging form with camera, lists, unknown board, bell lines), add `tag.like.mail%` to TAGS in repair.js, roles page label 'calendar', nav / home tiles.

## Round 76 (29 Dec 2026, ?v=20261229e) — pages: ปฏิทินโรงเรียน + พัสดุถึงโรงเรียน
- Owner: "ทำหน้าปฏิทินและพัสดุต่อเลย แล้ว push ได้เลย". DB patch tk_mail_urls (db/migrations/20261229110000_tk_mail_urls.sql): parcel notice links are '#/repair/mail…' (sw.js / noticeHref only map '#/repair…' to this site; '#/mail' would have opened Student Life).
- **js/cal.js** (`window.Cal`): `#/cal?m=YYYY-MM&d=YYYY-MM-DD` = month grid (TK.monthGrid) with chips per kind (red ck-big งานใหญ่, purple ck-ev งานทั่วไป, blue ck-room svc_calendar, green ck-veh veh_calendar without shared rides, grey ck-hol tk_holidays; on/off saved in localStorage tk-cal-show), the chosen day as a list (edit / delete for the calendar maker), "งานใหญ่ของโรงเรียนเดือนนี้". 3 calls per month at once (tk_cal + svc_calendar + veh_calendar), kept 60 s. Editor (C.editor from tk_cal): เพิ่มงาน dialog (all day or times, big tick), นำเข้าจาก Excel (CSV template, header row with ชื่องาน, Excel serial dates / 2027-01-10 / 10/1/2570 พ.ศ., time fractions; `Cal.parseRows`; ≤ 500; all-or-nothing in the DB).
  **Warning in the booking forms:** `Cal.scan(root)` runs from setPage on #/svc/new|edit and #/veh/new|edit: under the date field a yellow notice "วันนี้มีงานใหญ่ของโรงเรียน: … · ยังจองได้ แต่ควรตรวจสอบก่อน" (tk_cal for the chosen days, cached 5 min; any error = no notice, never a block).
- **js/mail.js** (`window.Mail`): tk_mail_me at boot (only when the switch exists) → menu "พัสดุถึงโรงเรียน (n)", bell lines (my parcels waiting; loggers: owners to confirm), home tile (logger: ลงรายการพัสดุ; teacher: พัสดุของฉัน). `#/mail?box=mine|unknown|all` (all: cards รอรับ / ไม่ทราบผู้รับ / เดือนนี้ / เวลารับเฉลี่ย, filter รอรับ / ปิดแล้ว), `#/mail/new` (camera photo shrunk to 1600 px JPEG → tk-mail `<id>/p-<t>.jpg` → tk_mail_save; recipient search tk_mail_people (debounced 300 ms) or "ไม่ทราบผู้รับ" + name on the box; carrier / kind / place chips; the form clears and keeps carrier + place). Actions: รับของแล้ว, นี่ของฉัน / ไม่ใช่ของฉัน, ยืนยันเป็นของ…, ระบุผู้รับ, ส่งมอบแล้ว (name), ส่งคืน (reason) — every one asks first. Counts re-read only when a mail-* notice arrives (TAGS has tag.like.mail%), no new timer.
- repair.js: groups cal / mail, TKS cal + mail (จัดการระบบ switches), off keys, routes, notices hidden with the switch, bell + home waits, history service names, roles label 'calendar' (ผู้จัดทำปฏิทินโรงเรียน). css/repair.css ck-* / cal-* / ml-*, dark.css variants. lucide-sub.js rebuilt (tools/mklucide.js, 207 icons) + its integrity hash.
- Checked in the harness (ACTs cal1, warn1, mail1–3) at 375 / 768 / 1280: nothing wider than the screen; made-up `<img onerror>` / `<b>` in titles, places, names stay text. Not tried with real accounts, a real camera upload or a real push.
- Same day (owner: "ทำการ์ดปฏิทิน 7 วันข้างหน้าในหน้าแรกเลย", ?v=20261229f): home card **ปฏิทิน 7 วันข้างหน้า** (`Cal.homeCard(td)`, after the news card): school events (big ones first, badge งานใหญ่) + holidays of today … +6, one row per day with items (วันนี้ / พรุ่งนี้ / weekday + date), link to that day in #/cal; empty = "ไม่มีงานของโรงเรียนใน 7 วันข้างหน้า". Data: `Cal.loadWeek(td)` = one tk_cal call, kept 60 s, asked only when the card scrolls into view (lazyHome 'cal7'). Rooms / vehicle trips stay in their own home cards. css cw-*. Harness: 1280 = one call 2026-12-29|2027-01-04 and the holiday row; 375 / 768 / 1280 with injected events: today highlighted, markup stays text, nothing wider than the screen. (In the headless harness IntersectionObserver never fires at 375 / 768 — the existing dash / rooms lazy cards don't load there either.)
- Same day, end of day (owner: "ทำข้อเปิดปฏิทินใช้ข้อมูลสัปดาห์นี้ซ้ำเลย … ตรวจสอบแก้ไขบัคต่าง ทั้งหมด", ?v=20261229g): the home week card asks tk_cal for the whole current month (+ next month's days the week needs) and keeps the answer 60 s (`tkCache` in cal.js); opening #/cal for this month within that minute needs no tk_cal call (rooms / vehicles still asked); a save / delete / import clears it. Bugs fixed: (1) the gate tablet (`Sec.isGuardDevice`) was sent back to #/sec/gate from every parcel page — now #/mail… is allowed when Mail.ok(), with ลงรายการพัสดุ / พัสดุทั้งหมด in its nav and ลงพัสดุ in its bottom bar; (2) the 60 s refresh could redraw #/mail/new and #/svc/new|edit while being filled — now skipped, and #/cal / #/mail (pages that read their own data) are not redrawn by it; (3) `Mail.onNotice` redraws only a #/mail list with no dialog open and no field focused; (4) the big-events list of the month showed next month's events after the week reuse — filtered to the month shown. Harness cal1 / mail1 / mail3 / home7 at 375 / 768 / 1280 OK. Not tried with a real gate-tablet account.
- Same day (owner: "ทำข้อการ์ดพัสดุโหลดเมื่อเลื่อนถึงเลย", ?v=20261229h): home card **พัสดุรอรับของฉัน (n)** (`Mail.homeCard` / `homeStale` / `loadHome` in mail.js, `#hm-mail`): drawn only when tk_mail_me says the person (staff) has parcels waiting — 0 = no card and no request; the list (tk_mail_list mine, waiting only, 5 rows → #/mail?box=mine) is asked through repair.js `lazyHome('mail', '#hm-mail')` when the card first comes on screen, kept 60 s or until the waiting count changes (a parcel notice reloads tk_mail_me). Harness 375 / 768 / 1280: no request before the card is seen, row drawn after loading, `<b>` in a note stays text, nothing wider than the screen (IntersectionObserver does not fire headless: load triggered by hand in the test).

## Round 77 (30 Dec 2026, ?v=20261230a) — driver allowance in baht
- Owner: "ค่าตอบแทนคนขับในรายงานผู้บริหาร คิดเหมือนกัน 240 บาทต่อวัน". report.js `DRV_RATE = 240` (one rate for Sat / Sun and public holidays): the vehicle report's driver table (renamed "ค่าตอบแทนพนักงานขับรถวันหยุด") has a column ค่าตอบแทน (บาท) = (weekend + holiday days) × 240, a total row (tfoot; its empty cell is a td because ui.js fills an empty th with "จัดการ"), a line stating the rate, and a CSV button (allowance-<date>.csv, bound after the summary is drawn). Days are those tk_report_sum already counts (one per driver per day with a trip). Page only; the rate lives in the page — moving it into veh_settings would need SQL. Harness (fake tk_report_sum) 375 / 768 / 1280: 3+1 days → 960, 1 → 240, total 1,200, driver name with `<b>` stays text, CSV right, nothing wider.

## Round 78 (30 Dec 2026, ?v=20261230b) — sidebar sections, สารบรรณ in the hero, แอปของฉัน folds after 8
- Owner: "จัด sidebar ให้เป็นหมวด" → approved the proposal "ตกลงตามนี้ ทำแบบหัวหมวด": repair.js `NAV_SEC` (ids per heading) + `NAV_ORDER` sorts `groups()`; nav() writes `<div class="nav-label">` before the first group of each section (no heading when a section has no group shown). Sections: (none) กล่องงาน · ข่าวสารและปฏิทิน (news, cal) · ขอใช้บริการ (repair, svc, veh) · งานธุรการ (sbg, mail, store) · ความปลอดภัยและสิ่งแวดล้อม (secg, fives, nutrition) · สำหรับผู้ดูแล (rep, sys). Headings only (not foldable); hidden in the narrow icon sidebar (.nav-mini). A NEW group id must be added to NAV_SEC or it sorts first.
- Hero carousel: slide s6 งานสารบรรณ when `Sb.on()` — clerk: "มีเรื่องรอคุณ n เรื่อง" + รออนุมัติ button; others: "ขอเลขหนังสือออนไลน์"; number = sb_me.waiting (clerk queue + own returned requests); buttons ขอเลขหนังสือ / คำขอของฉัน.
- แอปของฉัน: first 8 icons shown, the rest get `.hm-more` (hidden) behind button `.hm-apps-more` (data-action apps-more, 44 px, aria-expanded) "ดูแอปทั้งหมด (+n)" with the sum of the hidden icons' red numbers; `appsOpen` kept until reload.
- Page only, no SQL. Harness act nav1 (admin + teacher, dark): 375 / 768 / 1280 nothing wider than the screen, 8 → 16 → 8 icons, slide buttons right. Not tried with real accounts.
- sb_me real data 30 Dec 2026: sb_people empty (no ธุรการกลาง yet), starts not set, 1 numbered memo + 1 pending incoming letter (test entries?) — told the owner.

## Round 79 (30 Dec 2026, ?v=20261230c)
- Owner's 8-point list. Page-only now: (8) calendar labels งานใหญ่ของโรงเรียน → **กิจกรรมของโรงเรียน**, งานทั่วไป → **กิจกรรมบริหารทั่วไป** everywhere in js/cal.js (chips, day list, month card, form tick, booking-form warning, week card badge, Excel template header); the Excel import still accepts the old header / value "งานใหญ่". (7, names only) sidebar group **รับฝากพัสดุ** (was พัสดุถึงโรงเรียน, also in the switch / log lists of repair.js) and **แจ้งพัสดุเข้า** (was ลงรายการพัสดุ: menu, app tile, page title, button). DB push texts of tk_mail_* still say พัสดุถึงโรงเรียน (changed with the round-mode SQL). (4, part) ทะเบียนหนังสือ: month filter = ตั้งแต่เดือน + ถึงเดือน (`m`, `m2`; m alone = one month as before), CSV name / print title show the range. saraban.js is the shared master file — other sites keep the old copy until their developers copy it.
- SQL drafts waiting for approval in db/ready: 20261230100000_tk_cal_month (one call = tk_cal + svc_calendar + veh_calendar, invoker, each part's own checks, failed part = null; page change follows after install) and 20261230110000_svc_after_hours_sec_push (trigger on svc_bookings: approved / cancelled-after-approved booking on Sat / Sun / tk_holidays / before 07:00 / after 16:30 → sec_notify to guard + head, falls back to admins; url #/cal?d=).
- Open for owner decisions: saraban dept visibility (dept_head / deputy read own dept; all staff read numbered non-secret คำสั่ง for item 6 — today a teacher sees only own requests), news intake for LED / page (new table + team roles), parcel round mode + "แจ้งรอรับพัสดุสำคัญ" (new tables), parent temporary vehicle registration at the barrier (NOT built: only teacher-booked visitors via sec_visitor_book exist).

## Round 80 (30 Dec 2026, ?v=20261230d) — owner approved items 1, 4, 5, 6, 7 + "ล้างข้อมูลพัสดุอัตโนมัติ"
- Migrations INSTALLED (db/migrations): tk_cal_month (calendar month = one call; cal.js uses it, falls back to the 3 old calls if missing), sb_dept_read_orders (sb_entries read: + dept_head / dept_deputy of the dept, + every staff member reads numbered / cancelled non-secret คำสั่ง / ประกาศ; sb_history keeps the old readers only — files follow sb_entries RLS), tk_mail_rounds, tk_pr_requests. Rolled-back role tests: teacher sees only the non-secret order (not secret, not dept memo, no history), parent 0; teacher can't post rounds / mark arrived; PR: teacher can't accept, other teacher reads 0, javascript: link refused, admin posts; anon executes none; advisors = accepted kinds.
- Saraban page: canReg includes dept_head / deputy; everyone else gets menu "ค้นหาคำสั่ง / ประกาศ" = the register page limited to order / ann chips (PUBLIC_REG).
- รับฝากพัสดุ: tables tk_mail_rounds (1–3 photos `<id>/round-*.jpg` in tk-mail, label รอบเช้า <11:00 / เที่ยง <13:30 / บ่าย + HH.MI, ≤12 a day, push to every active staff member = private.mail_all_staff, tag mail-round) and tk_mail_expect (urgent / official / fresh / fragile / proxy (needs for_name), ≤5 open per teacher, push to mail_loggers; logger มาถึงแล้ว → push owner; done / cancel). RPC-only (no table grants). tk_mail_me + expect / my_arrived / round_at. Lists mine / all now 14 days (was 120 / 60). Clean-up: cron tk-mail-cleanup 02:40 Bangkok removes rounds > 14 days, photos of closed parcels > 14 days (photo set null), closed notices; file paths queue in private.tk_mail_purge, a logger's mail page deletes them (storage delete policy "tk mail purge delete" = exactly queued paths, then tk_mail_purge_done). Push texts "พัสดุถึงโรงเรียน" → "รับฝากพัสดุ" in every function. Page: default tab รอบพัสดุ; tabs รอบพัสดุ / พัสดุของฉัน / ไม่ทราบผู้รับ / พัสดุสำคัญ / ทั้งหมด; #/mail/new = ลงรอบพัสดุ (main), #/mail/one = old one-parcel form ("ลงพัสดุทีละชิ้น"); gate tablet nav + พัสดุสำคัญ.
- ขอขึ้นจอ LED / เพจ: js/pr.js (route #/news/pr, under ประกาศ / ข่าวสาร sub-menu), table tk_pr_requests (select under RLS: own or private.pr_staff), private bucket tk-pr (`<id>/pr-*.jpg`, ≤5, upload before save), RPCs tk_pr_save / tk_pr_action (accept / post (https link only) / reject (reason) / cancel by owner while pending) / tk_pr_me. New repair_roles pr_head / pr_team (constraint + repair_set_roles patched; ผู้ใช้และสิทธิ์ columns); TK admins get the pushes until someone has the role. Store.staff() ignores pr roles.
- NOT done: item 2 (svc after-hours push → security) still waits in db/ready (owner did not answer the install question); item 3 parent temporary vehicle registration: owner chose "ผู้ปกครองเองผ่านหน้านักเรียนใน Student Life · ใช้เฉพาะช่วงรับส่ง" — Student Life is another developer's site, so the page part needs them; times of the pick-up windows not given yet.

## Round 81 (30 Dec 2026, ?v=20261230e) — icons: กิจกรรม 5ส. = school logo, รับฝากพัสดุ = truck
- Owner sent the school's 5ส logo: img/icon-5s.png (128 px, round, transparent corners, cropped from the sent picture; original not in the repo). repair.js wraps `UI.icon` once at load: name `'tk-5s'` → `<img class="ic-img">`, every other name stays Lucide. Used in the sidebar group + item, app tile a2, student bottom bar, TKS / LOG_SVC (fives.js menu too). push.js takes `icon` before repair.js loads — fine, it never asks for tk-5s. CSS `img.ic-img` in repair.css (18 px; sidebar 22, app tile 40 / 34 on phones). To change the picture: replace the file and bump its `?v=` inside repair.js line 5.
- รับฝากพัสดุ uses Lucide `truck` everywhere (sidebar, tile a8, home card, menu แจ้งพัสดุเข้า, gate tablet nav, TKS / LOG_SVC) so it is not confused with คลังพัสดุ.
- Checked in the harness at 375 / 768 / 1280: logo loads, page not wider than the screen.

## งานค้าง / รอเจ้าของตัดสินใจ (owner, 30 Dec 2026: "เก็บงานที่ฉันยังไม่ได้ทำ จัดการ หรืออนุมัติไว้ เด๋วกลับมาทำต่อ")
Read this list first when the owner comes back.
1. ~~Item 2 after-hours push~~ — DONE in Round 82. ~~Nutrition SQL~~ — installed in Round 83.
2. **Item 3 — parents register a temporary car for the barrier gate:** owner wants it on the student page of Student Life, only during pick-up / drop-off. Blocked: (a) that page is in Student Life (another developer's site — not ours to edit); (b) pick-up times not given (proposed 06:00–08:30 and 15:00–18:00, editable by the security head). Owner must give the times and say who builds the Student Life side.
3. **PR roles:** set หัวหน้างานประชาสัมพันธ์ / ทีมงานประชาสัมพันธ์ at ระบบ → ผู้ใช้และสิทธิ์ (until then nobody receives "ขอขึ้นจอ LED / เพจ" requests except admins).
4. **สารบรรณ settings:** set ธุรการกลาง / ธุรการฝ่าย / หัวหน้าฝ่าย in ตั้งค่าสารบรรณ (owner said they set themselves / นายญานกร as main clerk for testing — not verified); decide whether to keep the 2 test entries.
5. **Speed:** server-side สารบรรณ search postponed (2 entries on 30 Dec 2026) — build it when sb_entries passes ~1,000 rows; index sb_entries_created added in Round 83.
6. **Older offers still open:** next security step, 5ส "last period" label, Drive copies (postponed), git history rewrite, frame-ancestors header.
7. **Other sites** (TK HR / Student Life / THK-Academic): notice written in docs/saraban-update-2026-12-30.md (no developer session was running on this PC to message); the owner forwards the link.
8. Nothing tried yet with real accounts / real phones for Rounds 79–81 (calendar one-call, saraban rights, รอบพัสดุ, PR requests, clean-up cron).

## Round 82 (30 Dec 2026, ?v=20261230f) — after-hours push installed, 5ส logo WebP, nutrition viewers (page only), notice-link fix
- Owner: "1 ทำข้อย่อโลโก้ 5ส เป็น WebP เลย 2 แจ้งผู้พัฒนาเว็บอื่น ได้เลย 3 ติดตั้งการแจ้งงานรักษาความปลอดภัย… ได้เลย 4 งานโภชนาการ… นักเรียนร้องเรียน ควบคุมปุ่มเหมือน 5ส / ครูทั่วไปดูภาพรวม / ทีมงาน และหัวหน้า ตรวจ ดูรายงาน ตามที่ตั้งไว้".
- (1) img/icon-5s.webp 96 px, 3.7 KB (was the 28 KB PNG, removed), made with Chrome canvas.toDataURL('image/webp', 0.95) in the harness (no WebP tool on this PC). repair.js line 5 src ?v=20261230f.
- (3) **Installed** db/migrations/20261230110000_svc_after_hours_sec_push.sql (+ 20261230150000_tk_notice_links_fix): trigger svc_after_hours_push on svc_bookings — approved, or cancelled from approved / in_preparation / ready, and outside school hours (Sat / Sun, private.tk_holidays, starts < 07:00, ends > 16:30, spans days) → sec_notify to guards + heads (sec_people falls back to sec admins / TK admins while no guard account exists), tag svc-after-hours, link #/repair/cal?m=&d=. Rolled-back test: Saturday approve → 6 people, cancel from in_preparation → 6, weekday 09–12 → 0, weekday to 18:00 → 6, no phone in the text, none in acad_notices.
- **Bug found + fixed (tk_notice_links_fix):** private.push_notify sends a link starting #/news, #/cal, #/sv, #/tt … to THK-Academic's inbox (acad_notices). The new push and Round 80's PR requests (tk_pr_save / tk_pr_action '#/news/pr…') used such links, so our bell would never have shown them (0 had been sent). Now '#/repair/cal…' / '#/repair/news/pr…'. **Rule: every TK notice link is '#/repair/<route>'.**
- (2) docs/saraban-update-2026-12-30.md = notice for the TK HR / Student Life / THK-Academic developers (copy saraban.js from main, bump ?v=, what changed, the push_notify link rule). ListAgents: no other session on this PC, so nobody was messaged directly.
- (4) **Page part live, SQL waiting** (db/ready/20261230160000_nt_viewers_student_switch.sql + rollback; apply_migration refused by auto mode). SQL: private.nt_config (students_report, teachers_view, default both on), private.nt_students_on / nt_viewer, nt_student_id checks students_report, tk_status adds nt_students, nt_settings adds config, nt_me adds viewer / students_report / teachers_view, new nt_overview(week) (viewer; score, level, failed items; no inspector name, reports, photos), nt_config_save(p) (head or TK admin, not executive, nt_log). Site: nutrition.js viewOnly() → board() reads nt_overview, overview without the reports card / check button / shop link + "ดูได้อย่างเดียว" note, other #/nt pages redirect viewers to #/nt; settings page = two switches above the tabs when d.config exists; repair.js menu group + tile "ผลตรวจร้านอาหาร" for viewers, ntPage allows viewers, Store.stuNt also needs tk.nt_students !== false. Before the SQL: nt_me has no viewer, tk_status no nt_students → exactly as before.
- Checked in the harness: teacher viewer at 375 / 768 / 1280 (3 shops, no reports / check / shop links, escape OK, no overflow), head settings at 375 / 768 / 1280 (switch sends {"teachers_view":true}, row wraps at 375). Lesson: a JS String.replace replacement turns `$$` into `$` — use split/join for code edits.

## Round 83 (30 Dec 2026, ?v=20261230g) — nutrition SQL installed, sb_entries index
- Owner: "ติดตั้งฐานข้อมูลงานโภชนาการได้เลย / รับข้อเสนอความเร็ว".
- **Installed** db/migrations/20261230160000_nt_viewers_student_switch.sql (moved from db/ready). Rolled-back test with real accounts (teacher not on the team, TK admin, a parent): switch on → teacher viewer true, staff false, nt_overview OK with no by_name / open_reports / photo / answers, nt_board / nt_reports_list / nt_config_save refused for the teacher; admin nt_settings has config, nt_config_save OK + tk_admin_log row, a non-boolean value refused; teachers_view off → teacher viewer false + overview refused; students_report off → parent student false, tk_status nt_students false, nt_shops_public refused; on again → true; parent never a viewer; anon executes none. Switch really off → teacher viewer false, overview refused.
- **State found:** the owner had already switched nutrition ON (30 Dec 2026 18:49 Bangkok); 0 shops, 2 team members. With teachers_view on by default, every teacher now has the menu "งานโภชนาการและอนามัย → ภาพรวมร้านอาหาร"; while there are no shops it says "ยังไม่มีร้านในระบบ · ทีมงานโภชนาการกำลังเตรียมข้อมูล" (viewer wording, nutrition.js).
- Speed: server-side saraban search NOT built — sb_entries has 2 rows, the 1,500-row read costs nothing now and the file is shared by 4 sites. Added index sb_entries_created (created_at desc) for the newest-first read (migration 20261230170000_sb_entries_created_idx + rollback). Build the server search when the register passes ~1,000 entries.

## Round 84 (30 Dec 2026, ?v=20261230h) — ภาพรวมร้านอาหาร grouped by zone
- Owner: "รับข้อเสนอแบ่งร้านตามโซน". Page only (nutrition.js overview + nutrition.css), team and ordinary teachers alike. Zone = nt_shops.zone (typed by the head in ตั้งค่า → ร้าน; empty = "ไม่ระบุที่ตั้ง", key '-'), order = the shops' own order.
- With 2+ zones: chips "ทุกโซน (n)" + one per zone (counts) under the week picker; no zone chosen → one heading per zone (building icon, "n ร้าน") with its own grid, zones emptied by the status filter are skipped; a chosen zone (?z=) → one grid, and the status cards count that zone only. One link builder `go()` keeps week + f + z together (week arrows, cards, chips, ล้างตัวกรอง). One zone → page unchanged.
- Checked in the harness with 34 made-up shops in 4 zones (one HTML-like name, one long zone name) at 375 / 768 / 1280: chips wrap, 44 px on phones, nothing wider than the screen, names escaped. Icon `building` (in the lucide subset; `map-pin` is not and would load the full library).

## Round 85 (30 Dec 2026, ?v=20261230i) — "พัฒนาโดย" in the sidebar + สารบรรณ integration guide
- Owner (screenshots of THK-Academic / TK HR sidebars): "เพิ่มส่วนพัฒนาโดย ของ tk one ให้เหมือน แอปอื่นๆ". index.html `.sidebar-about` = "เว็บไซต์งานบริการของโรงเรียน ใช้งานภายในโรงเรียน · **พัฒนาโดย :** กลุ่มบริหารทั่วไป โรงเรียนธรรมศาสตร์คลองหลวงวิทยาคม ตำบลคลองหนึ่ง อำเภอคลองหลวง จังหวัดปทุมธานี 12120 · ใช้บัญชีเดียวกับระบบ Student Life · ไปที่ Student Life". "กลุ่มบริหารทั่วไป" is Claude's reading (TK ONE = the central clerk's / general-admin site) — owner may correct. repair.css `.sidebar-about b{color:inherit}` (styles.css made it white for the old navy sidebar → invisible on the light theme). Hidden in the narrow icon sidebar as before. Checked 375 / 768 / 1280, light + dark.
- Owner: "ขอสรุป ไฟล์ .md งานสารบรรณทั้งหมด เพื่อให้ผู้พัฒนาฝ่ายอื่นได้พัฒนาของตนเองให้เชื่อมโยงกัน". **docs/saraban-integration-guide.md** (for the other sites' developers): purpose, 7 registers + number formats, flows (request / incoming / clerk tools), roles from the live RLS (dept_clerk / head / deputy all read every entry of their dept incl. secret; teachers search numbered non-secret order / ann), tables + statuses, RPCs + sb_save keys, bucket sb-files rules, Drive copy path, notice tag / link / inbox per site, Sb.init host contract, level-2 integration (an app keeps the entry id, never the number; reads routed incoming letters), rules, not-built list. Update it whenever saraban changes.

- **งานสารบรรณ: own department only + ordinary teachers see two pages (owner, 1 Jan 2027: "งานสารบรรณของฝ่ายต่าง ๆ ไม่ต้องแสดงข้ามฝ่าย … มีแต่ทั่วไปเห็นหมด" · "ภาพรวมสารบรรณ ครูทั่วไปห้ามเห็น มีแต่ครูธุรการของแต่ละกลุ่มงาน ครูทั่วไปโชว์แค่ ขอเลขหนังสือ + คำขอของฉัน" · Student Life "ขอเลขอะไรเองได้เหมือนเดิม"; page only, master THK-Repair js/saraban.js copied byte-identical to TK HR / Student Life / THK-Academic):** `allDepts()` = site onestop (TK ONE) or no host dept; `here(L)` narrows the overview and list pages to entries of the host dept (+ incoming letters routed to it); the full register is locked to the host dept on department sites (`lock`), the public คำสั่ง / ประกาศ search (non-register users, added by the TK ONE developer 30 Dec) stays school-wide for desk users; the new-request form offers only the host dept on department sites (an old entry of another dept keeps its own). `desk()` = central clerk, executive (S.me.exec), any department role (clerk / head / deputy), main / admin → overview, queue, incoming letters, register; everyone else = menu ขอเลขหนังสือ + คำขอของฉัน only and any other path lands on คำขอของฉัน (opening ?id= still works). **Page only — the database rights (sb_* RLS) are unchanged.** Note: ordinary teachers no longer see the "ค้นหาคำสั่ง / ประกาศ" page (owner's newest instruction overrides the 30 Dec one). THK-Repair ?v=20270101a; test in TK HR 'งานสารบรรณ (1 Jan 2027)…'. Student Life help_faq +2 (help_faq_saraban_own_dept(_keywords); 7 samples 0.56–1.08).
