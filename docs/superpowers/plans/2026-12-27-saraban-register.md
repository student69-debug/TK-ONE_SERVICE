# งานสารบรรณ (central number register) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One school-wide register of document numbers in the shared Supabase database, used through the same page file `js/saraban.js` in TK One Stop, TK HR, Student Life and THK-Academic, replacing One Stop's old saraban phase 1–2.

**Architecture:** Tables `public.sb_*` with RLS (select only) and SECURITY DEFINER RPCs that decide every step; numbers are issued in the database under an advisory lock per register + year; files in the private bucket `sb-files`. `js/saraban.js` is identical in the four sites and talks to its host only through `Sb.init(host)` (Supabase client, user, site code, home department, redraw hooks); it draws into one container (`Sb.mount(el, path, q)`).

**Tech Stack:** Postgres 17 (Supabase), plpgsql, plain JS + lucide, each site's copy of Student Life's `ui.js`.

**Spec:** `docs/specs/2026-12-27-saraban-register-design.md` (this repo).

## Global Constraints

- Registers: `in` หนังสือรับ, `out` หนังสือส่ง (circular `ว` shares the run), `order` คำสั่ง, `memo` บันทึกข้อความ, `ann` ประกาศ, `cert` เกียรติบัตร (ranges).
- Departments (codes): `hr` บุคคล, `gen` บริหารทั่วไป, `acad` วิชาการ, `life` กิจการนักเรียน, `budget` งบประมาณ.
- Sites (codes, where a request was filed and where its notices go): `onestop`, `hr`, `life`, `acad`.
- Year = Buddhist year of Bangkok time when the number is issued; every register starts at 1 each year, or at the start number the main clerk set for that register + year.
- A request cannot be sent without ≥ 1 attached file; a certificate request needs a memo file too (same rule: ≥ 1 file) and a count 1–2000.
- Numbers are unique per register + year + sub (inserted number `105/1` = seq 105 sub 1) among non-cancelled rows; certificate ranges may not overlap.
- Every change by a clerk is kept in `public.sb_history` (who, when, action, old → new of each changed field).
- Nothing is deleted; cancel / withdraw only (spec §9: no bin — exception to the 30-day-bin rule).
- Security: RLS on, policies `to authenticated`, revoke default insert / update / delete, `zz_readonly_guard` on every public table, RPCs `security definer set search_path = ''`, no anon execute; never errcode 40001 (use PT409); every DB / user value through `UI.esc` before HTML.
- Secret rows (`secret`) are never copied to Google Drive; Drive file names carry the number only, no subject.
- Executives (Student Life role `executive`) read everything, write nothing (existing `readonly_guard`).
- Notices: to clerks → tag `saraban`, url `#/repair/sb?id=<id>` (One Stop bell); to people of a site → hr: tag `hr-saraban` url `#/sb?id=`; acad: tag `acad-saraban` url `#/sb?id=` (push_notify gets a tag rule for `acad-`); life: tag `sb` url `#/sb?id=`; onestop: tag `saraban` url `#/repair/sb?id=`. Texts carry number + subject's first 60 characters, never a student name.
- Every css / js link change bumps that site's `?v=` stamps (all the same value), plus sw.js when the site's rules say so.
- Public repos: no real names / e-mails / secrets in commits.

## Review Focus

- Two clerks approving at the same moment must never get the same number (advisory lock per register + year; test with two sessions in one rolled-back run).
- A clerk editing a number into one that is already used (or overlapping a certificate range) must be refused with a clear Thai message, not a raw constraint error.
- The year change: a request approved at 00:05 on 1 Jan 2570 (Bangkok) gets `…/1` of 2570 even if it was sent in 2569.
- A teacher must not read another teacher's request, its files, or a department's incoming letter they are not head / deputy / clerk of (RLS + storage policy).
- A requester's resend after "ส่งกลับ" keeps the same row (no second number, no lost files).

---

### Task 1: Remove the old saraban (DB + One Stop page files)

**Files:**
- Create: `db/migrations/20261227100000_sb_old_drop.sql`
- Delete: `js/sb.js`, `js/sbio.js`; Modify: `index.html` (drop their script tags)

