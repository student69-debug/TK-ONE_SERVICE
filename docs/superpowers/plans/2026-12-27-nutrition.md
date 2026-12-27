# งานโภชนาการและอนามัย — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Teachers on the nutrition team check 25 school food shops every week against a checklist (pass / fail per item, score and level computed in the database). Students report shop problems through a QR code at each shop and a new student tab on the TK ONE sign-in page.

**Architecture:** One migration `nt_core` adds a switch column and RLS-locked `nt_*` tables, reached only through SECURITY DEFINER `nt_*` RPCs, plus a private bucket `nt-files`. This is the fs_core / tk_news pattern. The site gets `js/nutrition.js` + `css/nutrition.css`, lazy-loaded by `js/repair.js` the same way `js/fives.js` is. The student sign-in reuses Student Life's `parent-activate` edge function without changing it.

**Tech Stack:** plain HTML/CSS/JS (no build), Supabase Postgres 17 + RLS + Storage, supabase-js already on the page, qrcode-generator 1.4.4 through the existing `loadQr` pattern in js/sec.js.

**Spec:** `docs/specs/2026-12-27-nutrition-design.md`

## Global Constraints

- Prefixes: tables / RPCs `nt_`, CSS classes `nt-`, routes `#/nt/...`, notice tags `nt-...`. Never reuse a styles.css class name (`.lg`, `.grid`, `.sm`).
- Every new table:
  - RLS on, no policies;
  - `revoke all … from anon, authenticated`;
  - `create trigger zz_readonly_guard before insert or update or delete on public.<t> for each statement execute function private.readonly_guard();`
- Every RPC:
  - `security definer set search_path to ''`;
  - checks the role inside;
  - `revoke all … from public, anon`, `grant execute … to authenticated`;
  - never raises 40001 (use PT409 for "changed meanwhile");
  - no plpgsql variable named like a column;
  - every UPDATE has a WHERE.
- Switch `private.tk_switch.nutrition boolean not null default false`. It stays OFF; only the owner turns it on.
- Shared functions `tk_status`, `tk_set_status`, `tk_admin_audit` and `tk_audit` are changed only by checked `replace` on `pg_get_functiondef`. Raise if the text did not change.
- Student Life files and the `parent-activate` / `drive-sync` edge functions are not edited. `hub-menu.json` is not edited.
- Every value from the database or the user goes through `esc()`. No `confirm()` / `alert()` / `prompt()`; use `UI.confirm` / `UI.dialog`. No new timer; hook into the existing 60 s refresh.
- Students (role parent) never see results, levels, other students' reports or teacher names beyond the answer text.
- A report marked anonymous never sends `by_user`, name or class to any teacher-facing RPC. `by_user` is never returned to the page at all.
- Score = round(100 × passed / answered). Level: `excellent` ≥ 90, `good` 75–89, `improve` < 75.
- Student reports: at most 5 per student per Bangkok day. Uploads: at most 10 files per student per day. JPEG ≤ 5 MB. Photos are shrunk to 1280 px, quality 0.82.
- Bump the 23 `?v=` stamps in index.html on every js/css change. Run `node tools/mklucide.js` and update its SRI after adding a lucide icon name.
- The migration is NOT installed until the owner approves the SQL. Task 1 ends at that stop.

## Review Focus

1. **Anonymous report leaking identity.** An anonymous report seen through `nt_reports_list`, `nt_shop` or `nt_summary` must have no name, class or user id. Even a non-anonymous one never returns `by_user`. → test in Task 1.
2. **A student calling a teacher RPC.** A parent-role account calling `nt_board`, `nt_check_save` or `nt_reports_list` must be refused (42501). A staff member not on the team must be refused too. → Task 1.
3. **Forged score.** `nt_check_save` with `score: 100` in the payload while items fail must store the computed score. Answers naming an inactive or unknown item must be refused. → Task 1.
4. **Photo from someone else / wrong folder.** A failed item whose photo is not in `<check id>/` and uploaded by the caller must be refused. The same applies to a report photo not in `<report id>/` by the student. → Task 1.
5. **QR link while signed out, or signed in as staff.** `#/nt/send?shop=<id>` opened signed out shows the student tab and returns to that shop's form after sign-in. A staff member opening it sees the staff pages, not an error. → Task 5.

