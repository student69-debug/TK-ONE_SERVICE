/* กิจกรรม 5ส. (owner, 20 Dec 2026): daily cleanliness check of rooms (buildings) and areas (grades). Loaded by js/repair.js only when a #/5s page opens.
   Every right is decided in the database (fs_* functions): hiding a button here is only for looks. Everything from the database or a file goes through esc(). */
(function () {
  'use strict';
  const { Store, setPage, render } = window.TK;
  const sb = Store.sb, { esc, icon } = UI;
  const BUCKET = 'fives-files', SL = 'https://student69-debug.github.io/Student-Affairs---Thk/';
  const ISS = { dirty: ['ไม่สะอาด', 'trash-2'], light: ['ไม่ปิดไฟ', 'lightbulb'], fan: ['ไม่ปิดพัดลม', 'fan'], ac: ['ไม่ปิดแอร์', 'air-vent'], tv: ['ไม่ปิดทีวี', 'tv'] };
  const KIND = { room: 'ห้องเรียน', area: 'เขตพื้นที่' };
  const STAT = { pending: ['รอยืนยัน', 'b-warning'], returned: ['ส่งกลับแก้ไข', 'b-danger'], confirmed: ['ยืนยันแล้ว', 'b-success'], cancelled: ['ยกเลิก', 'b-neutral'] };
  const DOW = ['', 'จันทร์', 'อังคาร', 'พุธ', 'พฤหัสบดี', 'ศุกร์'];
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];

  /* ---- data ---- */
  async function rpc(name, args) {
    const { data, error } = await sb.rpc(name, args);
    if (error) { const e = new Error(/Failed to fetch|NetworkError/i.test(error.message || '') ? 'อินเทอร์เน็ตขาดหาย กรุณาลองใหม่' : error.message || 'ทำรายการไม่สำเร็จ'); e.code = error.code; throw e; }
    return data;
  }
  let M = null, mAt = 0, todo = null;
  async function load(fresh) {
    if (!fresh && M && Date.now() - mAt < 60000) return;
    M = await rpc('fs_me'); mAt = Date.now();
    todo = M.on && (M.roles.length || M.admin) ? await rpc('fs_todo').catch(() => null) : null;
  }
  const allGroups = () => (M.groups || []);
  // the groups a person may work in: inspector = also every group they head
  const myGroups = (head) => (M.admin ? allGroups() : allGroups().filter((g) => M.roles.some((r) => r.kind === g.kind && r.grp === g.grp && (r.role === 'head' || !head))));
  const isHead = (kind, grp) => M.admin || M.roles.some((r) => r.role === 'head' && r.kind === kind && r.grp === grp);
  const sees = () => M.staff || M.admin || M.settings.students_view || M.roles.length > 0;
  // item 5 (owner, 25 Dec 2026): every person sees which 5S role they have this term (the database decides what each may do)
  const myRoleText = () => {
    const l = [];
    if (M.admin) l.push('ผู้ดูแล 5ส. (ตั้งค่า ทีมงาน ยืนยันผล รายงานทั้งหมด)');
    const by = (role, kind) => M.roles.filter((r) => r.role === role && r.kind === kind).map((r) => r.grp);
    const hd = by('head', 'room'), ir = by('inspector', 'room'), ia = by('inspector', 'area');
    if (hd.length) l.push(`หัวหน้า${hd.join(', ')} (ตรวจห้องเรียนหลังเลิกเรียน)`);
    if (ir.length) l.push(`ผู้ตรวจห้องเรียน ${ir.join(', ')}`);
    if (ia.length) l.push(`${M.staff ? 'ผู้ตรวจ' : 'นักเรียนทีมงาน ตรวจ'}เขตพื้นที่ ${ia.join(', ')}`);
    if (M.executive) l.push('ผู้บริหาร (ดูรายงาน)');
    if (!l.length) l.push(M.staff ? 'ครู · ดูผลการตรวจและสรุปของฉัน (ครูเจ้าของห้อง / คาบสุดท้าย / ที่ปรึกษา)' : 'ดูผลการตรวจ');
    return l.join(' · ');
  };

  /* ---- words ---- */
  const at = (d) => new Date(d + 'T05:00:00Z');   // noon in Bangkok
  const fmt = (d, o) => new Intl.DateTimeFormat('th-TH', { timeZone: 'Asia/Bangkok', ...o }).format(at(d));
  const day = (d) => fmt(d, { weekday: 'short', day: 'numeric', month: 'short', year: '2-digit' });
  const isDay = (v) => /^\d{4}-\d{2}-\d{2}$/.test(v || '') && !isNaN(at(v));
  const weekend = (d) => [0, 6].includes(at(d).getUTCDay());
  const thaiNum = (v) => String(v).replace(/\d/g, (c) => '๐๑๒๓๔๕๖๗๘๙'[c]);
  const place = (x) => (x.kind === 'area' ? `เขต ${x.code}` : `ห้อง ${x.code}`);
  const natural = new Intl.Collator('th', { numeric: true });
  const byCode = (a, b) => natural.compare(a.grp || '', b.grp || '') || natural.compare(a.code, b.code);
  const badges = (list) => (list.length ? list.map((i) => `<span class="badge b-danger">${icon((ISS[i] || [i, 'circle'])[1], 'i16')}${esc((ISS[i] || [i])[0])}</span>`).join('') : '<span class="badge b-success">เรียบร้อย</span>');
  const names = (l) => (l && l.length ? esc(l.join(', ')) : '<span class="muted">ไม่มีข้อมูล</span>');
  const who = (x) => `<dl class="fs-who"><div><dt>${x.kind === 'area' ? 'ครูที่ปรึกษา' : 'ครูเจ้าของห้อง'}</dt><dd>${names(x.keepers)}</dd></div>${x.kind === 'room' ? `<div><dt>ครูคาบสุดท้าย</dt><dd>${names(x.last)}</dd></div>` : ''}</dl>`;
  const pics = (x) => (x.photo_wide || x.photo_close ? `<div class="fs-pics">${[['photo_wide', 'มุมกว้าง'], ['photo_close', 'มุมแคบ']].filter(([k]) => x[k]).map(([k, l]) => `<button type="button" class="fs-pic" data-fs-pic="${esc(x[k])}" aria-label="ดูรูป${l} ${esc(place(x))}">${UI.picImg(BUCKET, x[k], 'alt="" loading="lazy"')}<span>${l}</span></button>`).join('')}</div>` : '');
  const head = (title, sub, acts = '') => `<div class="svc-dh"><div><h2>${esc(title)}</h2><p class="muted">${sub}</p></div>${acts ? `<div class="actions">${acts}</div>` : ''}</div>`;
  const boxed = (html) => `<div class="card"><div class="card-body">${html}</div></div>`;
  const note = (t, ic = 'info', cls = 'info') => `<div class="notice ${cls}">${icon(ic, 'i16')}<span>${t}</span></div>`;
  const termName = (t) => `เทอม ${t.term}/${t.year}`;
  const opt = (v, l, cur) => `<option value="${esc(v)}" ${String(v) === String(cur) ? 'selected' : ''}>${esc(l)}</option>`;
  const hashOf = (p, o = {}) => { const q = new URLSearchParams(); Object.entries(o).forEach(([k, v]) => { if (v) q.set(k, v); }); const s = q.toString(); return '#/' + p + (s ? '?' + s : ''); };
  const go = (p, o) => { const h = hashOf(p, o); if (location.hash === h) render(); else location.hash = h; };
  const fail = (e) => UI.toast(e.message || 'ทำรายการไม่สำเร็จ', 'error');
  const grpOpts = (list, cur) => ['room', 'area'].map((k) => { const l = list.filter((g) => g.kind === k).sort((a, b) => natural.compare(a.grp, b.grp)); return l.length ? `<optgroup label="${KIND[k]}">${l.map((g) => opt(k + '|' + g.grp, g.grp, cur)).join('')}</optgroup>` : ''; }).join('');

  document.addEventListener('click', (e) => {
    const b = e.target.closest && e.target.closest('[data-fs-pic]');
    if (!b || b.closest('.dialog')) return;
    const d = UI.dialog({ title: 'รูปการตรวจ', footer: '<button type="button" class="btn ghost" data-close>ปิด</button>', body: `<div class="fs-big">${UI.picImg(BUCKET, b.dataset.fsPic, 'alt="รูปการตรวจ"')}</div>` });
    UI.hydratePhotos(d.form);
  });

  /* ---- photos ---- */
  async function upload(placeId, dayStr, which, blob) {
    const path = `${placeId}/${dayStr.replace(/-/g, '')}-${which}-${Date.now()}.jpg`;
    const { error } = await sb.storage.from(BUCKET).upload(path, blob, { contentType: 'image/jpeg', upsert: false });
    if (error) throw new Error('อัปโหลดรูปไม่สำเร็จ: ' + error.message);
    return path;
  }
  // two camera inputs; get() = { wide, close }, each null | stored path (string) | Blob
  const photoFields = (x) => `<div class="fs-cams" data-cams>${[['wide', 'รูปมุมกว้าง', 'ถ่ายให้เห็นทั้งห้อง / ทั้งบริเวณ'], ['close', 'รูปมุมแคบ', 'ถ่ายจุดที่พบปัญหาใกล้ ๆ (ขยะ ไฟ พัดลม แอร์ ทีวีที่เปิดค้าง)']].map(([k, l, h]) => `<label class="fs-cam"><span class="fs-cam-v" data-v="${k}">${x[k] && typeof x[k] === 'string' ? UI.picImg(BUCKET, x[k], 'alt=""') : icon('camera')}</span><b>${l} <span class="req">*</span></b><small class="muted">${h}</small><input type="file" accept="image/*" capture="environment" data-cam="${k}"></label>`).join('')}
    <p class="muted small fs-cams-n">${icon('user-x', 'i16')} ถ่ายเฉพาะสถานที่ ไม่ให้ติดหน้านักเรียน</p></div>`;
  function bindPhotos(root, start) {
    const val = { wide: start.wide || null, close: start.close || null }; let busy = 0;
    const show = (k) => { const v = val[k]; if (v instanceof Blob) { const im = new Image(); im.alt = ''; im.onload = () => URL.revokeObjectURL(im.src); im.src = URL.createObjectURL(v); $(`[data-v="${k}"]`, root).replaceChildren(im); } };
    ['wide', 'close'].forEach(show);
    $$('[data-cam]', root).forEach((i) => i.addEventListener('change', async () => {
      const f = i.files[0]; if (!f) return;
      busy++;
      try { val[i.dataset.cam] = await UI.shrinkImage(f, 1280, 0.8); show(i.dataset.cam); } catch (e) { UI.toast('เปิดรูปนี้ไม่ได้ กรุณาถ่ายใหม่', 'error'); }
      busy--; i.value = '';
    }));
    UI.hydratePhotos(root);
    return { val, busy: () => busy > 0 };
  }
  const issueChips = (kind, cur) => `<div class="fs-iss" role="group" aria-label="สิ่งที่พบ">${(kind === 'area' ? ['dirty'] : Object.keys(ISS)).map((k) => `<label class="fs-is"><input type="checkbox" name="iss" value="${k}" ${cur.includes(k) ? 'checked' : ''}><span>${icon(ISS[k][1])}${ISS[k][0]}</span></label>`).join('')}</div>`;
  const picked = (form) => $$('[name=iss]:checked', form).map((c) => c.value);

  /* ---- 1. results (everybody signed in) ---- */
  async function results(q) {
    const here = location.hash, T = 'ผลการตรวจ 5ส.';
    const [k, g] = (q.get('g') || '').split('|'), from = isDay(q.get('from')) ? q.get('from') : '', to = isDay(q.get('to')) ? q.get('to') : '', off = Math.max(0, parseInt(q.get('o'), 10) || 0), qs = (q.get('q') || '').slice(0, 60);
    const t = M.term, sub = t ? `${termName(t)} · แสดงเฉพาะห้องและเขตที่พบปัญหาและยืนยันแล้ว<br><span class="small">${icon('badge-check', 'i16')} สิทธิ์ของคุณ: ${esc(myRoleText())}</span>` : 'ยังไม่มีเทอมที่เปิดใช้งาน';
    const acts = (myGroups().length && t ? `<a class="btn primary" href="#/5s/check">${icon('clipboard-check')}ตรวจ</a>` : '') + (M.staff ? `<a class="btn secondary" href="#/5s/me">${icon('user-round')}สรุปของฉัน</a>` : '');
    const wait = todo ? `${todo.pending ? `<a class="fs-todo" href="#/5s/confirm">${icon('clipboard-check')}<span><b>มี ${todo.pending} รายการรอคุณยืนยัน</b><small>กดเพื่อตรวจและยืนยัน</small></span>${icon('chevron-right', 'i16')}</a>` : ''}${todo.returned.map((x) => `<a class="fs-todo bad" href="${esc(hashOf('5s/check', { g: x.kind + '|' + x.grp, d: x.day }))}">${icon('undo-2')}<span><b>${esc(place(x))} ส่งกลับให้แก้ไข (${esc(day(x.day))})</b><small>${esc(x.reason || '')}</small></span>${icon('chevron-right', 'i16')}</a>`).join('')}` : '';
    const top = head(T, sub, acts) + wait;
    if (!t) return setPage(T, top + boxed(UI.empty(M.admin ? 'ไปที่ตั้งค่า 5ส. เพื่อสร้างและเปิดเทอม' : 'ผู้ดูแล 5ส. ยังไม่ได้เปิดเทอม', 'calendar-x')));
    if (!sees()) return setPage(T, top + boxed(UI.empty('ขณะนี้ยังไม่เปิดให้นักเรียนดูผล · ถ้าครูเพิ่มคุณเป็นทีมงาน 5ส. เมนูตรวจจะขึ้นเองภายใน 1 นาที และมีแจ้งเตือน', 'lock')));
    const filter = `<form class="fs-filter card" id="fs-f"><label class="field"><span class="label">เขตพื้นที่ / อาคารเรียน</span><select class="select" name="g"><option value="">ทั้งหมด</option>${opt('room|', 'ห้องเรียนทุกอาคาร', q.get('g') || '')}${opt('area|', 'เขตพื้นที่ทุกระดับ', q.get('g') || '')}${grpOpts(allGroups(), q.get('g') || '')}</select></label>
      <label class="field"><span class="label">ค้นหา</span><input class="input" type="search" name="q" maxlength="60" value="${esc(qs)}" placeholder="เลขห้อง ห้องเรียน หรือชื่อครู"></label>
      <label class="field"><span class="label">ตั้งแต่วันที่</span><input class="input" type="date" name="from" value="${esc(from)}"></label><label class="field"><span class="label">ถึงวันที่</span><input class="input" type="date" name="to" value="${esc(to)}"></label>
      <button class="btn primary" type="submit">${icon('search', 'i16')}แสดง</button></form>`;
    const draw = (html) => { setPage(T, top + filter + html); $('#fs-f').addEventListener('submit', (e) => { e.preventDefault(); const v = Object.fromEntries(new FormData(e.target)); go('5s', v); }); $$('[data-fs-o]').forEach((b) => b.addEventListener('click', () => { go('5s', { g: q.get('g'), from, to, q: qs, o: b.dataset.fsO }); window.scrollTo(0, 0); })); };
    draw(boxed('<span class="muted">กำลังโหลด…</span>'));
    const d = await rpc('fs_feed', { p_kind: k || null, p_grp: g || null, p_from: from || null, p_to: to || null, p_offset: off, p_q: qs.trim() || null });
    if (location.hash !== here) return;
    draw((d.rows.length ? `<div class="fs-cards">${d.rows.map((x) => `<article class="card fs-res"><div class="fs-res-h"><div><b>${esc(place(x))}</b><small class="muted">${esc(x.kind === 'area' ? '' : x.grp + ' · ')}${esc(day(x.day))}</small></div><div class="fs-bs">${badges(x.issues)}</div></div>${pics(x)}${who(x)}</article>`).join('')}</div>` : boxed(UI.empty(qs ? 'ไม่พบผลที่ตรงกับคำค้น' : 'ไม่พบห้องหรือเขตที่มีปัญหาในช่วงนี้', 'sparkles')))
      + (d.total > 30 ? `<div class="pager"><span class="muted small">แสดง ${off + 1}–${Math.min(off + 30, d.total)} จาก ${d.total}</span><button type="button" class="btn secondary" data-fs-o="${Math.max(0, off - 30)}" ${off ? '' : 'disabled'}>‹ ก่อนหน้า</button><button type="button" class="btn secondary" data-fs-o="${off + 30}" ${off + 30 < d.total ? '' : 'disabled'}>ถัดไป ›</button></div>` : ''));
  }

  /* ---- 2. inspection. What is filled in stays in memory until the database has taken it (a lost connection loses nothing) ---- */
  const drafts = new Map();   // 'room|อาคาร 3|2026-12-21' → Map(place_id → { code, version, issues, note, wide, close, stale })
  let asked = false, sending = false;
  const unsent = () => [...drafts.entries()].filter(([, m]) => m.size);
  function left(path) {
    if (path === '5s/check') { asked = false; return; }
    const l = unsent(); if (!l.length || asked || sending) return;
    asked = true;
    const [kind, grp, d] = l[0][0].split('|'), n = l.reduce((a, [, m]) => a + m.size, 0);
    UI.confirm(`มีผลตรวจที่ยังไม่ได้ส่ง ${n} รายการ (${grp}) ถ้าปิดเว็บก่อนส่ง ข้อมูลและรูปจะหาย`, { title: 'ยังไม่ได้ส่งผลตรวจ', ok: 'กลับไปส่ง', cancel: 'ไว้ทีหลัง', tone: 'warn' })
      .then((y) => { if (y) go('5s/check', { g: kind + '|' + grp, d }); });
  }
  window.addEventListener('beforeunload', (e) => { if (unsent().length) { e.preventDefault(); e.returnValue = ''; } });

  async function check(q) {
    const T = 'ตรวจ 5ส.', here = location.hash, mine = myGroups();
    if (!M.term || !mine.length) return setPage(T, head(T, '') + boxed(UI.empty(M.term ? 'คุณยังไม่ได้รับมอบหมายให้ตรวจในเทอมนี้' : 'ยังไม่มีเทอมที่เปิดใช้งาน', 'lock')));
    let cur = q.get('g') || ''; if (!mine.some((x) => x.kind + '|' + x.grp === cur)) cur = mine.length === 1 ? mine[0].kind + '|' + mine[0].grp : '';
    const [kind, grp] = cur.split('|'), d = isDay(q.get('d')) ? q.get('d') : M.today, head1 = cur && isHead(kind, grp);
    const sel = `<div class="card fs-filter"><label class="field"><span class="label">อาคาร / ระดับชั้นที่ตรวจ</span><select class="select" id="fs-g"><option value="">— เลือก —</option>${grpOpts(mine, cur)}</select></label>
      <label class="field"><span class="label">วันที่ตรวจ</span><input class="input" type="date" id="fs-d" value="${esc(d)}" max="${esc(M.today)}" min="${esc(M.term.starts)}" ${head1 || d !== M.today ? '' : 'disabled'}></label></div>`;
    const top = head(T, `${termName(M.term)} · แตะห้องที่พบปัญหา แล้วกด "ที่เหลือเรียบร้อย" และส่งผล`);
    const draw = (html) => {
      setPage(T, top + sel + html);
      $('#fs-g').addEventListener('change', (e) => go('5s/check', { g: e.target.value, d: d === M.today ? '' : d }));
      $('#fs-d').addEventListener('change', (e) => { if (isDay(e.target.value)) go('5s/check', { g: cur, d: e.target.value === M.today ? '' : e.target.value }); });
    };
    if (!cur) return draw(boxed(UI.empty('เลือกอาคารหรือระดับชั้นก่อน', 'building-2')));
    if (weekend(d)) return draw(note('ตรวจเฉพาะวันจันทร์ถึงวันศุกร์ วันที่เลือกเป็นวันหยุดสุดสัปดาห์', 'calendar-x', 'warn'));
    if (!M.settings[kind === 'room' ? 'rooms' : 'areas']) return draw(note(`ขณะนี้ผู้ดูแล 5ส. ปิดรับรายงาน${KIND[kind]}`, 'circle-pause', 'warn'));
    draw(boxed('<span class="muted">กำลังโหลด…</span>'));
    let board = (await rpc('fs_board', { p_kind: kind, p_grp: grp, p_day: d })).sort(byCode);
    if (location.hash !== here) return;
    const key = cur + '|' + d; if (!drafts.has(key)) drafts.set(key, new Map());
    const D = drafts.get(key);
    const free = (p) => !p.report || p.report.status === 'returned' || (p.report.status === 'cancelled' && head1);
    const todayOk = (p) => head1 || d === M.today || (p.report && p.report.status === 'returned');
    const shown = () => {
      const st = (p) => { const x = D.get(p.place_id); if (x) return x.stale ? ['stale', 'ดูใหม่ก่อนส่ง', 'refresh-cw'] : x.issues.length ? ['bad', `พบ ${x.issues.length} ข้อ · ยังไม่ส่ง`, 'triangle-alert'] : ['ok', 'เรียบร้อย · ยังไม่ส่ง', 'check'];
        const r = p.report; return !r ? ['', 'ยังไม่ตรวจ', 'circle-dashed'] : [r.status, STAT[r.status][0] + (r.status === 'cancelled' ? '' : r.issues.length ? ` · พบ ${r.issues.length} ข้อ` : ' · เรียบร้อย'), { pending: 'clock', returned: 'undo-2', confirmed: 'circle-check', cancelled: 'ban' }[r.status]]; };
      const rest = board.filter((p) => !D.has(p.place_id) && !p.report && todayOk(p)).length;
      const ready = [...D.values()].filter((x) => !x.stale), badN = ready.filter((x) => x.issues.length).length, sent = board.filter((p) => p.report && !['returned', 'cancelled'].includes(p.report.status)).length;
      draw(`<div class="card"><div class="card-head"><h3>${icon(kind === 'room' ? 'building-2' : 'trees')} ${esc(grp)} <span class="muted small">${esc(day(d))}</span></h3><span class="muted small">ส่งแล้ว ${sent}/${board.length}</span></div><div class="card-body">
        ${board.length ? `<div class="fs-rooms">${board.map((p) => { const s = st(p); return `<button type="button" class="fs-room ${s[0]}" data-p="${esc(p.place_id)}"><b>${esc(p.code)}</b><small>${icon(s[2], 'i16')}${esc(s[1])}</small></button>`; }).join('')}</div>` : UI.empty('ยังไม่มีห้องในส่วนนี้', 'building-2')}</div></div>
        <div class="card fs-send"><div class="card-body"><div class="fs-sum" role="status"><b>พร้อมส่ง ${ready.length} รายการ</b><span class="muted">พบปัญหา ${badN} · เรียบร้อย ${ready.length - badN}${rest ? ` · ยังไม่ตรวจ ${rest}` : ''}</span></div>
          <div class="fs-acts"><button type="button" class="btn secondary" id="fs-rest" ${rest ? '' : 'disabled'}>${icon('check-check')}ที่เหลือเรียบร้อย${rest ? ` (${rest})` : ''}</button><button type="button" class="btn primary" id="fs-go" ${ready.length ? '' : 'disabled'}>${icon('send')}ส่งผล</button></div></div></div>
        ${note(head1 ? 'คุณเป็นหัวหน้าของส่วนนี้: ส่งแล้วยืนยันทันที และระบบแจ้งครูที่เกี่ยวข้องเมื่อพบปัญหา' : 'ส่งแล้วรอหัวหน้ายืนยันก่อน ระบบจึงแจ้งครู')}`);
      $$('[data-p]').forEach((b) => b.addEventListener('click', () => open(board.find((p) => p.place_id === b.dataset.p))));
      $('#fs-rest').addEventListener('click', () => { board.forEach((p) => { if (!D.has(p.place_id) && !p.report && todayOk(p)) D.set(p.place_id, { code: p.code, version: null, issues: [], note: '', wide: null, close: null }); }); shown(); });
      $('#fs-go').addEventListener('click', send);
    };
    function open(p) {
      const r = p.report;
      if (r && r.status === 'confirmed') { if (head1) return oneReport(r.id, render); return UI.toast(`${place({ kind, code: p.code })} ยืนยันแล้ว แก้ได้เฉพาะหัวหน้า`, 'info'); }
      if (r && r.status === 'cancelled' && !head1) return UI.toast('ผลของห้องนี้ถูกยกเลิกโดยหัวหน้า', 'info');
      if (!todayOk(p)) return UI.toast('ส่งผลย้อนหลังได้เฉพาะหัวหน้าหรือผู้ดูแล 5ส.', 'info');
      const was = D.get(p.place_id), x = was && !was.stale ? was : was && was.stale ? { ...was } : { issues: r && !['cancelled'].includes(r.status) ? r.issues : [], note: (r && r.note) || '', wide: r ? r.photo_wide : null, close: r ? r.photo_close : null };
      let cam; const dl = UI.dialog({ title: place({ kind, code: p.code }) + ' · ' + day(d), submitLabel: 'เก็บผลห้องนี้', submitClass: 'primary',
        body: `${r && r.reason ? note(`<b>${r.status === 'returned' ? 'หัวหน้าส่งกลับ' : 'ยกเลิก'}:</b> ${esc(r.reason)}`, 'undo-2', 'warn') : ''}${r && r.status === 'pending' ? note(`ส่งแล้วโดย ${esc(r.by_name || '-')} รอยืนยัน${r.mine ? '' : ' · ถ้าส่งใหม่จะแทนผลเดิม'}`, 'clock') : ''}${was && was.stale ? note(`มีคนส่งผลห้องนี้ระหว่างที่คุณตรวจ ผลล่าสุด: ${r ? esc(r.issues.map((i) => ISS[i][0]).join(', ') || 'เรียบร้อย') : '-'} · กดเก็บเพื่อใช้ผลของคุณแทน`, 'refresh-cw', 'warn') : ''}
          ${p.detail ? `<p class="muted">${esc(p.detail)}</p>` : ''}${who({ kind, keepers: p.keepers, last: p.last })}
          <div class="field full"><label>สิ่งที่พบ</label>${issueChips(kind, x.issues)}<span class="help">ไม่เลือกข้อใดเลย = สะอาด เรียบร้อย · พบปัญหาข้อใดต้องถ่ายรูป 2 รูป</span></div><div data-need hidden>${photoFields(x)}</div>
          <div class="field full"><label>หมายเหตุ (ไม่บังคับ)</label><textarea class="input" name="note" rows="2" maxlength="500">${esc(x.note || '')}</textarea></div>${was ? `<button type="button" class="btn ghost" data-drop>${icon('eraser', 'i16')}ล้างผลที่ยังไม่ส่งของห้องนี้</button>` : ''}`,
        onSubmit: (v, f) => {
          const iss = picked(f), dirty = iss.length > 0;   // 7.4: every issue needs the two photos
          if (cam.busy()) { UI.toast('กำลังเตรียมรูป รอสักครู่', 'info'); return false; }
          if (dirty && (!cam.val.wide || !cam.val.close)) { UI.toast('พบปัญหา: ต้องถ่ายทั้งรูปมุมกว้างและมุมแคบ', 'error'); return false; }
          D.set(p.place_id, { code: p.code, version: r ? r.version : null, issues: iss, note: v.note.trim(), wide: dirty ? cam.val.wide : null, close: dirty ? cam.val.close : null });
          UI.toast('เก็บไว้แล้ว กด "ส่งผล" เมื่อตรวจครบ', 'ok'); shown();
        } });
      cam = bindPhotos(dl.form, { wide: x.wide, close: x.close });
      const need = () => { $('[data-need]', dl.form).hidden = !picked(dl.form).length; }; need();
      dl.form.addEventListener('change', need);
      const drop = $('[data-drop]', dl.form); if (drop) drop.addEventListener('click', () => { D.delete(p.place_id); dl.close(); shown(); });
    }
    async function send() {
      if (sending) return;
      const list = [...D.entries()].filter(([, x]) => !x.stale), bad = list.filter(([, x]) => x.issues.length);
      if (!(await UI.confirm(`ส่งผล ${grp} วันที่ ${day(d)} จำนวน ${list.length} รายการ · พบปัญหา ${bad.length}${bad.length ? ' (' + bad.slice(0, 12).map(([, x]) => x.code).join(', ') + (bad.length > 12 ? ' …' : '') + ')' : ''}`, { title: 'ส่งผลการตรวจ', ok: 'ส่งผล' }))) return;
      const btn = $('#fs-go'), say = (t) => { const b = $('#fs-go'); if (b) b.textContent = t; };
      sending = true; if (btn) btn.disabled = true; const rb = $('#fs-rest'); if (rb) rb.disabled = true; $$('[data-p]').forEach((b) => { b.disabled = true; });
      try {
        const blobs = list.flatMap(([id, x]) => ['wide', 'close'].filter((k) => x[k] instanceof Blob).map((k) => [id, x, k])); let n = 0;
        // one at a time; a finished photo keeps its path, so sending again after a lost connection does not upload it twice
        for (const [id, x, k] of blobs) { say(`กำลังส่งรูป ${++n}/${blobs.length}`); x[k] = await upload(id, d, k, x[k]); }
        say('กำลังส่งผล…');
        const r = await rpc('fs_submit', { p: { kind, grp, day: d, items: list.map(([id, x]) => ({ place_id: id, version: x.version, issues: x.issues, note: x.note || null, photo_wide: x.wide, photo_close: x.close })) } });
        list.forEach(([id, x]) => { if (r.conflicts.includes(x.code)) x.stale = true; else D.delete(id); });
        sending = false; mAt = 0;
        UI.toast(`ส่งแล้ว ${r.saved} รายการ${r.status === 'pending' ? ' รอหัวหน้ายืนยัน' : ''}`, 'ok');
        if (r.locked.length) UI.toast(`ไม่ได้ส่ง ${r.locked.join(', ')} เพราะหัวหน้ายืนยันหรือยกเลิกไปแล้ว`, 'info');
        if (r.conflicts.length) UI.toast(`${r.conflicts.join(', ')} มีคนส่งก่อนแล้ว แตะเพื่อดูผลล่าสุดก่อนส่งทับ`, 'info');
      } catch (e) { sending = false; UI.toast(e.message + ' · ข้อมูลที่กรอกยังอยู่ กดส่งอีกครั้งได้', 'error'); }
      try { const b = await rpc('fs_board', { p_kind: kind, p_grp: grp, p_day: d }); board = b.sort(byCode); } catch (e) { /* the old board stays */ }
      if (location.hash === here) shown();
    }
    shown();
  }

  /* ---- 3. confirmation and correction (heads, 5S admins) ---- */
  const askReason = (title, label, run, danger) => UI.dialog({ title, submitLabel: label, submitClass: danger ? 'accent' : 'primary', cancelLabel: 'ปิด',
    body: '<div class="field full"><label>เหตุผล <span class="req">*</span></label><textarea class="input" name="r" rows="3" required minlength="3" maxlength="300"></textarea></div>', onSubmit: (v) => run(v.r.trim()) });
  async function review(ids, action, reason, after) {
    const r = await rpc('fs_review', { p_ids: ids, p_action: action, p_reason: reason || null });
    mAt = 0; UI.toast({ confirm: `ยืนยันแล้ว ${r.done} รายการ`, return: 'ส่งกลับให้แก้ไขแล้ว', cancel: 'ยกเลิกผลแล้ว' }[action] + (r.done < ids.length ? ` · อีก ${ids.length - r.done} รายการมีคนทำไปแล้ว` : ''), 'ok');
    after();
  }
  function editDialog(x, after) {
    let cam; const dl = UI.dialog({ title: 'แก้ไข ' + place(x) + ' · ' + day(x.day), submitLabel: 'บันทึกการแก้ไข', submitClass: 'primary',
      body: `<div class="field full"><label>สิ่งที่พบ</label>${issueChips(x.kind, x.issues)}<span class="help">ไม่เลือกข้อใดเลย = สะอาด เรียบร้อย · พบปัญหาข้อใดต้องถ่ายรูป 2 รูป</span></div><div data-need hidden>${photoFields({ wide: x.photo_wide, close: x.photo_close })}</div>
        ${x.kind === 'room' ? `<div class="field full"><label>ครูคาบสุดท้ายของวันนั้น</label><input class="input" name="last" maxlength="400" value="${esc(x.last.join(', '))}"><span class="help">ใช้เมื่อมีการแลกคาบ · หลายคนคั่นด้วยเครื่องหมาย ,</span></div>` : ''}
        <div class="field full"><label>หมายเหตุ</label><textarea class="input" name="note" rows="2" maxlength="500">${esc(x.note || '')}</textarea></div>
        <div class="field full"><label>เหตุผลที่แก้ <span class="req">*</span></label><textarea class="input" name="r" rows="2" required minlength="3" maxlength="300"></textarea></div>`,
      onSubmit: async (v, f) => {
        const iss = picked(f), dirty = iss.length > 0, ph = {};
        if (cam.busy()) { UI.toast('กำลังเตรียมรูป รอสักครู่', 'info'); return false; }
        if (dirty && (!cam.val.wide || !cam.val.close)) { UI.toast('พบปัญหา: ต้องมีทั้งรูปมุมกว้างและมุมแคบ', 'error'); return false; }
        for (const k of ['wide', 'close']) { if (cam.val[k] instanceof Blob) cam.val[k] = await upload(x.place_id, x.day, k, cam.val[k]); ph['photo_' + k] = dirty ? cam.val[k] : null; }
        await rpc('fs_edit', { p_id: x.id, p_version: x.version, p: { issues: iss, note: v.note.trim(), ...ph, ...(x.kind === 'room' ? { last: v.last.split(',').map((s) => s.trim()).filter(Boolean) } : {}) }, p_reason: v.r.trim() });
        UI.toast('บันทึกการแก้ไขแล้ว', 'ok'); after();
      } });
    cam = bindPhotos(dl.form, { wide: x.photo_wide, close: x.photo_close });
    const need = () => { $('[data-need]', dl.form).hidden = !picked(dl.form).length; }; need(); dl.form.addEventListener('change', need);
  }
  const LOGT = { send: 'ส่งผล', confirm: 'ยืนยัน', return: 'ส่งกลับ', cancel: 'ยกเลิก', edit: 'แก้ไข' };
  async function oneReport(id, after) {
    let x; try { x = await rpc('fs_one', { p_id: id }); } catch (e) { return fail(e); }
    const dl = UI.dialog({ title: place(x) + ' · ' + day(x.day), footer: `<button type="button" class="btn ghost" data-close>ปิด</button>${x.status !== 'cancelled' ? `<button type="button" class="btn accent" data-x="cancel">${icon('ban', 'i16')}ยกเลิกผลนี้</button><button type="button" class="btn primary" data-x="edit">${icon('pencil', 'i16')}แก้ไข</button>` : ''}`,
      body: `<div class="fs-bs"><span class="badge ${STAT[x.status][1]}">${STAT[x.status][0]}</span>${badges(x.issues)}</div><div class="fs-big2">${['photo_wide', 'photo_close'].filter((k) => x[k]).map((k) => UI.picImg(BUCKET, x[k], 'alt="รูปการตรวจ"')).join('')}</div>${who(x)}${x.note ? `<p>${esc(x.note)}</p>` : ''}
        <h4>ประวัติ</h4><ul class="fs-log">${x.log.map((l) => `<li><b>${esc(LOGT[l.act] || l.act)}</b> ${esc(l.by || '')} <span class="muted small">${esc(UI.fmtDate(l.at, true))}</span>${l.reason ? `<div>${esc(l.reason)}</div>` : ''}</li>`).join('')}</ul>` });
    UI.hydratePhotos(dl.form);
    dl.form.addEventListener('click', (e) => { const b = e.target.closest('[data-x]'); if (!b) return; if (b.dataset.x === 'edit') editDialog(x, after); else askReason('ยกเลิกผล ' + place(x), 'ยกเลิกผล', (r) => review([x.id], 'cancel', r, after), true); });
  }
  async function confirmPage() {
    const T = 'ยืนยันผลตรวจ', here = location.hash;
    if (!myGroups(true).length && !M.admin) return setPage(T, head(T, '') + boxed(UI.empty('หน้านี้สำหรับหัวหน้าและผู้ดูแล 5ส.', 'lock')));
    setPage(T, head(T, 'ผลที่ทีมงานส่งมา') + boxed('<span class="muted">กำลังโหลด…</span>'));
    const rows = await rpc('fs_pending'); if (location.hash !== here) return;
    const sets = new Map(); rows.sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : byCode(a, b))).forEach((x) => { const k = [x.day, x.kind, x.grp].join('|'); if (!sets.has(k)) sets.set(k, []); sets.get(k).push(x); });
    const again = () => { if (location.hash === here) render(); };
    setPage(T, head(T, rows.length ? `รอยืนยัน ${rows.length} รายการ · ระบบแจ้งครูหลังคุณยืนยันเท่านั้น` : 'ไม่มีรายการที่รอยืนยัน')
      + ([...sets.entries()].map(([k, l]) => { const bad = l.filter((x) => x.issues.length), ok = l.filter((x) => !x.issues.length), a = l[0];
        return `<div class="card"><div class="card-head fs-ch"><h3>${esc(a.grp)} <span class="muted small">${esc(day(a.day))}</span></h3><button type="button" class="btn primary" data-all="${esc(k)}">${icon('check-check')}ยืนยันทั้งหมด (${l.length})</button></div><div class="card-body">
          ${ok.length ? `<p class="fs-okline">${icon('circle-check', 'i16')}<span><b>เรียบร้อย ${ok.length}:</b> ${ok.map((x) => `<button type="button" class="fs-link" data-one="${esc(x.id)}">${esc(x.code)}</button>`).join(' ')}</span></p>` : ''}
          <div class="fs-cards">${bad.map((x) => `<article class="fs-res fs-in"><div class="fs-res-h"><div><b>${esc(place(x))}</b><small class="muted">ส่งโดย ${esc(x.by_name || '-')}</small></div><div class="fs-bs">${badges(x.issues)}</div></div>${pics(x)}${who(x)}${x.note ? `<p class="small">${esc(x.note)}</p>` : ''}
            <div class="fs-acts"><button type="button" class="btn secondary" data-ret="${esc(x.id)}">${icon('undo-2', 'i16')}ส่งกลับ</button><button type="button" class="btn secondary" data-ed="${esc(x.id)}">${icon('pencil', 'i16')}แก้ไข</button><button type="button" class="btn primary" data-ok="${esc(x.id)}">${icon('check', 'i16')}ยืนยัน</button></div></article>`).join('')}</div></div></div>`; }).join('') || boxed(UI.empty('ยืนยันครบแล้ว', 'circle-check'))));
    const by = (id) => rows.find((x) => x.id === id), run = async (b, f) => { b.disabled = true; try { await f(); } catch (e) { b.disabled = false; fail(e); } };
    $$('[data-all]').forEach((b) => b.addEventListener('click', async () => { const l = sets.get(b.dataset.all), bad = l.filter((x) => x.issues.length).length; if (await UI.confirm(`ยืนยัน ${l[0].grp} วันที่ ${day(l[0].day)} ทั้ง ${l.length} รายการ${bad ? ` และแจ้งครูของ ${bad} รายการที่พบปัญหา` : ''}`, { title: 'ยืนยันผลตรวจ', ok: 'ยืนยัน' })) run(b, () => review(l.map((x) => x.id), 'confirm', '', again)); }));
    $$('[data-ok]').forEach((b) => b.addEventListener('click', () => run(b, () => review([b.dataset.ok], 'confirm', '', again))));
    $$('[data-ret]').forEach((b) => b.addEventListener('click', () => askReason('ส่งกลับ ' + place(by(b.dataset.ret)), 'ส่งกลับ', (r) => review([b.dataset.ret], 'return', r, again))));
    $$('[data-ed]').forEach((b) => b.addEventListener('click', () => editDialog(by(b.dataset.ed), again)));
    $$('[data-one]').forEach((b) => b.addEventListener('click', () => oneReport(b.dataset.one, again)));
  }

  /* ---- 4. my own summary ---- */
  async function mePage(q) {
    const T = 'สรุป 5ส. ของฉัน', here = location.hash;
    if (!M.staff) return setPage(T, head(T, '') + boxed(UI.empty('หน้านี้สำหรับบุคลากร', 'lock')));
    setPage(T, head(T, '') + boxed('<span class="muted">กำลังโหลด…</span>'));
    const d = await rpc('fs_mine', { p_term: q.get('t') || null }); if (location.hash !== here) return;
    const RL = { keeper: ['ในฐานะเจ้าของห้อง', 'door-open', 'blue'], last: ['ในฐานะครูคาบสุดท้าย', 'clock', 'orange'], advisor: ['ในฐานะครูที่ปรึกษา (เขตพื้นที่)', 'trees', 'green'] };
    const cnt = (c) => Object.keys(ISS).filter((k) => c[k]).map((k) => `${ISS[k][0]} ${c[k]}`).join(' · ') || 'ไม่พบปัญหา';
    setPage(T, head(T, 'นับเฉพาะผลที่ยืนยันแล้ว · แยกตามหน้าที่ ไม่รวมยอดกัน', d.terms.length ? `<select class="select" id="fs-t" aria-label="เทอม">${d.terms.map((t) => opt(t.id, termName(t), d.term)).join('')}</select>` : '')
      + `<div class="svc-sts fs-sts">${Object.keys(RL).map((k) => `<div class="svc-st ${RL[k][2]}"><span class="svc-st-ic">${icon(RL[k][1])}</span><span><b>${RL[k][0]}</b><strong>${d[k].times}</strong><small>${esc(cnt(d[k]))}</small></span></div>`).join('')}</div>
      <div id="fs-mine"></div>`);
    let n = 30; const list = () => { const box = $('#fs-mine'); box.innerHTML = d.rows.length ? `<div class="fs-cards">${d.rows.slice(0, n).map((x) => `<article class="card fs-res"><div class="fs-res-h"><div><b>${esc(place(x))}</b><small class="muted">${esc(day(x.day))} · ${esc(RL[x.as_role][0])}</small></div><div class="fs-bs">${badges(x.issues)}</div></div>${pics(x)}</article>`).join('')}</div>${d.rows.length > n ? `<button type="button" class="btn secondary" id="fs-more">ดูเพิ่ม (เหลือ ${d.rows.length - n})</button>` : ''}` : boxed(UI.empty('ไม่พบปัญหาในเทอมนี้', 'sparkles'));
      UI.refreshIcons(); UI.hydratePhotos(box); const m = $('#fs-more'); if (m) m.addEventListener('click', () => { n += 30; list(); }); }; list();
    const s = $('#fs-t'); if (s) s.addEventListener('change', () => go('5s/me', { t: s.value }));
  }

  /* ---- 5. reports: table, A4 print, Excel ---- */
  const months = () => { const out = [], n = M.today.split('-').map(Number); for (let i = 0; i < 13; i++) { const d = new Date(Date.UTC(n[0], n[1] - 1 - i, 1)); out.push(d.toISOString().slice(0, 7)); } return out; };
  const monthTh = (m) => fmt(m + '-01', { month: 'long', year: 'numeric' }).replace('พ.ศ. ', '');
  const lastDay = (m) => { const [y, k] = m.split('-').map(Number); return new Date(Date.UTC(y, k, 0)).toISOString().slice(0, 10); };
  const ROLE = { keeper: 'เจ้าของห้อง', last: 'คาบสุดท้าย', advisor: 'ครูที่ปรึกษา' };
  const N = (v) => (v ? String(v) : '-');
  const INTRO = {
    room: 'ด้วยงานส่งเสริมกิจกรรม ๕ส ได้จัดครูประจำห้องเรียน เพื่อดำเนินกิจกรรมทำความสะอาดบริเวณอาคารเรียนของโรงเรียน และมีการตรวจความสะอาดบริเวณอาคารเรียนทุกวันจันทร์ถึงวันศุกร์ ในช่วงเวลา ๑๖.๓๐ น. เป็นต้นไป จึงขอเรียนแจ้งครูผู้ดูแลห้องเรียน ให้ทราบถึงผลการตรวจความสะอาดบริเวณอาคารเรียน เป็นดังนี้',
    area: 'ด้วยงานส่งเสริมกิจกรรม ๕ส ได้จัดกิจกรรมทำความสะอาดบริเวณเขตพื้นที่ของโรงเรียนในช่วงเวลา ๐๗.๓๐ – ๐๗.๕๐ น. และมีการตรวจความสะอาดบริเวณเขตพื้นที่ทุกวันจันทร์ถึงวันศุกร์ ในช่วงเวลา ๐๗.๔๕ – ๐๘.๐๐ น. จึงขอเรียนแจ้งครูที่ปรึกษาให้ทราบถึงผลการตรวจความสะอาดบริเวณเขตพื้นที่ เป็นดังนี้' };
  const iKeys = Object.keys(ISS);
  // [{ title, headers, rows, left: columns aligned left }] used by the screen, the print and the Excel file alike
  function tablesOf(type, kind, d) {
    const pl = (rows, withG) => ({ headers: [...(withG ? ['อาคาร / ระดับ'] : []), 'ห้อง / เขต', ...iKeys.map((k) => ISS[k][0]), 'ครูคาบสุดท้าย', 'ผู้รับผิดชอบ'], rows: [...rows].sort((a, b) => (a.kind === b.kind ? byCode(a, b) : a.kind === 'room' ? -1 : 1)).map((r) => [...(withG ? [r.grp] : []), r.code, ...iKeys.map((k) => r[k]), r.last, r.keepers]) });
    if (type === 'month') return kind === 'area'
      ? [{ title: '', headers: ['ระดับชั้น', 'ไม่สะอาด (จำนวนครั้ง)', 'ครูที่ปรึกษา'], rows: [...d.rows].sort(byCode).map((r) => [r.code, r.dirty, r.keepers]) }]
      : [{ title: '', ...pl(d.rows) }];
    const pe = (rows) => [...rows].sort((a, b) => natural.compare(a.name, b.name) || a.as_role.localeCompare(b.as_role));
    // 9.1–9.3 (owner, 25 Dec 2026): building heads who did not report, teachers by role, rooms / areas with their responsible teacher
    if (type === 'summary') return [
      { title: '9.1 หัวหน้าอาคาร: วันที่ไม่ได้รายงาน', note: 'นับเฉพาะวันจันทร์–ศุกร์ที่มีอาคารอื่นรายงาน (โรงเรียนเปิด) แต่อาคารนี้ไม่มีผลตรวจเลย',
        headers: ['อาคาร', 'หัวหน้าอาคาร', 'วันที่ต้องรายงาน', 'ไม่ได้รายงาน (ครั้ง)', 'วันที่ไม่ได้รายงาน'],
        rows: [...d.rows.heads].sort((a, b) => natural.compare(a.grp, b.grp)).map((r) => [r.grp, r.heads, r.open_days, r.missed, (r.days || []).map((x) => day(x))]) },
      { title: '9.2 ครูที่ถูกรายงาน แยกตามฐานะ', headers: ['ชื่อ', 'ในฐานะ', 'จำนวนครั้ง', ...iKeys.map((k) => ISS[k][0])], rows: pe(d.rows.people).map((r) => [r.name, ROLE[r.as_role], r.times, ...iKeys.map((k) => r[k])]) },
      { title: '9.3 ห้องเรียน / เขตพื้นที่ที่ถูกรายงาน', headers: ['ชนิด', 'อาคาร / ระดับ', 'ห้อง / เขต', 'จำนวนครั้ง', 'ครูที่ปรึกษา / ครูเจ้าของห้อง', 'ครูคาบสุดท้าย'],
        rows: [...d.rows.places].sort((a, b) => (a.kind === b.kind ? byCode(a, b) : a.kind === 'room' ? -1 : 1)).map((r) => [KIND[r.kind], r.grp, r.code, r.times, r.keepers, r.kind === 'area' ? '-' : r.last]) }];
    if (type === 'person') return [{ title: 'สรุปรายบุคคล', headers: ['ชื่อ', 'ในฐานะ', 'จำนวนครั้ง', ...iKeys.map((k) => ISS[k][0])], rows: pe(d.rows).map((r) => [r.name, ROLE[r.as_role], r.times, ...iKeys.map((k) => r[k])]) },
      { title: 'รายละเอียดแต่ละครั้ง', headers: ['ชื่อ', 'ในฐานะ', 'วันที่', 'ห้อง / เขต', 'สิ่งที่พบ'], rows: pe(d.rows).flatMap((r) => (r.items || []).map((i) => [r.name, ROLE[r.as_role], day(i.day), i.code, i.issues.map((k) => ISS[k][0]).join(', ')])) }];
    return [{ title: 'รายห้อง / เขต ทั้งปี', ...pl(d.rows.places, true) }, { title: 'รายบุคคล ทั้งปี', headers: ['ชื่อ', 'ในฐานะ', 'จำนวนครั้ง', ...iKeys.map((k) => ISS[k][0])], rows: pe(d.rows.people).map((r) => [r.name, ROLE[r.as_role], r.times, ...iKeys.map((k) => r[k])]) }];
  }
  const cell = (c) => (Array.isArray(c) ? (c.length ? c.map(esc).join('<br>') : '-') : typeof c === 'number' ? N(c) : esc(c || '-'));
  const tableHtml = (t) => `<div class="tbl-wrap"><table class="tbl"><thead><tr>${t.headers.map((h) => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${t.rows.map((r) => `<tr>${r.map((c) => `<td${typeof c === 'number' ? ' class="fs-n"' : ''}>${cell(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`;
  function printHtml(type, kind, d, label, tabs, part) {
    const tcell = (c) => (Array.isArray(c) ? (c.length ? c.map(esc).join('<br>') : '-') : thaiNum(cell(c)));
    const logo = '<img class="fs-logo" src="img/school-logo.webp" alt="">';
    const body = type === 'month' && kind === 'area'
      ? `<table><thead><tr><th style="width:18%">ระดับชั้น</th><th style="width:22%">ไม่สะอาด<br>(จำนวนครั้ง)</th><th colspan="2">ครูที่ปรึกษา</th></tr></thead><tbody>${tabs[0].rows.map((r) => `<tr><td class="c">${thaiNum(esc(r[0]))}</td><td class="c">${thaiNum(N(r[1]))}</td><td>${esc(r[2][0] || '-')}</td><td>${r[2].slice(1).map(esc).join('<br>')}</td></tr>`).join('')}</tbody></table>`
      : type === 'month'
        ? `<table><thead><tr><th rowspan="2" style="width:11%">ห้องเรียน</th><th colspan="5">รายการประเมิน (จำนวนครั้ง)</th><th rowspan="2" style="width:25%">ผู้ใช้คาบสุดท้าย</th><th rowspan="2" style="width:25%">ผู้รับผิดชอบ</th></tr><tr>${iKeys.map((k) => `<th>${ISS[k][0]}</th>`).join('')}</tr></thead><tbody>${tabs[0].rows.map((r) => `<tr>${r.map((c, i) => `<td${i < 6 ? ' class="c"' : ''}>${tcell(c)}</td>`).join('')}</tr>`).join('')}</tbody></table>`
        : tabs.map((t) => `<h3>${esc(t.title)}</h3><table><thead><tr>${t.headers.map((h) => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${t.rows.map((r) => `<tr>${r.map((c) => `<td${typeof c === 'number' ? ' class="c"' : ''}>${tcell(c)}</td>`).join('')}</tr>`).join('')}</tbody></table>`).join('');
    const title = type === 'summary' ? `สรุปผู้รับผิดชอบกิจกรรม ๕ส${part ? ' ' + part : ''} ${label}` : type === 'month' ?`สรุปผลการตรวจความสะอาดบริเวณ${kind === 'area' ? 'เขตพื้นที่' : 'อาคารเรียน'}${part ? ' ' + part : ''} ${label}` : `สรุปผลการตรวจกิจกรรม ๕ส ${type === 'person' ? 'รายบุคคล' : 'ประจำปีการศึกษา'} ${label}`;
    return `<section class="fs-print">${logo}<h2>${thaiNum(esc(title))}</h2>${type === 'month' ? `<p class="ind">${INTRO[kind]}</p>` : ''}<p class="s">${thaiNum(`ตรวจ ${d.head.days} วัน · ยืนยันแล้ว ${d.head.confirmed} รายการ${d.head.pending ? ` · ยังไม่ยืนยัน ${d.head.pending} รายการ (ไม่รวมในรายงาน)` : ''}`)}</p>${body}</section>`;
  }
  async function doPrint(html, name) {
    const sheet = $('#print-sheet'), title = document.title; sheet.innerHTML = html;
    await Promise.all($$('img', sheet).map((i) => (i.complete ? 0 : new Promise((ok) => { i.onload = ok; i.onerror = () => { i.remove(); ok(); }; }))));
    try { await Promise.all([document.fonts.load('16pt "TH Sarabun New"'), document.fonts.load('bold 16pt "TH Sarabun New"')]); } catch (e) { /* print anyway */ }
    document.title = name; document.body.classList.add('printing-sheet');
    const done = () => { document.body.classList.remove('printing-sheet'); sheet.innerHTML = ''; document.title = title; window.removeEventListener('afterprint', done); };
    window.addEventListener('afterprint', done); window.print();
  }
  const safe = (v) => (typeof v === 'string' && /^[=+\-@\t\r]/.test(v) && v !== '-' ? "'" + v : v);
  async function saveXlsx(sheets, file) {
    const X = await UI.loadXlsx(), wb = X.utils.book_new(), used = new Set();
    sheets.forEach((t, i) => {
      const ws = X.utils.aoa_to_sheet([...(t.top || []), t.headers, ...t.rows].map((r) => r.map((c) => safe(Array.isArray(c) ? c.join(', ') : c === null || c === undefined ? '' : c))));
      ws['!cols'] = t.headers.map((h, n) => ({ wch: Math.min(40, Math.max(10, h.length + 2, ...t.rows.slice(0, 200).map((r) => String(Array.isArray(r[n]) ? r[n].join(', ') : r[n] ?? '').length))) }));
      let nm = (t.title || 'รายงาน').replace(/[\\/?*[\]:]/g, '-').slice(0, 28); if (used.has(nm)) nm += i; used.add(nm); X.utils.book_append_sheet(wb, ws, nm);
    });
    X.writeFile(wb, file);
  }
  async function reportPage(q) {
    const T = 'รายงาน 5ส.', here = location.hash, all = M.admin || M.executive, gs = all ? allGroups() : myGroups(true);
    if (!gs.length && !all) return setPage(T, head(T, '') + boxed(UI.empty('หน้านี้สำหรับหัวหน้า ผู้ดูแล 5ส. และผู้บริหาร', 'lock')));
    const type = q.get('r') === 'summary' || (all && ['person', 'year'].includes(q.get('r'))) ? q.get('r') : 'month', rng = type === 'month' || type === 'summary', ms = months(), okM = (v) => /^\d{4}-\d{2}$/.test(v || '');
    // month range ตั้งแต่เดือน – ถึงเดือน (owner, 23 Dec 2026); at most 12 months (the database allows 366 days)
    let m = okM(q.get('m')) ? q.get('m') : ms[0], m2 = okM(q.get('m2')) ? q.get('m2') : m;
    if (m2 < m) [m, m2] = [m2, m];
    const span = (a, b) => (Number(b.slice(0, 4)) - Number(a.slice(0, 4))) * 12 + Number(b.slice(5)) - Number(a.slice(5));
    if (span(m, m2) > 11) { const [yy, mm] = m2.split('-').map(Number); m = new Date(Date.UTC(yy, mm - 12, 1)).toISOString().slice(0, 7); }
    let g = q.get('g') ?? (all && type === 'summary' ? '' : null) ?? ''; if (!gs.some((x) => x.kind + '|' + x.grp === g) && !(all && ['room|', 'area|'].includes(g)) && !(all && type === 'summary' && g === '')) g = all ? 'room|' : gs[0].kind + '|' + gs[0].grp;
    const [kind, grp] = g.split('|');
    const tabs = `<div class="tabs fs-tabs" role="tablist">${[['month', 'รายเดือน'], ['summary', 'สรุปผู้รับผิดชอบ'], ...(all ? [['person', 'รายบุคคลทั้งเทอม'], ['year', 'รายปี']] : [])].map(([k, l]) => `<button type="button" role="tab" aria-selected="${k === type}" class="${k === type ? 'on' : ''}" data-href="${hashOf('5s/report', { r: k })}">${l}</button>`).join('')}</div>`;
    const top = head(T, 'นับเฉพาะผลที่ยืนยันแล้ว') + tabs;
    setPage(T, top + boxed('<span class="muted">กำลังโหลด…</span>'));
    const y = parseInt(q.get('y'), 10) || (M.term ? M.term.year : Number(M.today.slice(0, 4)) + 543);
    const d = await rpc('fs_report', { p_type: type, p: rng ? { kind: kind || null, grp: grp || null, from: m + '-01', to: lastDay(m2) } : type === 'person' ? { term: q.get('t') || (M.term && M.term.id) || null } : { year: y } });
    if (location.hash !== here) return;
    const years = [...new Set([y, ...d.terms.map((t) => t.year)])].sort((a, b) => b - a), term = d.terms.find((t) => t.id === q.get('t')) || d.terms.find((t) => M.term && t.id === M.term.id);
    const label = rng ? (m === m2 ? monthTh(m) : monthTh(m) + ' – ' + monthTh(m2)) : type === 'person' ? (term ? termName(term) : '-') : String(y);
    const pick = rng ? `<label class="field"><span class="label">ส่วนที่ดู</span><select class="select" data-k="g">${all && type === 'summary' ? opt('', 'ทุกส่วน (ห้องเรียนและเขตพื้นที่)', g) : ''}${all ? opt('room|', 'ห้องเรียนทุกอาคาร', g) + opt('area|', 'เขตพื้นที่ทุกระดับ', g) : ''}${grpOpts(gs, g)}</select></label><label class="field"><span class="label">ตั้งแต่เดือน</span><select class="select" data-k="m">${(ms.includes(m) ? ms : [m, ...ms]).map((x) => opt(x, monthTh(x), m)).join('')}</select></label><label class="field"><span class="label">ถึงเดือน</span><select class="select" data-k="m2">${(ms.includes(m2) ? ms : [m2, ...ms]).map((x) => opt(x, monthTh(x), m2)).join('')}</select></label>`
      : type === 'person' ? `<label class="field"><span class="label">เทอม</span><select class="select" data-k="t">${d.terms.map((t) => opt(t.id, termName(t), term && term.id)).join('')}</select></label>`
        : `<label class="field"><span class="label">ปีการศึกษา</span><select class="select" data-k="y">${years.map((x) => opt(x, x, y)).join('')}</select></label>`;
    const tb = tablesOf(type, kind, d), any = tb.some((t) => t.rows.length);
    setPage(T, top + `<div class="card fs-filter">${pick}<div class="fs-acts"><button type="button" class="btn secondary" id="fs-x" ${any ? '' : 'disabled'}>${icon('file-spreadsheet')}Excel</button><button type="button" class="btn primary" id="fs-p" ${any ? '' : 'disabled'}>${icon('printer')}พิมพ์ / PDF</button></div></div>
      ${note(`ตรวจ ${d.head.days} วัน · ยืนยันแล้ว ${d.head.confirmed} รายการ${d.head.pending ? ` · <b>ยังไม่ยืนยัน ${d.head.pending} รายการ ไม่รวมในรายงาน</b>` : ''}`)}
      ${any ? tb.map((t) => `<div class="card">${t.title ? `<div class="card-head"><h3>${esc(t.title)}</h3></div>` : ''}<div class="card-body">${t.note ? `<p class="muted small">${esc(t.note)}</p>` : ''}${t.rows.length ? tableHtml(t) : UI.empty('ไม่มีข้อมูล', 'inbox')}</div></div>`).join('') : boxed(UI.empty('ไม่พบปัญหาในช่วงนี้', 'sparkles'))}`);
    $$('[data-k]').forEach((s) => s.addEventListener('change', () => go('5s/report', { r: type === 'month' ? '' : type, g: rng ? g : '', m: rng ? m : '', m2: rng && m2 !== m ? m2 : '', [s.dataset.k]: s.value })));
    const name = `5ส_${type === 'summary' ? 'สรุปผู้รับผิดชอบ' + (grp ? '_' + grp : kind ? '_' + KIND[kind] : '') : type === 'month' ? (kind === 'area' ? 'เขตพื้นที่' : 'ห้องเรียน') + (grp ? '_' + grp : '') : type === 'person' ? 'รายบุคคล' : 'รายปี'}_${label}`.replace(/[\\/:*?"<>|\s]+/g, '-');
    $('#fs-p').addEventListener('click', () => doPrint(printHtml(type, kind, d, rng ? (m === m2 ? 'ประจำเดือน ' : 'ระหว่างเดือน ') + label : label, tb, grp), name));
    $('#fs-x').addEventListener('click', async (e) => { const b = e.currentTarget; b.disabled = true; try { await saveXlsx(tb.map((t) => ({ ...t, title: t.title || KIND[kind] || 'รายงาน', top: [[`${name} · ตรวจ ${d.head.days} วัน · ยืนยันแล้ว ${d.head.confirmed} · ยังไม่ยืนยัน ${d.head.pending}`]] })), name + '.xlsx'); } catch (er) { fail(er); } b.disabled = false; });
  }

  /* ---- 6. set-up (5S admins): terms, rooms, areas, teachers, Excel, switches ---- */
  const TST = { draft: ['ร่าง', 'b-neutral'], active: ['ใช้งานอยู่', 'b-success'], closed: ['ปิดแล้ว', 'b-neutral'] };
  const IMP = {
    rooms: ['ห้อง', ['อาคาร', 'ห้อง'], ['อาคาร 3', '3101']], areas: ['เขตพื้นที่', ['ระดับ', 'ห้องเรียน', 'รายละเอียด'], ['ม.2', 'ม.2/1', 'ลานหน้าอาคาร']],
    keepers: ['ครูเจ้าของห้อง', ['ห้อง', 'ครู 1', 'ครู 2', 'ครู 3'], ['3101', 'ครู ก', 'ครู ข', '']], advisors: ['ครูที่ปรึกษา', ['ห้องเรียน', 'ครู 1', 'ครู 2', 'ครู 3'], ['ม.2/1', 'ครู ก', 'ครู ข', '']],
    last: ['ครูคาบสุดท้าย', ['ห้อง', 'วัน', 'คาบ', 'ครู'], ['3101', 'จันทร์', '8', 'ครู ค']] };
  const clean = (v) => String(v ?? '').replace(/[\s​ ]+/g, ' ').trim();
  // the sheet → rows for fs_import; the database checks every value again
  function parseImport(what, sheets) {
    const need = IMP[what][1].filter((h) => !/^ครู \d$|^ระดับ$|^รายละเอียด$/.test(h));
    for (const s of sheets) for (let i = 0; i < Math.min(10, s.rows.length); i++) {
      const hd = s.rows[i].map(clean), col = (n) => hd.indexOf(n), teach = hd.map((h, n) => (/^ครู( ?\d)?$/.test(h) ? n : -1)).filter((n) => n >= 0);
      if (need.some((n) => col(n) < 0) || (['keepers', 'advisors'].includes(what) && !teach.length)) continue;
      const code = col('ห้องเรียน') >= 0 && ['areas', 'advisors'].includes(what) ? col('ห้องเรียน') : col('ห้อง');
      return s.rows.map((r, n) => [n + 1, r.map(clean)]).slice(i + 1).filter(([, r]) => r.some(Boolean)).map(([row, r]) => ({ row, code: r[code] || '',
        ...(what === 'rooms' ? { grp: r[col('อาคาร')] || '' } : what === 'areas' ? { grp: r[col('ระดับ')] || '', detail: r[col('รายละเอียด')] || '' } : what === 'last' ? { dow: r[col('วัน')] || '', period: r[col('คาบ')] || '', name: r[col('ครู')] || '' } : { names: teach.map((t) => r[t]).filter(Boolean) }) }));
    }
    throw new Error(`ไม่พบหัวตาราง ${need.join(', ')} ในไฟล์ · โหลดแบบฟอร์มจากปุ่มด้านข้างแล้วกรอกใหม่`);
  }
  async function setupPage(q) {
    const T = 'ตั้งค่า 5ส.', here = location.hash;
    if (!M.admin) return setPage(T, head(T, '') + boxed(UI.empty('เฉพาะผู้ดูแล 5ส.', 'lock')));
    setPage(T, head(T, '') + boxed('<span class="muted">กำลังโหลด…</span>'));
    const S = await rpc('fs_setup', { p_term: q.get('t') || null }); if (location.hash !== here) return;
    const term = S.terms.find((t) => t.id === S.term), open = term && term.status !== 'closed', tab = term ? (q.get('tab') || 'term') : 'term';
    const again = () => { mAt = 0; if (location.hash === here) load(true).then(() => { if (location.hash === here) render(); }, fail); };
    const tabs = [['term', 'เทอม'], ['room', 'ห้อง'], ['area', 'เขตพื้นที่'], ['import', 'นำเข้า Excel'], ['set', 'การเปิดใช้']];
    const w = S.warn, two = new Set(w.shared || []), accBtn = (n) => `<button type="button" class="btn secondary sm" data-acc="${esc(n)}">${icon('user-search', 'i16')}${esc(n)}${two.has(n) ? ' (มี 2 บัญชีขึ้นไป)' : ''}</button>`, warn = term ? [[w.no_keeper, 'ห้องไม่มีครูเจ้าของห้อง'], [w.no_advisor, 'เขตไม่มีครูที่ปรึกษา'], [w.no_head, 'อาคารไม่มีหัวหน้า'], [w.unmatched, 'ชื่อครูที่ยังไม่ผูกกับบัญชี (จะไม่ได้รับแจ้งเตือน)', open]].filter(([l]) => l.length) : [];
    const top = head(T, term ? `กำลังดู ${termName(term)} <span class="badge ${TST[term.status][1]}">${TST[term.status][0]}</span>` : 'เริ่มจากสร้างเทอม', S.terms.length > 1 ? `<select class="select" id="fs-t" aria-label="เทอม">${S.terms.map((t) => opt(t.id, termName(t), S.term)).join('')}</select>` : '')
      + `<div class="tabs fs-tabs" role="tablist">${tabs.map(([k, l]) => `<button type="button" role="tab" aria-selected="${k === tab}" class="${k === tab ? 'on' : ''}" ${!term && k !== 'term' ? 'disabled' : ''} data-href="${hashOf('5s/setup', { tab: k === 'term' ? '' : k, t: q.get('t') })}">${l}</button>`).join('')}</div>`
      + (warn.length ? `<details class="notice warn fs-warn"><summary><b>ข้อมูลที่ยังไม่ครบ ${warn.reduce((a, [l]) => a + l.length, 0)} รายการ</b> (กดดู)</summary>${warn.map(([l, t, pick]) => `<p><b>${t} (${l.length}):</b> ${pick ? 'ครูที่ยังไม่สมัครให้สมัครก่อน · ถ้ามีบัญชีแล้วกดชื่อเพื่อเลือกบัญชี' : esc(l.slice(0, 60).join(', '))}${!pick && l.length > 60 ? ' …' : ''}</p>${pick ? `<div class="fs-accs">${l.slice(0, 60).map(accBtn).join('')}${l.length > 60 ? `<span>และอีก ${l.length - 60} ชื่อ</span>` : ''}</div>` : ''}`).join('')}</details>` : '')
      + (term && !open && tab !== 'term' && tab !== 'set' ? note('เทอมนี้ปิดแล้ว แก้ไขไม่ได้', 'lock', 'warn') : '');
    const bindTerm = () => { const s = $('#fs-t'); if (s) s.addEventListener('change', () => go('5s/setup', { tab: tab === 'term' ? '' : tab, t: s.value })); };
    const act = (b, f) => b.addEventListener('click', async () => { b.disabled = true; try { await f(b); } catch (e) { fail(e); } if (b.isConnected) b.disabled = false; });

    // which account does this name belong to (the database applies it to every room of the term)
    const pickAcc = (name) => {
      UI.dialog({ title: 'เลือกบัญชีของ ' + name, cancelLabel: 'ปิด', body: `${two.has(name) ? note('ชื่อนี้มีบัญชีมากกว่า 1 บัญชี ดูอีเมลแล้วเลือกบัญชีที่ครูใช้จริง', 'users', 'warn') : ''}<div class="fs-find"><input class="input" id="fs-aq" maxlength="60" aria-label="ค้นชื่อบัญชีครู" value="${esc(clean(name).replace(/^(ว่าที่ ?(ร\.?ต\.?|ร้อยตรี) ?(หญิง)?|นางสาว|น\. ?ส\.|นาย|นาง|ดร\.) ?/, '').split(' ')[0])}"><button type="button" class="btn primary" id="fs-ab">${icon('search', 'i16')}ค้นหา</button></div><div id="fs-ah"></div>` });
      const inp = $('#fs-aq'), box = $('#fs-ah'), b = $('#fs-ab');
      const find = async () => {
        b.disabled = true;
        try {
          const l = (await rpc('fs_find', { p_q: inp.value.trim() })).filter((x) => x.kind === 'staff' && x.user_id); if (!box.isConnected) return;
          box.innerHTML = l.length ? l.map((x, i) => `<div class="fs-row"><div class="grow"><b>${esc(x.name)}</b><small class="muted">${esc(x.hint || '')}</small></div><button type="button" class="btn secondary" data-h="${i}">เลือก</button></div>`).join('') : '<p class="muted">ไม่พบบัญชีครู ลองพิมพ์ชื่อบางส่วน</p>';
          $$('[data-h]', box).forEach((h) => h.addEventListener('click', async () => {
            const x = l[h.dataset.h]; if (!(await UI.confirm(`ผูก "${name}" กับบัญชี ${x.name} (${x.hint || '-'}) ใช้กับชื่อนี้ทุกห้องใน${termName(term)} รวมผลตรวจที่ส่งแล้ว`, { title: 'เลือกบัญชีครู', ok: 'ใช้บัญชีนี้' }))) return;
            h.disabled = true; try { const n = await rpc('fs_person_set', { p_term: S.term, p_name: name, p_user: x.user_id }); const c = $('.dialog [data-close]'); if (c) c.click(); UI.toast(`ผูกบัญชีแล้ว ${n} รายการ`, 'ok'); again(); } catch (e) { fail(e); h.disabled = false; }
          }));
        } catch (e) { fail(e); } b.disabled = false;
      };
      b.addEventListener('click', find); inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); find(); } }); find();
    };
    const bindAcc = (root) => $$('[data-acc]', root).forEach((b) => b.addEventListener('click', () => pickAcc(b.dataset.acc)));

    if (tab === 'term') {
      const form = (t) => UI.dialog({ title: t ? 'แก้ไข' + termName(t) : 'เพิ่มเทอม', submitLabel: 'บันทึก', submitClass: 'primary',
        body: `<div class="form-grid"><div class="field"><label>ปีการศึกษา (พ.ศ.)</label><input class="input" type="number" name="year" min="2560" max="2700" required value="${t ? t.year : Number(M.today.slice(0, 4)) + 543}"></div><div class="field"><label>เทอม</label><select class="select" name="term">${opt(1, '1', t && t.term)}${opt(2, '2', t && t.term)}</select></div>
          <div class="field"><label>วันเริ่มเทอม</label><input class="input" type="date" name="starts" required value="${t ? esc(t.starts) : ''}"></div><div class="field"><label>วันจบเทอม</label><input class="input" type="date" name="ends" required value="${t ? esc(t.ends) : ''}"></div></div>`,
        onSubmit: async (v) => { await rpc('fs_term_save', { p: { ...v, id: t ? t.id : null } }); UI.toast('บันทึกเทอมแล้ว', 'ok'); again(); } });
      setPage(T, top + `<div class="card"><div class="card-head fs-ch"><h3>${icon('calendar-range')} เทอม</h3><button type="button" class="btn primary" id="fs-add">${icon('plus')}เพิ่มเทอม</button></div><div class="card-body">${S.terms.length ? S.terms.map((t) => `<div class="fs-row"><div class="grow"><b>${termName(t)}</b> <span class="badge ${TST[t.status][1]}">${TST[t.status][0]}</span><small class="muted">${esc(day(t.starts))} – ${esc(day(t.ends))}</small></div><div class="fs-acts">
        ${t.status !== 'closed' ? `<a class="btn secondary" href="${hashOf('5s/team', { t: t.id })}">${icon('users', 'i16')}ทีมงาน</a><button type="button" class="btn secondary" data-e="${esc(t.id)}">${icon('pencil', 'i16')}แก้ไข</button>${S.terms.length > 1 ? `<button type="button" class="btn secondary" data-c="${esc(t.id)}">${icon('copy', 'i16')}คัดลอกห้องและเขต</button>` : ''}` : ''}
        ${t.status === 'active' ? `<button type="button" class="btn accent" data-s="closed" data-id="${esc(t.id)}">ปิดเทอม</button>` : `<button type="button" class="btn primary" data-s="active" data-id="${esc(t.id)}">เปิดใช้เทอมนี้</button>`}</div></div>`).join('') : UI.empty('ยังไม่มีเทอม', 'calendar-x')}</div></div>${note('เปิดใช้ได้ครั้งละ 1 เทอม เปิดเทอมใหม่แล้วเทอมเดิมปิดเอง ข้อมูลเดิมยังอยู่ในรายงาน')}`);
      $('#fs-add').addEventListener('click', () => form(null));
      const tOf = (id) => S.terms.find((t) => t.id === id);
      $$('[data-e]').forEach((b) => b.addEventListener('click', () => form(tOf(b.dataset.e))));
      $$('[data-c]').forEach((b) => b.addEventListener('click', () => UI.dialog({ title: 'คัดลอกมาที่' + termName(tOf(b.dataset.c)), submitLabel: 'คัดลอก', submitClass: 'primary', body: `<div class="field full"><label>คัดลอกห้องและเขตจาก</label><select class="select" name="f" required>${S.terms.filter((t) => t.id !== b.dataset.c).map((t) => opt(t.id, termName(t))).join('')}</select><span class="help">ไม่คัดลอกรายชื่อครูและทีมงาน เพราะเปลี่ยนทุกเทอม</span></div>`,
        onSubmit: async (v) => { const r = await rpc('fs_term_copy', { p_from: v.f, p_to: b.dataset.c }); UI.toast(`คัดลอกแล้ว ${r.places} รายการ`, 'ok'); again(); } })));
      $$('[data-s]').forEach((b) => act(b, async () => { const t = tOf(b.dataset.id), on = b.dataset.s === 'active'; if (!(await UI.confirm(on ? `เปิดใช้${termName(t)} เทอมที่เปิดอยู่ (ถ้ามี) จะปิด` : `ปิด${termName(t)} แล้วทีมงานจะส่งผลตรวจไม่ได้`, { title: 'สถานะเทอม', ok: on ? 'เปิดใช้' : 'ปิดเทอม', tone: 'warn' }))) return; await rpc('fs_term_status', { p_id: t.id, p_status: b.dataset.s }); UI.toast('เปลี่ยนสถานะแล้ว', 'ok'); again(); }));
    } else if (tab === 'room' || tab === 'area') {
      const list = S.places.filter((p) => p.kind === tab).sort(byCode), gs = [...new Set(list.map((p) => p.grp))], g = gs.includes(q.get('g')) ? q.get('g') : '';
      const pForm = (p) => UI.dialog({ title: p ? 'แก้ไข ' + place(p) : 'เพิ่ม' + KIND[tab], submitLabel: 'บันทึก', submitClass: 'primary',
        body: `<div class="form-grid">${tab === 'room' ? `<div class="field"><label>อาคาร</label><input class="input" name="grp" maxlength="40" required value="${esc(p ? p.grp : g)}" placeholder="อาคาร 3"></div><div class="field"><label>เลขห้อง</label><input class="input" name="code" maxlength="40" required value="${esc(p ? p.code : '')}"></div>` : `<div class="field full"><label>ห้องเรียนที่ดูแลเขต</label><input class="input" name="code" maxlength="40" required value="${esc(p ? p.code : '')}" placeholder="ม.2/1 หรือ ม.2/24-25"></div>`}
          <div class="field full"><label>รายละเอียด</label><input class="input" name="detail" maxlength="300" value="${esc((p && p.detail) || '')}"></div>${p ? `<label class="field full fs-chk"><span><input type="checkbox" name="active" value="1" ${p.active ? 'checked' : ''}> ใช้งาน (ปิด = ไม่อยู่ในหน้าตรวจ)</span></label>` : ''}</div>`,
        onSubmit: async (v) => { await rpc('fs_place_save', { p: { id: p ? p.id : null, term_id: S.term, kind: tab, code: v.code, grp: v.grp, detail: v.detail, active: p ? v.active === '1' : true } }); UI.toast('บันทึกแล้ว', 'ok'); again(); } });
      const tForm = (p) => {
        const keep = (cls) => p.keepers.filter((k) => (p.classes.length > 1 ? k.cls === cls || (!k.cls && cls === p.classes[0]) : true)).map((k) => k.name).join('\n');
        const cl = p.classes.length > 1 ? p.classes : [''], ids = new Map([...p.keepers, ...p.last].filter((k) => k.user_id).map((k) => [k.name, k.user_id]));
        const lines = (v) => [...new Set(String(v || '').split('\n').map(clean).filter(Boolean))].map((n) => ({ name: n, ...(ids.has(n) ? { user_id: ids.get(n) } : {}) }));
        UI.dialog({ title: 'ครูของ ' + place(p), submitLabel: 'บันทึก', submitClass: 'primary',
          body: `${note('ใส่ชื่อคนละบรรทัด ระบบจับคู่กับบัญชีครูจากชื่อ-นามสกุล')}${cl.map((c, i) => `<div class="field full"><label>${tab === 'room' ? 'ครูเจ้าของห้อง' : 'ครูที่ปรึกษา ' + esc(c || p.code)}</label><textarea class="input" name="k${i}" rows="3" maxlength="1500">${esc(keep(c))}</textarea></div>`).join('')}
            ${tab === 'room' ? `<h4>ครูคาบสุดท้ายของแต่ละวัน</h4><p class="muted small">เว้นว่าง = ใช้ตารางสอนของฝ่ายวิชาการ (ห้องที่สอนคาบสุดท้าย · วันพุธคาบชุมนุมเป็นครูเจ้าของห้อง · ไม่นับ PLC) · กรอกชื่อเฉพาะวันที่ต้องการแทนตารางสอน</p>${[1, 2, 3, 4, 5].map((n) => { const l = p.last.filter((x) => x.dow === n); return `<div class="fs-last"><b>${DOW[n]}</b><input class="input" type="number" name="p${n}" min="1" max="15" placeholder="คาบ" aria-label="คาบสุดท้ายวัน${DOW[n]}" value="${l.length ? l[0].period : ''}"><input class="input" name="l${n}" maxlength="400" placeholder="ชื่อครู (หลายคนคั่นด้วย ,)" aria-label="ครูคาบสุดท้ายวัน${DOW[n]}" value="${esc(l.map((x) => x.name).join(', '))}"></div>`; }).join('')}` : ''}
            ${p.keepers.length + p.last.length ? `<h4>เลือกหรือเปลี่ยนบัญชีของชื่อที่บันทึกแล้ว</h4><div class="fs-accs">${[...new Set([...p.keepers, ...p.last].map((k) => k.name))].map(accBtn).join('')}</div>` : ''}`,
          onSubmit: async (v) => {
            const last = []; for (let n = 1; n <= 5; n++) { const nm = lines(String(v['l' + n] || '').replace(/,/g, '\n')); if (nm.length && !v['p' + n]) { UI.toast(`วัน${DOW[n]}: ใส่คาบด้วย`, 'error'); return false; } nm.forEach((x) => last.push({ ...x, dow: n, period: Number(v['p' + n]) })); }
            await rpc('fs_people_save', { p_place: p.id, p_keepers: cl.flatMap((c, i) => lines(v['k' + i]).map((x) => ({ ...x, cls: c || p.classes[0] || '' }))), p_last: last }); UI.toast('บันทึกรายชื่อแล้ว', 'ok'); again();
          } });
        bindAcc($('.dialog'));
      };
      const nm = (l) => [...new Map(l.map((k) => [k.name, k])).values()].map((k) => `${esc(k.name)}${k.user_id ? '' : ' <span class="badge b-warning">ยังไม่พบบัญชี</span>'}`).join('<br>') || '<span class="muted">-</span>';
      setPage(T, top + `<div class="card"><div class="card-head fs-ch"><h3>${KIND[tab]} ${list.filter((p) => p.active).length} รายการ</h3><div class="fs-acts">${gs.length > 1 ? `<select class="select" id="fs-pg" aria-label="${tab === 'room' ? 'อาคาร' : 'ระดับชั้น'}"><option value="">ทั้งหมด</option>${gs.map((x) => opt(x, x, g)).join('')}</select>` : ''}${open ? `<button type="button" class="btn secondary" id="fs-link">${icon('link', 'i16')}จับคู่บัญชีครูใหม่</button><button type="button" class="btn primary" id="fs-add">${icon('plus')}เพิ่ม</button>` : ''}</div></div><div class="card-body">
        ${list.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>${tab === 'room' ? 'อาคาร' : 'ระดับ'}</th><th>${tab === 'room' ? 'ห้อง' : 'ห้องเรียน'}</th><th>${tab === 'room' ? 'ครูเจ้าของห้อง' : 'ครูที่ปรึกษา'}</th>${tab === 'room' ? '<th>คาบสุดท้าย</th>' : ''}<th></th></tr></thead><tbody>${list.filter((p) => !g || p.grp === g).map((p) => `<tr><td>${esc(p.grp)}</td><td><b>${esc(p.code)}</b>${p.active ? '' : ' <span class="badge b-neutral">ปิดใช้</span>'}${p.detail ? `<div class="muted small">${esc(p.detail)}</div>` : ''}</td><td>${nm(p.keepers)}</td>${tab === 'room' ? `<td data-ttc="${esc(p.id)}" data-own="${new Set(p.last.map((l) => l.dow)).size}">กรอกเอง ${new Set(p.last.map((l) => l.dow)).size}/5 วัน</td>` : ''}<td>${open ? `<div class="fs-acts"><button type="button" class="btn secondary sm" data-t="${esc(p.id)}">${icon('users', 'i16')}ครู</button><button type="button" class="btn secondary sm" data-e="${esc(p.id)}">${icon('pencil', 'i16')}แก้ไข</button></div>` : ''}</td></tr>`).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีข้อมูล นำเข้าจาก Excel ได้', 'building-2')}</div></div>`);
      // last-period teachers from THK-Academic's timetable (item 4 / 10): one request, rooms tab only, filled in after the list is drawn
      if (tab === 'room' && $('[data-ttc]')) rpc('fs_tt_cover', { p_term: S.term }).then((c) => { if (location.hash !== here) return; $$('[data-ttc]').forEach((td) => { const n = (c[td.dataset.ttc] || []).length, own = Number(td.dataset.own); td.textContent = n || own ? [n ? `ตารางสอน ${n} วัน` : 'ไม่พบในตารางสอน', own ? `กรอกเอง ${own} วัน` : ''].filter(Boolean).join(' · ') : 'ไม่พบในตารางสอน'; }); }, () => { /* the names entered here still show */ });
      const pOf = (id) => S.places.find((p) => p.id === id), pg = $('#fs-pg');
      if (pg) pg.addEventListener('change', () => go('5s/setup', { tab, t: q.get('t'), g: pg.value }));
      if (open) { $('#fs-add').addEventListener('click', () => pForm(null)); act($('#fs-link'), async () => { const n = await rpc('fs_relink', { p_term: S.term }); UI.toast(`จับคู่ใหม่ได้ ${n} รายชื่อ`, 'ok'); again(); }); }
      $$('[data-t]').forEach((b) => b.addEventListener('click', () => tForm(pOf(b.dataset.t))));
      $$('[data-e]').forEach((b) => b.addEventListener('click', () => pForm(pOf(b.dataset.e))));
    } else if (tab === 'import') {
      setPage(T, top + `<div class="card"><div class="card-head"><h3>${icon('file-up')} นำเข้า Excel ของ${termName(term)}</h3></div><div class="card-body">${note('ทำตามลำดับ 1 → 5 · ระบบแสดงผลตรวจไฟล์ก่อนเสมอ ยังไม่บันทึกจนกว่าคุณกดยืนยัน')}
        ${Object.entries(IMP).map(([k, [l, h]], i) => `<div class="fs-row"><div class="grow"><b>${i + 1}. ${l}</b><small class="muted">คอลัมน์: ${esc(h.join(' · '))}</small></div><div class="fs-acts"><button type="button" class="btn secondary" data-f="${k}">${icon('download', 'i16')}แบบฟอร์ม</button>${open ? `<label class="btn primary">${icon('file-up', 'i16')}เลือกไฟล์<input type="file" accept=".xlsx,.xls,.csv" data-i="${k}" hidden></label>` : ''}</div></div>`).join('')}</div></div>`);
      $$('[data-f]').forEach((b) => act(b, () => saveXlsx([{ title: IMP[b.dataset.f][0], headers: IMP[b.dataset.f][1], rows: [IMP[b.dataset.f][2]] }], `แบบฟอร์ม_5ส_${IMP[b.dataset.f][0]}.xlsx`)));
      $$('[data-i]').forEach((i) => i.addEventListener('change', async () => {
        const f = i.files[0], k = i.dataset.i; i.value = ''; if (!f) return;
        try {
          const rows = parseImport(k, await UI.readSheets(f, true)); if (!rows.length) throw new Error('ไฟล์ไม่มีข้อมูลใต้หัวตาราง');
          const r = await rpc('fs_import', { p_term: S.term, p_what: k, p_rows: rows, p_save: false }), bad = r.errors.length, places = ['rooms', 'areas'].includes(k);
          UI.dialog({ title: 'ผลตรวจไฟล์ · ' + IMP[k][0], submitLabel: 'บันทึกเข้าระบบ', submitClass: 'primary', cancelLabel: bad ? 'ปิด' : 'ยกเลิก', ...(bad ? { footer: '<button type="button" class="btn ghost" data-close>ปิด</button>' } : {}),
            body: `<div class="fs-counts"><div><b>${r.add}</b>เพิ่มใหม่</div><div><b>${r.change}</b>เปลี่ยน</div><div><b>${r.same}</b>เหมือนเดิม</div><div><b>${bad}</b>ผิด</div></div>
              ${bad ? note(`<b>ยังบันทึกไม่ได้</b> แก้ ${bad} แถวนี้ในไฟล์แล้วเลือกไฟล์ใหม่`, 'triangle-alert', 'warn') + `<ul class="fs-errs">${r.errors.slice(0, 100).map((e) => `<li>แถว ${esc(e.row)}: ${esc(e.msg)}</li>`).join('')}</ul>` : ''}
              ${r.gone ? note(`${places ? 'ไม่มีในไฟล์ จะปิดใช้' : 'ไม่มีในไฟล์ รายชื่อเดิมคงไว้'} ${r.gone} รายการ: ${esc(r.gone_codes.join(', '))}${r.gone > r.gone_codes.length ? ' …' : ''}`, 'info', places ? 'warn' : 'info') : ''}
              ${(r.shared || []).length ? note(`ชื่อที่มีมากกว่า 1 บัญชี ${r.shared.length} ชื่อ: ${esc(r.shared.slice(0, 60).join(', '))} · บันทึกก่อน แล้วเลือกบัญชีที่กล่อง "ข้อมูลที่ยังไม่ครบ" ด้านบนของหน้านี้`, 'users', 'warn') : ''}
              ${((l) => (l.length ? note(`ชื่อที่ยังไม่พบบัญชีครู ${l.length} ชื่อ (บันทึกได้ แต่จะยังไม่ได้รับแจ้งเตือน): ${esc(l.slice(0, 60).join(', '))}${l.length > 60 ? ' …' : ''}`, 'user-x', 'warn') : ''))(r.unmatched.filter((n) => !(r.shared || []).includes(n)))}`,
            onSubmit: bad ? null : async () => { const x = await rpc('fs_import', { p_term: S.term, p_what: k, p_rows: rows, p_save: true }); if (!x.saved) throw new Error('ข้อมูลเปลี่ยนระหว่างตรวจ กรุณาเลือกไฟล์ใหม่'); UI.toast('นำเข้าแล้ว', 'ok'); again(); } });
        } catch (e) { fail(e); }
      }));
    } else {
      const s = S.settings, sw = [['rooms', 'รับรายงานห้องเรียน', 'ปิดแล้วทีมงานส่งผลของอาคารเรียนไม่ได้', 'building-2'], ['areas', 'รับรายงานเขตพื้นที่', 'ปิดแล้วทีมงานส่งผลของเขตพื้นที่ไม่ได้', 'trees'], ['notify', 'แจ้งเตือนครู', 'แจ้งครูเจ้าของห้อง ครูคาบสุดท้าย และครูที่ปรึกษาเมื่อผลยืนยันแล้ว', 'bell'], ['students_view', 'ให้นักเรียนทั่วไปดูผล', 'ปิดแล้วเฉพาะบุคลากรและนักเรียนทีมงานเห็นหน้าผลการตรวจ', 'graduation-cap']];
      setPage(T, top + `<div class="card"><div class="card-body tk-sws">${sw.map(([k, l, h, ic]) => `<div class="tk-sw"><span class="tk-sw-ic">${icon(ic)}</span><div class="grow"><b>${l}</b><small>${h}</small></div><label class="switch"><input type="checkbox" data-sw="${k}" ${s[k] ? 'checked' : ''} aria-label="${l}"><span></span></label></div>`).join('')}</div></div>${note('การเปิด / ปิดกิจกรรม 5ส. ทั้งระบบ อยู่ที่หน้า "จัดการระบบ" ของผู้ดูแล TK ONE SERVICES')}`);
      $$('[data-sw]').forEach((c) => c.addEventListener('change', async () => { c.disabled = true; try { await rpc('fs_settings_save', { p: { [c.dataset.sw]: c.checked } }); UI.toast('บันทึกแล้ว', 'ok'); } catch (e) { fail(e); } again(); }));
    }
    bindTerm(); bindAcc($('.fs-warn') || document.createElement('div'));
  }

  /* ---- 7. team ---- */
  async function teamPage(q) {
    const T = 'ทีมงาน 5ส.', here = location.hash;
    if (!M.admin) return setPage(T, head(T, '') + boxed(UI.empty('เฉพาะผู้ดูแล 5ส.', 'lock')));
    setPage(T, head(T, '') + boxed('<span class="muted">กำลังโหลด…</span>'));
    const S = await rpc('fs_setup', { p_term: q.get('t') || (M.term ? M.term.id : null) }); if (location.hash !== here) return;
    const term = S.terms.find((t) => t.id === S.term); if (!term || term.status === 'closed') return setPage(T, head(T, '') + boxed(UI.empty('สร้างเทอมก่อนที่หน้าตั้งค่า 5ส.', 'calendar-x')));
    const ppl = new Map(); S.team.forEach((m) => { if (!ppl.has(m.user_id)) ppl.set(m.user_id, { user_id: m.user_id, name: m.name, student: m.student, rows: [] }); ppl.get(m.user_id).rows.push(m); });
    const gs = [...new Map(S.places.filter((p) => p.active).map((p) => [p.kind + '|' + p.grp, p])).values()].sort((a, b) => (a.kind === b.kind ? natural.compare(a.grp, b.grp) : a.kind === 'room' ? -1 : 1));
    const again = () => { mAt = 0; if (location.hash === here) load(true).then(() => { if (location.hash === here) render(); }, fail); };
    const form = (u) => { const has = (r, g) => u.rows.some((m) => m.role === r && (r === 'admin' || (m.kind === g.kind && m.grp === g.grp)));
      UI.dialog({ title: u.name, submitLabel: 'บันทึกหน้าที่', submitClass: 'primary', body: `<p class="muted">${u.student ? 'นักเรียน · เป็นผู้ตรวจได้เท่านั้น ผลรอหัวหน้ายืนยัน' : 'บุคลากร · หัวหน้าส่งผลแล้วยืนยันทันที และยืนยันผลของทีมได้'} · ${termName(term)}</p>
        ${M.tk_admin && !u.student ? `<label class="fs-chk"><span><input type="checkbox" name="admin" value="1" ${has('admin') ? 'checked' : ''}> ผู้ดูแล 5ส. (ตั้งค่า ทีมงาน และรายงานทั้งหมด)</span></label>` : ''}
        ${note(u.student ? 'นักเรียนทีมงานตรวจได้เฉพาะเขตพื้นที่ (สลับกันตรวจ พบปัญหาต้องแนบรูป) ผลรอผู้ดูแล 5ส. ยืนยัน' : 'บุคลากรตรวจได้เฉพาะห้องเรียน · หัวหน้าอาคารตรวจห้องหลังเลิกเรียน ส่งแล้วยืนยันทันที · เขตพื้นที่ให้นักเรียนทีมงานตรวจ')}
        ${gs.length ? [u.student ? 'area' : 'room'].map((k) => { const l = gs.filter((g) => g.kind === k); return l.length ? `<h4>${KIND[k]}</h4><div class="fs-duty">${l.map((g) => `<label><span>${esc(g.grp)}</span><select class="select" data-g="${esc(k + '|' + g.grp)}"><option value="">—</option>${opt('inspector', 'ผู้ตรวจ', has('inspector', g) && !has('head', g) ? 'inspector' : '')}${u.student ? '' : opt('head', 'หัวหน้าอาคาร', has('head', g) ? 'head' : '')}</select></label>`).join('')}</div>` : note(`ยังไม่มี${KIND[k]}ในเทอมนี้`, 'info', 'warn'); }).join('') : note('ยังไม่มีอาคารหรือเขต นำเข้าก่อน', 'info', 'warn')}`,
      onSubmit: async (v, f) => { const rows = $$('[data-g]', f).filter((s) => s.value).map((s) => { const [kind, grp] = s.dataset.g.split('|'); return { role: s.value, kind, grp }; }); if (M.tk_admin ? v.admin === '1' : has('admin')) rows.push({ role: 'admin' });
        await rpc('fs_team_save', { p_term: S.term, p_user: u.user_id, p_rows: rows }); UI.toast('บันทึกหน้าที่แล้ว', 'ok'); again(); } }); };
    const ts = S.terms.filter((t) => t.status !== 'closed');   // a draft term can get its team before it is opened
    setPage(T, head(T, `${termName(term)}${term.status === 'draft' ? ' (ร่าง ยังไม่เปิดใช้)' : ''} · หัวหน้าต้องเป็นบุคลากร · ตั้งใหม่ทุกเทอม`, ts.length > 1 ? `<select class="select" id="fs-t" aria-label="เทอม">${ts.map((t) => opt(t.id, termName(t), S.term)).join('')}</select>` : '') + `<div class="card"><div class="card-head"><h3>${icon('user-plus')} เพิ่มคน</h3></div><div class="card-body"><form class="fs-find" id="fs-q"><input class="input" name="q" required minlength="2" maxlength="60" placeholder="ชื่อครู หรือรหัสนักเรียน 5 หลัก" aria-label="ชื่อครู หรือรหัสนักเรียน 5 หลัก"><button class="btn primary" type="submit">${icon('search', 'i16')}ค้นหา</button></form><div id="fs-hits"></div></div></div>
      <div class="card"><div class="card-head"><h3>${icon('users')} ทีมงาน ${ppl.size} คน</h3></div><div class="card-body">${ppl.size ? [...ppl.values()].map((u) => `<div class="fs-row"><div class="grow"><b>${esc(u.name)}</b> ${u.student ? '<span class="badge b-info">นักเรียน</span>' : ''}<div class="fs-bs">${u.rows.map((m) => `<span class="badge ${m.role === 'admin' ? 'b-navy' : m.role === 'head' ? 'b-success' : 'b-neutral'}">${m.role === 'admin' ? 'ผู้ดูแล 5ส.' : (m.role === 'head' ? 'หัวหน้า' + (m.kind === 'room' ? '' : ' ') : 'ผู้ตรวจ ') + esc(m.grp)}</span>`).join('')}</div></div><button type="button" class="btn secondary" data-u="${esc(u.user_id)}">${icon('pencil', 'i16')}แก้หน้าที่</button></div>`).join('') : UI.empty('ยังไม่มีทีมงาน', 'users')}</div></div>`);
    if ($('#fs-t')) $('#fs-t').addEventListener('change', (e) => go('5s/team', { t: e.target.value }));
    $$('[data-u]').forEach((b) => b.addEventListener('click', () => form(ppl.get(b.dataset.u))));
    $('#fs-q').addEventListener('submit', async (e) => {
      e.preventDefault(); const box = $('#fs-hits'), b = $('button', e.target); b.disabled = true;
      try {
        const l = await rpc('fs_find', { p_q: e.target.q.value.trim() });
        box.innerHTML = l.length ? l.map((x, i) => `<div class="fs-row"><div class="grow"><b>${esc(x.name)}</b><small class="muted">${esc(x.hint || '')}</small></div>${x.user_id ? `<button type="button" class="btn secondary" data-h="${i}">เลือก</button>` : ''}</div>${x.user_id ? '' : note(`นักเรียนต้องเข้าระบบที่<a href="${SL}" target="_blank" rel="noopener">หน้านักเรียนของ Student Life</a> อย่างน้อย 1 ครั้งก่อน`, 'info', 'warn')}`).join('') : '<p class="muted">ไม่พบ ลองพิมพ์ชื่อบางส่วน หรือรหัสนักเรียนครบ 5 หลัก</p>';
        UI.refreshIcons();
        $$('[data-h]', box).forEach((h) => h.addEventListener('click', () => { const x = l[h.dataset.h]; form(ppl.get(x.user_id) || { user_id: x.user_id, name: x.name, student: x.kind === 'student', rows: [] }); }));
      } catch (er) { fail(er); } b.disabled = false;
    });
  }

  /* ---- shell ---- */
  function menu() {
    const it = (h, ic, l, ok = true) => (ok ? [[h, ic, l]] : []);
    if (!M || !M.on) return it('5s', 'sparkles', 'ผลการตรวจ');
    // owner, 25 Dec 2026: a student who is not (or no longer) on the team and may not see results gets no 5ส. menu at all
    if (!M.staff && !M.admin && !sees()) return [];
    const h = M.admin || myGroups(true).length > 0;
    return [...it('5s', 'sparkles', 'ผลการตรวจ'), ...it('5s/check', 'clipboard-check', 'ตรวจ', myGroups().length > 0), ...it('5s/confirm', 'check-check', todo && todo.pending ? `ยืนยันผล (${todo.pending})` : 'ยืนยันผล', h),
      ...it('5s/me', 'user-round', 'สรุปของฉัน', M.staff), ...it('5s/report', 'file-spreadsheet', 'รายงาน', h || M.executive), ...it('5s/team', 'users', 'ทีมงาน', M.admin), ...it('5s/setup', 'settings-2', 'ตั้งค่า 5ส.', M.admin)];
  }
  // owner, 25 Dec 2026: "เมื่อครูเพิ่มนักเรียนที่เป็น 5ส. ก็ให้เพิ่มอัตโนมัติ … ออกจากทีมงานก็ให้เมนูหายไป" — called when a fives-team notice arrives
  // (fs_team_save sends it to the student): read the rights again, redraw the menu; a page no longer allowed goes back to ผลการตรวจ
  async function refresh() {
    if (!M) return;
    const sig = () => JSON.stringify(menu().map(([h]) => h)), before = sig();
    try { await load(true); } catch (e) { return; }
    if (sig() === before) return;
    if (window.TK.nav) window.TK.nav();
    const path = location.hash.replace(/^#\/?/, '').split('?')[0];
    if (!/^5s(\/|$)/.test(path) || document.querySelector('#dialog-root').innerHTML) return;
    if (path !== '5s' && !menu().some(([h]) => h === path)) location.replace('#/5s');
    else if (path === '5s') window.TK.render();
  }
  const PAGES = { '': results, check, confirm: confirmPage, me: mePage, report: reportPage, setup: setupPage, team: teamPage };
  async function route(sub, q) {
    const here = location.hash, T = 'กิจกรรม 5ส.';
    try {
      if (!M || Date.now() - mAt >= 60000) { const first = !M; if (first) setPage(T, boxed('<span class="muted">กำลังโหลด…</span>')); await load(); if (location.hash !== here) return; if (first && window.TK.nav) window.TK.nav(); }
      if (!M.on) return setPage(T, boxed(UI.empty('กิจกรรม 5ส. ยังไม่เปิดให้ใช้งาน', 'circle-pause')));
      await (PAGES[sub] || results)(q);
    } catch (e) {
      if (location.hash !== here) return;
      setPage(T, note(`โหลดไม่สำเร็จ: ${esc(e.message)}`, 'triangle-alert', 'warn') + `<button type="button" class="btn primary" id="fs-again">${icon('refresh-cw', 'i16')}ลองอีกครั้ง</button>`);
      $('#fs-again').addEventListener('click', () => { mAt = 0; render(); });
    }
  }
  window.Fives = { menu, route, left, refresh, _test: { parseImport, tablesOf, printHtml, safe, thaiNum, lastDay } };
})();