- [ ] **Step 1:** Re-check the old data: `select kind, status, doc_no from sb_docs` and `select count(*) from storage.objects where bucket_id='sb-files'`. Expect 1 unnumbered memo draft, 0 files. If any numbered row or any file exists → stop and ask the owner.
- [ ] **Step 2:** Write the migration: drop policies "sb files read / upload / delete", "sb memo pdf replace"; drop functions `public.sb_*` (all 13 public) and `private.sb_*` (all 7 private; use the exact signatures from `pg_proc`); drop tables `sb_doc_people`, `sb_docs`, `sb_units`, `private.sb_counters`, `private.sb_settings`; remove the `sb-files` branch of `public.drive_sync_target` with a checked replace (the branch text must be found, else `raise exception`); keep the bucket `sb-files` (empty) and keep `'sb-files'` in `private.drive_retry_list`; keep `private.tk_switch.saraban`; keep `repair_roles` rows / constraint as they are.
- [ ] **Step 3:** Apply it; check `pg_proc` / `pg_class` / `pg_policy` have no `sb_` leftovers except the bucket.
- [ ] **Step 4:** Delete `js/sb.js`, `js/sbio.js`, their tags in `index.html`. `node --check js/repair.js`. (repair.js keeps its `window.Sb` hooks; they are inert until Task 4 adds saraban.js.)
- [ ] **Step 5:** Commit (not pushed until Task 4).

### Task 2: New schema + RPCs

**Files:**
- Create: `db/migrations/20261227110000_sb_register.sql`, `db/migrations/20261227110000_sb_register.rollback.sql`, `db/tests/sb_register_check.sql` (one do-block ending `raise exception 'ROLLED BACK %'`)

**Interfaces (Produces):**
- Tables
  - `public.sb_entries(id uuid pk, reg text, year int, seq int, seq_end int, sub int default 0, circular bool default false, doc_no text, status text, dept text, site text, doc_date date, from_text text, to_text text, subject text, urgency text default 'normal', secret bool default false, signer text, qty int, ext_no text, ext_date date, recv_at timestamptz, dir_note text, action_note text, note text, files text[] default '{}', dir_files text[] default '{}', requester_id uuid, requester_name text, numbered_by uuid, numbered_name text, numbered_at timestamptz, return_note text, cancel_note text, created_at, updated_at)`; status in `draft|pending|returned|numbered|wait_dir|routed|cancelled|withdrawn`; reg / dept / site / urgency checked against the lists; exclusion constraint `(reg =, year =, sub =, int4range(seq, coalesce(seq_end, seq), '[]') &&) where seq is not null and status <> 'cancelled'` (btree_gist in schema `extensions`).
  - `public.sb_routes(entry_id uuid → sb_entries cascade, dept text, at, by_name text, pk (entry_id, dept))`.
  - `public.sb_history(id bigserial, entry_id uuid, at, by_user uuid, by_name text, action text, changes jsonb)` (index entry_id).
  - `public.sb_people(user_id uuid → profiles cascade, role text in 'main'|'clerk'|'dept_clerk'|'dept_head'|'dept_deputy', dept text null (required for dept_*), by_name, at, unique (user_id, role, coalesce(dept,'')))`.
  - `public.sb_settings(id int pk check id=1, formats jsonb, starts jsonb, updated_at, by_name)`; formats default `{"in":"{n}","out":"ศธ 04314.11/{n}","circ":"ศธ 04314.11/ว{n}","order":"{n}/{y}","memo":"{n}","ann":"{n}/{y}","cert":"{n}-{m}/{y}"}` (`{n}` = seq + `/sub` when sub > 0, `{m}` = seq_end, `{y}` = year); starts `{"<reg>:<year>": n}`.