---

### Task 1: Database migration `nt_core` (+ rollback + rolled-back test) — stops for owner approval

**Files:**
- Create: `db/migrations/20261227400000_nt_core.sql`
- Create: `db/migrations/20261227400000_nt_core.rollback.sql`
- Create: `db/tests/nt_core_test.sql` (one `begin; … raise exception 'RESULT …'` script)

**Interfaces — Produces** (all `public`, authenticated only; payloads and returns are jsonb):

| RPC | Who | Returns / does |
|---|---|---|
| `nt_me()` | any signed-in user | `{on bool, admin bool, role 'head'\|'inspector'\|null, student bool, open_reports int, unchecked int}` |
| `nt_board(p_week date)` | team or admin | `[{id, name, kind, zone, last:{id, at, score, level, by_name, fails:[item text]} \| null, open_reports int}]`, sorted by sort, name |
| `nt_check_save(p jsonb)` | team or admin | `p = {id uuid, shop_id, answers:[{item, ok bool, note, photo}], note}` → `{id, score, level}`. Inserts, or updates its own check within 24 h. `week` = Monday in Bangkok. |
| `nt_shop(p_id uuid)` | team or admin | `{shop, checks:[…last 26], reports:[…last 50, identity rules applied]}` |
| `nt_reports_list(p_status text)` | team or admin | `[{id, shop_id, shop, kind, detail, photo, status, answer, answer_name, created_at, reporter:{name, grade, room} \| null}]` |
| `nt_report_answer(p_id, p_status, p_answer)` | team or admin | status `checking` \| `done`, answer ≤ 1000 → push to the student |
| `nt_summary(p_from date, p_to date)` | team or admin | `{shops:[{id, name, checks, avg, improve}], items:[{id, text, fails}], reports:{by_kind, by_status}}` |
| `nt_shop_save(p)` / `nt_item_save(p)` | head or admin | upsert; `active` false instead of delete |
| `nt_team_set(p_user, p_role)` | admin sets head; head sets inspector; role null = remove | |
| `nt_report_send(p)` | student (role parent, linked child) while the switch is on | `p = {id uuid, shop_id, kind, detail, photo, anonymous}` → `{id}`; 5 a day |
| `nt_shops_public()` | student, switch on | `[{id, name, kind}]` (active only) |
| `nt_my_reports()` | student | own reports, 120 days: `{id, shop, kind, detail, status, answer, answer_at, created_at}` |

- Helpers (`private`, definer): `nt_on()`, `nt_team_role()` → text, `nt_staff()` (team or `repair_has('admin')`), `nt_student()` (role parent with a parent_links child), `nt_level(int)`.
- Bucket `nt-files` (private, `image/jpeg`, 5 MB). Storage policies call `private.nt_upload_ok(name)` / `private.nt_read_ok(name)`. Both are one-row lookups by primary key on the folder uuid, never a per-row scan.
- Push via `private.push_notify(users uuid[], title, body, url, tag)`:
  - `nt-report` → team on a new report;
  - `nt-answer` → the student on an answer;
  - `nt-improve` → heads when a check is level improve.
  - Texts carry no student name.
- Seed data:
  - the 20 checklist items from the spec, with `grp` 1–5;
  - no shops (the head enters the 25 names).
- Audit: `tk_audit` / `tk_admin_audit` get 'nutrition' added to their service lists via checked replace (as fs_core did for fives).

- [ ] **Step 1: Write the test script first.** Create `db/tests/nt_core_test.sql`:
  - make test accounts inside the transaction: admin, head, inspector, plain teacher, two students with parent_links;
  - turn the switch on, then run assertions that collect `PASS`/`FAIL` lines;
  - end with `raise exception 'RESULT %', …`.

  Assertions (names = the checks):
  - `anon has no execute on nt_*`;
  - `teacher refused nt_board`;
  - `student refused nt_board / nt_check_save / nt_reports_list`;
  - `inspector saves check → score computed`: 18 ok + 2 fail with photos → 90 / excellent even if the payload says `score: 10`;
  - `fail without photo refused`;
  - `photo of another check refused`;
  - `unknown item refused`;
  - `edit own check within 24h ok, other inspector refused`;
  - `student sends report, anonymous → nt_reports_list reporter null, no by_user key anywhere`;
  - `non-anonymous → reporter has name/grade/room, no by_user key`;
  - `6th report same day refused`;
  - `student nt_shops_public has no score/level keys`;
  - `switch off → nt_report_send refused, nt_board refused for non-admin`;
  - `head adds inspector ok, inspector adds inspector refused`;
  - `answer → notices row for the student with tag nt-answer`;
  - `every nt_ table: RLS on, no anon/authenticated grants, zz_readonly_guard present`;
  - `every nt_ function: definer, search_path '', no anon`.

- [ ] **Step 2: Run the test before the migration exists.**
  - Run: `execute_sql` with the file content.
  - Expected: error mentioning that `nt_me` / `private.tk_switch.nutrition` does not exist (RED).
- [ ] **Step 3: Write `nt_core.sql`** with the tables, helpers, RPCs, bucket, policies, seed and switch patches above. Write `nt_core.rollback.sql` with `drop function … ; drop table …; delete from storage.buckets where id='nt-files'`, the reverse checked replaces, and `alter table private.tk_switch drop column nutrition`.
- [ ] **Step 4: Dry run: migration + test in ONE rolled-back transaction.**
  - Run: `execute_sql` with `begin;` + migration body + test body (the test ends with `raise exception`, so everything rolls back).
  - Expected: `RESULT … FAIL 0`.
  - Then run `select column_name from information_schema.columns where table_name='tk_switch' and column_name='nutrition'`. Expected: 0 rows (nothing kept).
- [ ] **Step 5: Commit the three files** (not installed):
  ```bash
  git add -- db/migrations/20261227400000_nt_core.sql db/migrations/20261227400000_nt_core.rollback.sql db/tests/nt_core_test.sql
  git commit -m "nutrition: nt_core migration + rollback + rolled-back test (not installed)"
  ```
- [ ] **Step 6: STOP — send the SQL to the owner for approval.** Explain:
  - what it creates;
  - that the switch stays off;
  - the dry-run result.

  After approval:
  1. `apply_migration` (if declined, the owner runs it in the SQL Editor);
  2. re-run the test script → `FAIL 0`;
  3. `get_advisors` security = only accepted kinds.

### Task 2: Switch, menu group and lazy loader in the TK ONE shell

**Files:**
- Modify: `js/repair.js` (groups(), home app icons, admin switch list, TKS / LOG_SVC maps, route dispatch, notice tags)
- Create: `js/nutrition.js` (skeleton: `window.Nutrition = { menu, route, refresh }`)
- Create: `css/nutrition.css`
- Test: harness `dbg.js` ACT `r70a`

**Interfaces:**
- Consumes: `tk_status().nutrition` (Task 1), `nt_me()`
- Produces:
  - `Nutrition.menu()` → `[[href, icon, label], …]` based on nt_me (team: `nt`, `nt/check`, `nt/reports`, `nt/report`, head + admin also `nt/settings`; student: `nt/send`);
  - `Nutrition.route(sub, q)` → Promise of page render;
  - `Nutrition.refresh()`;
  - `ntOn()` in repair.js = `Store.tk && Store.tk.nutrition !== undefined && !hid('nutrition')` (mirror of `fivesOn`).

- [ ] **Step 1: Write ACT `r70a`.** Use fake `tk_status` with `nutrition: true` and fake `nt_me` = inspector. Assertions:
  - the side menu has a group "งานโภชนาการและอนามัย" (icon utensils);
  - the home page has the app icon "ตรวจร้านอาหาร";
  - opening `#/nt` loads `js/nutrition.js` once;
  - the admin switch page lists "งานโภชนาการและอนามัย";
  - with `nutrition: undefined` none of these show.