- Helpers (private, no grants): `sb_role(text)`, `sb_clerk()` (main or clerk), `sb_main()`, `sb_admin()` (= `private.repair_has('admin')`), `sb_in_dept(dept, roles text[])`, `sb_can_read(uuid)` (set-based in policies, see below), `sb_fmt(reg, circular, year, seq, seq_end, sub)` → doc_no, `sb_next(reg, year)` (under `pg_advisory_xact_lock(hashtext('sb:'||reg||':'||year))`: greatest(max over all rows incl. cancelled of coalesce(seq_end, seq), starts − 1) + 1), `sb_hist(entry, action, old jsonb, new jsonb)`, `sb_notify(users uuid[], site text, title, body, entry uuid)` (picks tag / url per Global Constraints), `sb_upload_ok(name text)`.
- RLS select policy on sb_entries: `(select private.is_staff()) and (requester_id = (select auth.uid()) or (select private.sb_clerk()) or (select private.my_role()) = 'executive' or (dept in (select dept from public.sb_people where user_id = (select auth.uid()) and role = 'dept_clerk')) or (reg = 'in' and id in (select r.entry_id from public.sb_routes r join public.sb_people p on p.dept = r.dept and p.role in ('dept_clerk','dept_head','dept_deputy') and p.user_id = (select auth.uid()))))`; sb_routes / sb_history readable when the entry is; sb_people readable by own rows, clerks, admin; sb_settings by staff.
- RPCs (all `security definer set search_path = ''`, execute to authenticated only):
  - `sb_me() → jsonb {on, admin, main, clerk, depts:[{dept, role}], waiting, formats}` (`on` = `private.tk_switch.saraban`; waiting = pending count for clerks + wait_dir count for clerks + returned own + routed to my depts in 14 days not yet opened — keep simple: clerks: pending + wait_dir; others: own returned).
  - `sb_save(p jsonb) → uuid`: requester draft / send (`p.send`), reg ≠ 'in' unless `p.forward_in` (staff forwards an incoming letter), files must be own uploads in `<id>/`, `send` needs ≥ 1 file, cert needs qty; status → pending; notify clerks; 30 sends a day.
  - `sb_withdraw(id)`: requester, status draft|pending|returned → withdrawn.
  - `sb_clerk(id uuid, action text, p jsonb) → jsonb`: clerk only. `approve` (pending → numbered; `in` → wait_dir; optional `p.seq` / `p.sub` = insert a chosen number, refused when taken) · `return` (pending → returned, note required) · `edit` (any field incl. seq / sub / seq_end / year / circular / doc_date / files; doc_no recomputed; history keeps old → new) · `cancel` (note required; status cancelled, number kept on the row) · `route` (`in` only: `p.depts` ≥ 1, `p.dir_note`, optional `p.dir_files`; wait_dir|routed → routed; notify dept_clerk / dept_head / dept_deputy of each new dept on their dept's site) · `unroute` (`p.dept`).
  - `sb_direct(p jsonb) → uuid`: clerk enters a numbered row at once (incoming letter registration with ≥ 1 file → wait_dir; or back-filled number of any register, optional chosen seq).
  - `sb_people_set(user uuid, role text, dept text, on bool)`: `main` only by `sb_admin()`; others by main or admin; history in `registry_history`? No — in sb_history with entry_id null.
  - `sb_settings_set(p jsonb)`: main or admin; formats (each must contain `{n}`), starts (`reg:year` → 1..999999).
  - `sb_staff() → [{id, name}]`: clerks / main / admin only (people picker).
- Storage policies on `sb-files`: insert when `private.sb_upload_ok(name)` (path `<uuid>/<name>`, uuid = own draft / pending / returned entry or a not-yet-used id, or clerk any; ≤ 60 files a day per user), select when the entry is readable (`exists (select 1 from public.sb_entries e where e.id = private.as_uuid(split_part(name,'/',1)))` under RLS) or own upload, no update / delete.
- `drive_sync_target` branch `sb-files`: numbered, not secret → `งานสารบรรณ/<year>/<ทะเบียน>/<doc_no with / → _>_<file>`; else null.
- `push_notify`: `v_acad` also true when `p_tag like 'acad-%'` (checked replace).

- [ ] **Step 1:** Write `db/tests/sb_register_check.sql` first: rolled-back do-block, test users picked by role from profiles; cases = the five Review Focus lines + teacher send without file refused, clerk approve gives `ศธ 04314.11/1`, circular next gives `ศธ 04314.11/ว2`, cert qty 62 → `1-62/2570` then next cert starts 63, edit into a taken number refused (PT409 message), cancel keeps the number and next issue skips it, route to two depts → their head reads it and another teacher does not, executive reads, anon no execute, every RPC definer + `'search_path=""' = any(proconfig)`.
- [ ] **Step 2:** Write the migration + rollback (rollback = drop everything it creates, restore push_notify / drive_sync_target text it patched).
- [ ] **Step 3:** Apply; run the check; expect `ROLLED BACK … 0 FAIL`. Run `get_advisors` security: only accepted kinds.
- [ ] **Step 4:** Commit migration + rollback + check.

### Task 3: `js/saraban.js` (shared page)

**Files:** Create `js/saraban.js` (+ `css/saraban.css`, prefix `srb-`) in THK-Repair; later copied byte-identical to the other sites.

**Interfaces (Produces):** `window.Sb` with `init(host)`, `on()`, `menu() → [[route, icon, label]]`, `me`, `loadMe()`, `onNotice()`, `title(path)`, `mount(el, path, q)`, `route(path, q)` (One Stop shape: calls `host.setPage`). `host = { sb, me:{id,name}, site, dept, setPage(title, html), render(), nav(), base:'#/sb' }`.

Pages (path after `sb`): `''` overview (cards: รอฉัน / ถูกส่งกลับ / ของฉัน / clerk: รออนุมัติ, รอ ผอ.), `new` (reg chips, dept select defaulting to host.dept — One Stop offers gen / budget, fields per register as in spec §3, files ≥ 1, secret tick, ส่งขอเลข / บันทึกร่าง), `edit/<id>`, `mine`, `in` (incoming routed to my depts + clerk all), `queue` (clerk: pending + wait_dir with approve / return / route buttons), `reg` (clerk + dept clerks + executive: register table with filters reg / dept / year / month / status / text, CSV + Excel via `UI.loadXlsx`, monthly print A4), `settings` (main / admin: formats, start numbers, people per role / dept), `?id=<id>` detail (fields, files via signed links, routes, history, clerk tools: approve with optional chosen number, return, edit dialog, cancel, route dialog with dept ticks + ผอ. สั่งการ + photo).

- [ ] **Step 1:** Write the file; every DB value via `UI.esc`; dialogs via `UI.dialog` / `UI.confirm`; no `confirm(` / `alert(`; ids in HTML escaped.
- [ ] **Step 2:** `node --check js/saraban.js`.

### Task 4: One Stop host + deploy

- [ ] Add `css/saraban.css` + `js/saraban.js` tags before repair.js; repair.js: `Sb.init({...site:'onestop', dept:'gen'})` after Store is ready; hooks already use `Sb.on/menu/me.waiting/loadMe/onNotice/route`; bell line text "งานสารบรรณ · รอคุณ n"; TKS saraban label kept; bump `?v=`; `node --check`; harness / headless check at 375 / 768 / 1280; commit; push; check live; CLAUDE.md round entry.

### Task 5: TK HR host

- [ ] Copy `js/saraban.js` + `css/saraban.css`; index.html tags before main.js; `modules.js` item `sb` "งานสารบรรณ" (replaces nothing: keep `docs` record list); `PAGES.sb` returns `{title, html:'<div id="srb-root"></div>', after: () => Sb.mount(...)}`; `curKey` maps `sb`; `Sb.init({site:'hr', dept:'hr'})`; `tests/fake-supabase.js` fakes `sb_me` / `sb_entries`; `tests/layout.mjs` routes `sb`, `sb/new`; run `node --check js/*.js`, `node tests/run.mjs`, `node tests/layout.mjs`; bump `?v=`; commit (ket20kantapong-ux identity); `git pull --rebase`; push; CLAUDE.md.

### Task 6: Student Life host

- [ ] Copy files; main.js `navHTML` link + route branch `parts[0]==='sb'` (sync: return container html; `after` → `Sb.mount`); bell line from `Sb.me.waiting`; `checkNotices` tag `sb` → `Sb.onNotice()`; `Sb.init({site:'life', dept:'life'})`; help_faq migration `help_faq_saraban` (5–10 questions, test with `private.help_find` ≥ 0.4); `node tests/run.mjs` (no pipe); bump `?v=`; commit; push; CLAUDE.md "What exists" + "Changes since the manual".

### Task 7: THK-Academic host

- [ ] Copy files; app.js nav group + `render()` branch for `sb`; expose a `setPage` adapter to Sb; `NOTICE_URL` accepts `#/sb`; bell line; `CL.LOG` entry + history tab; `tools/crawl.html` route + fakes; help_faq rows; `node tests/run.mjs`; `sh tools/crawl.sh`; bump `?v=`; commit; push; CLAUDE.md.

### Task 8: Security wrap-up

- [ ] Re-run `db/tests/sb_register_check.sql`; read-only catalog check (RLS on 5 tables, guard on 5, no anon, all definer + search_path); advisors; report numbers to the owner.