- [ ] **Step 2: Run the Edge headless harness** at 1280 (`$S/harn/wrap.html?w=1280&h=800&do=r70a`, output in `<pre id="o">`).
  - Expected: FAIL (no group).
- [ ] **Step 3: Implement.** Copy the `fivesJob` / `fivesPage` loader as `ntJob` / `ntPage` (route regex `^nt(\/|$|\?)`). Notice tags get `tag.like.nt%`; `TKS.nutrition = ['งานโภชนาการและอนามัย', 'utensils']`. Skeleton route renders "กำลังโหลด…" then a placeholder card.
- [ ] **Step 4: Run** r70a at 375 / 768 / 1280.
  - Expected: PASS; the page is not wider than the screen.
- [ ] **Step 5: Commit** `nutrition: switch, menu group and lazy loader`.

### Task 3: Staff pages — overview and check form

**Files:**
- Modify: `js/nutrition.js`, `css/nutrition.css`
- Test: ACT `r70b`

**Interfaces:**
- Consumes: `nt_board`, `nt_check_save`, `nt_me`, `UI.shrinkImage`, `UI.picImg`, `UI.hydratePhotos`, the storage bucket `nt-files`
- Produces: routes `#/nt` (overview) and `#/nt/check?shop=<id>`

- [ ] **Step 1: Write ACT `r70b`** with fake `nt_board` (3 shops: one excellent, one improve with 2 fails, one unchecked). Assertions:
  - summary cards read "ตรวจแล้ว 2/3", "ต้องปรับปรุง 1";
  - the unchecked card has the badge "ยังไม่ตรวจสัปดาห์นี้";
  - a shop name containing `<b>` shows as text;
  - the check form for shop 2 has 20 items in 5 groups with pass / fail buttons ≥ 44 px at 375;
  - marking one item fail and saving without a photo shows the error and sends no RPC;
  - with a photo stubbed, the send is `nt_check_save` with `answers` length 20 and no `score` key;
  - the live score reads "95%".
- [ ] **Step 2: Run** r70b. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Overview: cards (svc-st style) → week picker → shop grid `.nt-shop` (colour by level).
  - Check form:
    - photos go to `nt-files/<check id>/<item>-<ts>.jpg`, with the check id = `crypto.randomUUID()` made when the form opens;
    - after saving: a toast plus a redraw of the board.
- [ ] **Step 4: Run** r70b at 375 / 768 / 1280. Expected: PASS, no overflow, nothing under the bottom nav.
- [ ] **Step 5: Commit** `nutrition: overview and weekly check form`.

### Task 4: Shop history, student reports (staff), reports, settings + QR print

**Files:**
- Modify: `js/nutrition.js`, `css/nutrition.css`
- Test: ACT `r70c`

**Interfaces:**
- Consumes: `nt_shop`, `nt_reports_list`, `nt_report_answer`, `nt_summary`, `nt_shop_save`, `nt_item_save`, `nt_team_set`, `Apps.printHtml`-style print used by fives (`printHtml`), and `loadQr` copied from js/sec.js (same URL + SRI)
- Produces: routes `#/nt/shop/<id>`, `#/nt/reports?tab=new|checking|done`, `#/nt/report?from=&to=`, `#/nt/settings?tab=shops|items|team`

- [ ] **Step 1: Write ACT `r70c`.** Assertions:
  - an anonymous report row shows "ไม่ระบุชื่อ", a named one shows name + class;
  - answering sends `nt_report_answer` and moves the row to the next tab;
  - the report page prints a table of shops with average score and a "ข้อที่ไม่ผ่านบ่อย" list;
  - the settings shop list has a "พิมพ์ QR" button whose sheet contains an SVG per active shop and the link text `#/nt/send?shop=<id>`;
  - an inspector (not head) sees no settings menu item.
- [ ] **Step 2: Run** r70c. Expected: FAIL.
- [ ] **Step 3: Implement** the four pages. Answer / status changes go through `UI.dialog`. Settings saves go through UI.dialog forms. Delete = `active: false` after `UI.confirm`.
- [ ] **Step 4: Run** r70c at 375 / 768 / 1280. Expected: PASS, no overflow.
- [ ] **Step 5: Commit** `nutrition: shop history, student reports, reports, settings and QR sheet`.

### Task 5: Student path — sign-in tab, student boot, report form, bell

**Files:**
- Modify: `js/repair.js` (signInScreen: tabs บุคลากร / นักเรียน; boot: `Store.student` = parent AND (fives on OR nutrition on); student nav built from both modules' menus; remember the `#/nt/send?shop=` address before sign-in)
- Modify: `js/nutrition.js` (route `nt/send`, student bell items)
- Test: ACT `r70d`

**Interfaces:**
- Consumes:
  - `parent-activate` edge function (`POST {studentId, cid}` → `{token}`), then `sb.auth.verifyOtp({ token_hash, type: 'email' })`;
  - `nt_shops_public`, `nt_report_send`, `nt_my_reports`;
  - `UI.numAttrs('sid')` / `UI.numAttrs('cid')` (check they exist in TK's ui.js; if not, copy the NUM rules for sid / cid from Student Life's ui.js).
- Produces:
  - `studentSignIn(studentId, cid)` in repair.js: up to 5 tries with random 2–8 s waits on network / 5xx / 408 / verifyOtp failure; no retry on 4xx; same `setRemember(true)`;
  - route `#/nt/send?shop=<id>`.

- [ ] **Step 1: Write ACT `r70d`.** Assertions:
  - opening `#/nt/send?shop=S2` signed out shows the sign-in page with the นักเรียน tab active, 5-digit and 13-character fields;
  - a fake `parent-activate` 401 shows "รหัสนักเรียนหรือเลขบัตรไม่ถูกต้อง" with no retry, while a 503 then 200 succeeds after one retry (wait stubbed);
  - after sign-in as a parent with `nutrition: true, fives: false`, the nav holds only "แจ้งปัญหาร้านอาหาร" and the form has shop S2 pre-selected;
  - sending with "ไม่ระบุชื่อ" ticked → `nt_report_send` payload has `anonymous: true`;
  - the "เรื่องที่ฉันแจ้ง" list shows the answer text escaped;
  - the student page never calls `nt_board`;
  - with both switches off → "ยังไม่เปิดให้นักเรียนใช้งาน";
  - a staff account opening `#/nt/send` lands on `#/nt`.
- [ ] **Step 2: Run** r70d. Expected: FAIL.
- [ ] **Step 3: Implement.** The 5ส. student behaviour stays the same when only fives is on (r66 / the existing 5S student ACT must still pass).
- [ ] **Step 4: Run** r70d plus the existing 5S student ACT at 375 / 768 / 1280. Expected: PASS, both.
- [ ] **Step 5: Commit** `nutrition: student tab on the sign-in page, QR report form, my reports`.

### Task 6: Release

**Files:**
- Modify: `index.html` (23 `?v=` stamps → next letter), `tools` lucide subset if new icons (utensils, qr-code, store), `CLAUDE.md` (new Round), THK-Repair copies

- [ ] **Step 1: Checks.**
  - Run `node --check js/nutrition.js js/repair.js`.
  - Run every ACT r66–r70d at 375 / 768 / 1280.
  - Grep the new files for `innerHTML` with unescaped values and for `confirm(` / `alert(` / `prompt(`.
  - Expected: all pass, grep finds none.
- [ ] **Step 2: Fetch and push.**
  1. `git fetch`; rebase on origin/main (the other session pushes saraban work).
  2. Bump the stamps after the rebase.
  3. Commit.
  4. Run the owner-granted push command.
  5. Wait about 1 minute and check the live index.html stamp.
- [ ] **Step 3: Handoff copy.** Copy changed files to `f:/thk one service/THK-Repair`, plus the CLAUDE.md Round:
  - tables / RPCs / bucket;
  - the student tab decision (owner 27 Dec, replaces the 8 Dec "no student tab" rule);
  - switch still off;
  - what was not tried (real student account, real phone camera, real push).
