/* รับฝากพัสดุ (was พัสดุถึงโรงเรียน, renamed 30 Dec 2026) (Mailroom, owner, 29 Dec 2026: "ทำเป็นหน้าบันทึกง่าย ๆ ให้ป้อมยามหรือธุรการลงรายการแล้วให้ครูเจ้าตัวมากดยืนยันรับของได้ ช่วยลดข้อความขยะในไลน์กลุ่ม").
   Loggers (guards / security heads / central clerk / TK admins) log a parcel with a photo; the teacher gets a bell + push and presses "รับของแล้ว".
   Unknown recipient = way ก: every staff member sees the board and presses "นี่ของฉัน"; a logger confirms. The database decides every right (tk_mail_*).
   Switch: tk_status().mail (undefined = not installed). Routes: #/mail?box=rounds|mine|unknown|expect|all, #/mail/new (ลงรอบพัสดุ, the main mode since 30 Dec 2026), #/mail/one (one parcel).
   Rounds: a logger posts 1–3 photos of the parcel table, every staff member gets one push and looks (tk_mail_round_save / tk_mail_rounds).
   แจ้งรอรับพัสดุสำคัญ: teachers flag a parcel that needs care, loggers press มาถึงแล้ว (tk_mail_expect_*). Lists keep 14 days; old photos are
   removed by a nightly clean-up + this page (logger) deleting the queued files (tk_mail_purge_take / _done). Photos: private bucket tk-mail, <parcel id>/p-<t>.jpg */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s), icon = (n, c) => UI.icon(n, c);
  const sb = () => T().Store.sb;
  const rpc = async (fn, args) => { const { data, error } = await sb().rpc(fn, args || {}); if (error) throw new Error(error.message); return data; };
  const when = (iso) => (iso ? new Date(iso).toLocaleString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) : '');
  const CARRIER = { thaipost: 'ไปรษณีย์ไทย', kerry: 'Kerry', flash: 'Flash', jt: 'J&T', shopee: 'Shopee', lazada: 'Lazada', other: 'อื่น ๆ' };
  const KIND = { box: ['กล่อง', 'package'], envelope: ['ซองเอกสาร', 'mail'], official: ['หนังสือราชการ', 'file-text'], other: ['อื่น ๆ', 'shapes'] };
  const PLACE = { guard: 'ป้อมยาม', office: 'ห้องธุรการ' };
  const ST = { waiting: ['รอรับ', 'b-warning'], received: ['รับแล้ว', 'b-success'], handed: ['ส่งมอบแล้ว', 'b-success'], returned: ['ส่งคืน', 'b-neutral'] };
  const EXK = { urgent: 'ของด่วน', official: 'พัสดุราชการ', fresh: 'ของสด', fragile: 'ของแตกง่าย', proxy: 'ฝากรับแทน' };
  const EXS = { open: ['รอของมา', 'b-warning'], arrived: ['มาถึงแล้ว', 'b-info'], done: ['รับแล้ว', 'b-success'], cancelled: ['ยกเลิก', 'b-neutral'] };
  const M = window.Mail = { me: null, lists: {} };

  M.on = () => { const s = T().Store.tk; return !!(s && s.mail !== undefined) && !T().hid('mail'); };
  M.loadMe = async () => { try { M.me = (await rpc('tk_mail_me')) || null; } catch (e) { M.me = null; } return M.me; };
  M.ok = () => !!(M.on() && M.me && M.me.on);
  M.logger = () => !!(M.me && M.me.logger);
  M.staff = () => !!(M.me && M.me.staff);
  M.waitN = () => (M.me ? (M.me.mine || 0) + (M.me.my_arrived || 0) + (M.logger() ? (M.me.claims || 0) + (M.me.expect || 0) : 0) : 0);
  const exN = () => (M.me ? (M.logger() ? M.me.expect || 0 : 0) + (M.me.my_arrived || 0) : 0);
  M.menu = () => [['mail?box=rounds', 'image', 'รอบพัสดุ'], ...(M.staff() ? [['mail?box=mine', 'package-open', 'พัสดุของฉัน' + (M.me.mine ? ` (${M.me.mine})` : '')]] : []),
    ['mail?box=unknown', 'package-search', 'พัสดุไม่ทราบผู้รับ' + (M.me && M.me.unknown ? ` (${M.me.unknown})` : '')],
    ['mail?box=expect', 'triangle-alert', 'พัสดุสำคัญ' + (exN() ? ` (${exN()})` : '')],
    ...(M.logger() ? [['mail/new', 'package-plus', 'แจ้งพัสดุเข้า'], ['mail/one', 'package', 'ลงทีละชิ้น'], ['mail?box=all', 'boxes', 'พัสดุทั้งหมด' + (M.me.waiting ? ` (${M.me.waiting})` : '')]] : [])];
  // bell lines: my parcels waiting + (loggers) owners who said "นี่ของฉัน"
  M.bellLines = () => (M.ok() ? [
    ...(M.me.my_arrived ? [{ href: '#/mail?box=expect', ic: 'triangle-alert', mod: 'พัสดุ', st: 'มาถึงแล้ว', text: `พัสดุสำคัญที่คุณแจ้งไว้มาถึงแล้ว ${M.me.my_arrived} รายการ` }] : []),
    ...(M.logger() && M.me.expect ? [{ href: '#/mail?box=expect', ic: 'triangle-alert', mod: 'พัสดุ', st: 'รอของมา', text: `ครูแจ้งรอรับพัสดุสำคัญ ${M.me.expect} รายการ · ใส่ใจเป็นพิเศษเมื่อของมาถึง` }] : []),
    ...(M.me.mine ? [{ href: '#/mail', ic: 'package-open', mod: 'พัสดุ', st: 'รอรับ', text: `มีพัสดุรอคุณรับ ${M.me.mine} ชิ้น · กดรับของแล้วเมื่อได้รับ` }] : []),
    ...(M.logger() && M.me.claims ? [{ href: '#/mail?box=unknown', ic: 'package-search', mod: 'พัสดุ', st: 'รอยืนยัน', text: `ครูแจ้งเป็นเจ้าของพัสดุ ${M.me.claims} ชิ้น · ตรวจแล้วกดยืนยัน` }] : [])] : []);
  // a parcel notice: new counts; the list page redraws, never the logging form or an open dialog / field being typed in
  M.onNotice = () => { M.lists = {}; M.loadMe().then(() => { if (T().nav) T().nav(); if (/^#\/mail(\?|$)/.test(location.hash) && !document.querySelector('#dialog-root .scrim') && !(document.activeElement && /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName))) T().render(); }); };

  /* photos: signed links (60 min, reused 50) */
  const urls = new Map();
  async function fillPics(root) {
    const els = [...root.querySelectorAll('img[data-mlp]')]; if (!els.length) return;
    const fresh = (p) => { const c = urls.get(p); return c && Date.now() - c.at < 3e6; };
    const need = [...new Set(els.map((e) => e.dataset.mlp))].filter((p) => !fresh(p));
    if (need.length) {
      const { data } = await sb().storage.from('tk-mail').createSignedUrls(need, 3600);
      const now = Date.now(); const got = Object.fromEntries((data || []).filter((d) => d.signedUrl).map((d) => [d.path, d.signedUrl]));
      need.forEach((p) => urls.set(p, { url: got[p] || '', at: now }));
    }
    els.forEach((e) => { const c = urls.get(e.dataset.mlp); if (c && c.url) e.src = c.url; else e.closest('.ml-pic').classList.add('none'); });
  }
  const pic = (x) => (x.photo ? `<button type="button" class="ml-pic" data-ml-big="${esc(x.photo)}" aria-label="ดูรูปพัสดุ"><img alt="" loading="lazy" data-mlp="${esc(x.photo)}"></button>`
    : `<span class="ml-pic none">${icon((KIND[x.kind] || KIND.other)[1])}</span>`);

  async function list(box, force) {
    const c = M.lists[box];
    if (!force && c && Date.now() - c.at < 30000) return c.list;
    const l = (await rpc('tk_mail_list', { p_box: box })) || [];
    M.lists[box] = { at: Date.now(), list: l };
    return l;
  }

  function item(x, box) {
    const k = KIND[x.kind] || KIND.other, st = ST[x.status] || [x.status, 'b-neutral'];
    const acts = [];
    if (x.status === 'waiting') {
      if (x.mine && M.staff()) acts.push(`<button type="button" class="btn primary" data-ml="receive" data-id="${esc(x.id)}">${icon('check')}รับของแล้ว</button>`);
      if (!x.to_user && M.staff() && box === 'unknown') {
        if (x.claim_mine) acts.push(`<button type="button" class="btn secondary" data-ml="unclaim" data-id="${esc(x.id)}">${icon('undo-2')}ไม่ใช่ของฉัน</button>`);
        else if (!x.claim_name) acts.push(`<button type="button" class="btn blue" data-ml="claim" data-id="${esc(x.id)}">${icon('hand')}นี่ของฉัน</button>`);
      }
      if (M.logger()) {
        if (!x.to_user && x.claim_name) acts.push(`<button type="button" class="btn green" data-ml="assign" data-id="${esc(x.id)}">${icon('user-check')}ยืนยันเป็นของ ${esc(x.claim_name)}</button>`);
        if (!x.to_user) acts.push(`<button type="button" class="btn secondary" data-ml="pick" data-id="${esc(x.id)}">${icon('user-search')}ระบุผู้รับ</button>`);
        acts.push(`<button type="button" class="btn secondary" data-ml="hand" data-id="${esc(x.id)}">${icon('hand-helping')}ส่งมอบแล้ว</button>`);
        acts.push(`<button type="button" class="btn ghost" data-ml="return" data-id="${esc(x.id)}">${icon('undo-2')}ส่งคืน</button>`);
      }
    }
    const done = x.status === 'received' ? `รับแล้ว ${when(x.done_at)}` : x.status === 'handed' ? `ส่งมอบให้ ${x.receiver || ''} ${when(x.done_at)}` : x.status === 'returned' ? `ส่งคืน ${when(x.done_at)} · ${x.done_note || ''}` : '';
    return `<div class="ml-item">${pic(x)}<div class="ml-txt"><div class="ml-top"><b>${esc(x.to_name)}</b><span class="badge ${st[1]}">${esc(st[0])}</span></div>
      <div class="muted small">${icon(k[1], 'i16')}${esc(k[0])} · ${esc(CARRIER[x.carrier] || x.carrier)} · รับไว้ที่${esc(PLACE[x.place] || x.place)} · ${esc(when(x.created_at))}</div>
      ${x.note ? `<div class="small">${esc(x.note)}</div>` : ''}
      ${!x.to_user && x.claim_name ? `<div class="small ml-claim">${icon('hand', 'i16')}${x.claim_mine ? 'คุณแจ้งว่าเป็นเจ้าของแล้ว · รอเจ้าหน้าที่ยืนยัน' : `มีผู้แจ้งเป็นเจ้าของ: ${esc(x.claim_name)}`}</div>` : ''}
      ${done ? `<div class="small muted">${esc(done)}</div>` : ''}
      ${acts.length ? `<div class="ml-acts">${acts.join('')}</div>` : ''}</div></div>`;
  }

  async function page(q) {
    const box = ['rounds', 'mine', 'unknown', 'expect', 'all'].includes(q.get('box')) ? q.get('box') : 'rounds';
    if (M.logger()) purge();
    if (box === 'rounds' || box === 'expect') return extraPage(box);
    const at = location.hash, TITLE = 'รับฝากพัสดุ';
    if (!M.lists[box]) T().setPage(TITLE, '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
    let l;
    try { l = await list(box); } catch (e) { if (location.hash === at) T().setPage(TITLE, `<div class="notice warn">${esc(e.message)}</div>`); return; }
    if (location.hash !== at) return;
    const f = ['waiting', 'done'].includes(q.get('f')) ? q.get('f') : '';
    const shownL = box === 'all' && f ? l.filter((x) => (f === 'waiting' ? x.status === 'waiting' : x.status !== 'waiting')) : l;
    const tabs = TABS();
    let sum = '';
    if (box === 'all') {
      const ym = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Bangkok' }).format(new Date()).slice(0, 7);
      const month = l.filter((x) => Date.now() - new Date(x.created_at) < 14 * 864e5); void ym;
      const closed = l.filter((x) => x.done_at && x.status !== 'returned');
      const avgH = closed.length ? closed.reduce((s, x) => s + (new Date(x.done_at) - new Date(x.created_at)), 0) / closed.length / 36e5 : null;
      const st = (tone, label, n, href) => `<a class="svc-st ${tone}" href="${href}"><span>${esc(label)}</span><b>${esc(String(n))}</b></a>`;
      sum = `<div class="rp-sts">${st('orange', 'รอรับ', l.filter((x) => x.status === 'waiting').length, '#/mail?box=all&f=waiting')}${st('purple', 'ไม่ทราบผู้รับ', l.filter((x) => x.status === 'waiting' && !x.to_user).length, '#/mail?box=unknown')}
        ${st('blue', 'ลงรายการ 14 วัน', month.length, '#/mail?box=all')}${st('green', 'เวลารับเฉลี่ย', avgH === null ? '–' : avgH < 24 ? avgH.toFixed(1) + ' ชม.' : (avgH / 24).toFixed(1) + ' วัน', '#/mail?box=all&f=done')}</div>`;
    }
    const head = `<div class="svc-dh"><div><h2>${TITLE}</h2><p class="muted">${box === 'unknown' ? 'พัสดุที่ไม่ทราบผู้รับ · ถ้าเป็นของคุณ กด "นี่ของฉัน" แล้วเจ้าหน้าที่จะยืนยัน' : box === 'mine' ? 'พัสดุที่ส่งถึงคุณ · รับได้ที่ป้อมยาม / ห้องธุรการ แล้วกด "รับของแล้ว"' : 'พัสดุทั้งหมด 60 วันล่าสุด และที่ยังรอรับ'}</p></div>
      ${M.logger() ? `<div class="actions"><a class="btn primary" href="#/mail/new">${icon('package-plus')}แจ้งพัสดุเข้า</a></div>` : ''}</div>`;
    const tabsH = tabsHtml(box); void tabs;
    const fil = box === 'all' ? `<div class="chips" style="margin:10px 0">${[['', 'ทั้งหมด'], ['waiting', 'รอรับ'], ['done', 'ปิดแล้ว']].map(([k, label]) => `<a class="chip ${f === k ? 'on' : ''}" href="#/mail?box=all${k ? '&f=' + k : ''}">${esc(label)}</a>`).join('')}</div>` : '';
    T().setPage(TITLE, `${head}${sum}${tabsH}${fil}<div class="card"><div class="card-body ml-list">${shownL.length ? shownL.slice(0, 300).map((x) => item(x, box)).join('')
      : UI.empty(box === 'mine' ? 'ไม่มีพัสดุถึงคุณ' : box === 'unknown' ? 'ไม่มีพัสดุที่ไม่ทราบผู้รับ' : 'ยังไม่มีรายการ', 'package')}</div></div>`);
    const root = document.getElementById('content');
    root.querySelectorAll('[data-ml-big]').forEach((b) => b.addEventListener('click', () => {
      const c = urls.get(b.dataset.mlBig); if (!c || !c.url) return;
      UI.dialog({ title: 'รูปพัสดุ', body: `<img class="ml-big" alt="รูปพัสดุ" src="${esc(c.url)}">`, cancelLabel: 'ปิด' });
    }));
    root.querySelectorAll('[data-ml]').forEach((b) => b.addEventListener('click', () => act(b, l.find((x) => x.id === b.dataset.id), box)));
    fillPics(root).catch(() => {});
  }

  async function act(btn, x, box) {
    if (!x) return;
    const a = btn.dataset.ml, after = async (msg) => { UI.toast(msg, 'success'); M.lists = {}; await M.loadMe(); T().nav(); T().render(); };
    const run = async (action, p) => { await rpc('tk_mail_action', { p_id: x.id, p_action: action, p: p || {} }); };
    try {
      if (a === 'receive') { if (await UI.confirm(`ยืนยันว่าได้รับพัสดุ (${(KIND[x.kind] || KIND.other)[0]} · ${CARRIER[x.carrier] || ''}) แล้ว?`, { title: 'รับของแล้ว', ok: 'รับของแล้ว', run: () => run('receive') })) await after('บันทึกว่ารับของแล้ว'); return; }
      if (a === 'claim') { if (await UI.confirm(`แจ้งว่าพัสดุ "${x.to_name}" เป็นของคุณ? เจ้าหน้าที่จะตรวจและยืนยันก่อนส่งมอบ`, { title: 'นี่ของฉัน', ok: 'แจ้งเป็นเจ้าของ', run: () => run('claim') })) await after('แจ้งแล้ว รอเจ้าหน้าที่ยืนยัน'); return; }
      if (a === 'unclaim') { if (await UI.confirm('ยกเลิกการแจ้งว่าเป็นเจ้าของพัสดุชิ้นนี้?', { title: 'ไม่ใช่ของฉัน', ok: 'ยกเลิกการแจ้ง', run: () => run('unclaim') })) await after('ยกเลิกการแจ้งแล้ว'); return; }
      if (a === 'assign') { if (await UI.confirm(`ยืนยันว่าพัสดุนี้เป็นของ ${x.claim_name}? ระบบจะแจ้งเตือนให้มารับ`, { title: 'ยืนยันผู้รับ', ok: 'ยืนยัน', run: () => run('assign') })) await after('ยืนยันผู้รับแล้ว'); return; }
      if (a === 'pick') return pickDialog((u) => run('assign', { user: u.id }).then(() => after('ระบุผู้รับแล้ว · แจ้งเตือนครูแล้ว')));
      if (a === 'hand' || a === 'return') {
        UI.dialog({ title: a === 'hand' ? 'ส่งมอบพัสดุ' : 'ส่งคืนพัสดุ', submitLabel: a === 'hand' ? 'บันทึกส่งมอบ' : 'บันทึกส่งคืน',
          body: `<p class="muted">${esc(x.to_name)} · ${esc((KIND[x.kind] || KIND.other)[0])} · ${esc(CARRIER[x.carrier] || '')}</p>
            <div class="field"><label>${a === 'hand' ? 'ชื่อผู้มารับ' : 'เหตุผลที่ส่งคืน'} <span class="req">*</span></label><input class="input" name="text" required maxlength="120" value="${a === 'hand' && x.to_user ? esc(x.to_name) : ''}"></div>`,
          onSubmit: async (d) => { await run(a, { text: d.text }); M.lists = {}; await M.loadMe(); T().nav(); setTimeout(() => T().render(), 0); } });
      }
    } catch (e) { UI.toast(e.message, 'error'); }
  }

  // recipient picker (loggers): names only, 20 at a time (tk_mail_people)
  function pickInput(root, onPick) {
    const inp = root.querySelector('#ml-q'), out = root.querySelector('#ml-res');
    let t = 0, seq = 0;
    inp.addEventListener('input', () => {
      clearTimeout(t);
      t = setTimeout(async () => {
        const v = inp.value.trim(), my = ++seq;
        if (v.length < 2) { out.innerHTML = ''; return; }
        try {
          const l = (await rpc('tk_mail_people', { p_q: v })) || [];
          if (my !== seq) return;
          out.innerHTML = l.length ? l.map((u) => `<button type="button" class="ml-res" data-u="${esc(u.id)}">${icon('user', 'i16')}${esc(u.name)}</button>`).join('') : '<div class="muted small">ไม่พบชื่อ</div>';
          out.querySelectorAll('[data-u]').forEach((b) => b.addEventListener('click', () => onPick(l.find((u) => u.id === b.dataset.u))));
          UI.refreshIcons();
        } catch (e) { out.innerHTML = `<div class="muted small">${esc(e.message)}</div>`; }
      }, 300);
    });
  }
  function pickDialog(onDone) {
    const d = UI.dialog({ title: 'ระบุครูผู้รับ', body: `<div class="field"><label>ค้นหาชื่อครู / บุคลากร</label><input class="input" id="ml-q" autocomplete="off" placeholder="พิมพ์อย่างน้อย 2 ตัวอักษร"></div><div id="ml-res" class="ml-resl"></div>`, cancelLabel: 'ปิด' });
    pickInput(d.form, async (u) => { try { await onDone(u); d.close(); } catch (e) { UI.toast(e.message, 'error'); } });
  }

  /* logging form (loggers): photo, recipient or the name on the box, carrier, kind, place; the form clears for the next parcel */
  let last = { carrier: 'thaipost', place: '' };
  function newPage() {
    const TITLE = 'ลงพัสดุทีละชิ้น';
    if (!M.logger()) return T().setPage(TITLE, `<div class="card"><div class="card-body">${UI.empty('เฉพาะเจ้าหน้าที่ป้อมยาม / ธุรการ', 'lock')}</div></div>`);
    const place = last.place || (T().Store.has && T().Store.has('clerk') ? 'office' : 'guard');
    const radios = (name, map, cur) => `<div class="chips">${Object.entries(map).map(([k, v]) => `<label class="chip"><input type="radio" name="${name}" value="${k}" ${k === cur ? 'checked' : ''}> ${esc(Array.isArray(v) ? v[0] : v)}</label>`).join('')}</div>`;
    T().setPage(TITLE, `<div class="svc-dh"><div><h2>${TITLE}</h2><p class="muted">ถ่ายรูปกล่อง เลือกครูผู้รับ แล้วบันทึก · ระบบแจ้งเตือนครูเอง ไม่ต้องส่งรูปในไลน์กลุ่ม</p></div>
      <div class="actions"><a class="btn secondary" href="#/mail?box=all">${icon('boxes')}พัสดุทั้งหมด</a></div></div>
      <div class="card"><div class="card-body"><form id="ml-f" class="form-grid" novalidate>
        <div class="field full"><label>รูปพัสดุ</label><label class="ml-cam"><input type="file" accept="image/*" capture="environment" id="ml-photo" hidden><span id="ml-prev">${icon('camera')}<span>แตะเพื่อถ่ายรูป / เลือกรูป</span></span></label></div>
        <div class="field full"><label>ผู้รับ <span class="req">*</span></label>
          <div class="chips"><label class="chip"><input type="radio" name="who" value="staff" checked> ครู / บุคลากร</label><label class="chip"><input type="radio" name="who" value="unknown"> ไม่ทราบผู้รับ</label></div></div>
        <div class="field full" data-who="staff"><div id="ml-chosen" class="ml-chosen" hidden></div><input class="input" id="ml-q" autocomplete="off" placeholder="พิมพ์ชื่อครูอย่างน้อย 2 ตัวอักษร"><div id="ml-res" class="ml-resl"></div></div>
        <div class="field full" data-who="unknown" hidden><label>ชื่อที่เขียนบนกล่อง <span class="req">*</span></label><input class="input" name="to_name" maxlength="120" placeholder="เช่น ครูสมชาย ม.3"></div>
        <div class="field full"><label>บริษัทขนส่ง</label>${radios('carrier', CARRIER, last.carrier)}</div>
        <div class="field full"><label>ชนิด</label>${radios('kind', KIND, 'box')}</div>
        <div class="field full"><label>รับไว้ที่</label>${radios('place', PLACE, place)}</div>
        <div class="field full"><label>หมายเหตุ</label><input class="input" name="note" maxlength="300" placeholder="เช่น กล่องใหญ่ 2 ชิ้น / ของสด"></div>
        <div class="field full"><button type="submit" class="btn primary" id="ml-save">${icon('save')}บันทึกและแจ้งเตือนครู</button></div>
      </form></div></div>`);
    const f = document.getElementById('ml-f');
    let photo = null, to = null;
    const chosen = f.querySelector('#ml-chosen'), q = f.querySelector('#ml-q');
    const setTo = (u) => {
      to = u; f.querySelector('#ml-res').innerHTML = '';
      chosen.hidden = !u; q.hidden = !!u; q.value = '';
      chosen.innerHTML = u ? `${icon('user-check', 'i16')}<b>${esc(u.name)}</b><button type="button" class="btn ghost sm" id="ml-clear" aria-label="เปลี่ยนผู้รับ">${icon('x', 'i16')}</button>` : '';
      if (u) chosen.querySelector('#ml-clear').addEventListener('click', () => setTo(null));
      UI.refreshIcons();
    };
    pickInput(f, setTo);
    f.querySelectorAll('input[name=who]').forEach((r) => r.addEventListener('change', () => f.querySelectorAll('[data-who]').forEach((el) => { el.hidden = el.dataset.who !== f.elements.who.value; })));
    f.querySelector('#ml-photo').addEventListener('change', async (e) => {
      const file = e.target.files[0], pv = f.querySelector('#ml-prev'); if (!file) return;
      try { photo = await UI.shrinkImage(file, 1600, 0.82); pv.innerHTML = `<img alt="รูปพัสดุ" src="${URL.createObjectURL(photo)}">`; }
      catch (err) { photo = null; UI.toast(err.message, 'error'); }
    });
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const btn = f.querySelector('#ml-save'), unknown = f.elements.who.value === 'unknown', name = (f.elements.to_name.value || '').trim();
      if (!unknown && !to) { UI.toast('เลือกครูผู้รับ หรือเลือก "ไม่ทราบผู้รับ"', 'error'); q.focus(); return; }
      if (unknown && !name) { UI.toast('พิมพ์ชื่อที่เขียนบนกล่อง', 'error'); f.elements.to_name.focus(); return; }
      const id = crypto.randomUUID();
      btn.disabled = true; UI.busyOn(btn);
      try {
        let path = '';
        if (photo) {
          path = `${id}/p-${Date.now()}.jpg`;
          const { error } = await sb().storage.from('tk-mail').upload(path, photo, { contentType: 'image/jpeg' });
          if (error) throw new Error('อัปโหลดรูปไม่สำเร็จ: ' + error.message);
        }
        await rpc('tk_mail_save', { p: { id, to_user: unknown ? '' : to.id, to_name: unknown ? name : '', carrier: f.elements.carrier.value, kind: f.elements.kind.value, place: f.elements.place.value, photo: path, note: f.elements.note.value } });
        last = { carrier: f.elements.carrier.value, place: f.elements.place.value };
        await UI.doneTick(btn);
        UI.toast(unknown ? 'บันทึกแล้ว · ขึ้นในรายการพัสดุไม่ทราบผู้รับ' : `บันทึกแล้ว · แจ้งเตือน ${to.name} แล้ว`, 'success');
        M.lists = {}; M.loadMe().then(() => T().nav());
        newPage();   // a clean form for the next parcel
      } catch (err) { UI.busyOff(btn, false); btn.disabled = false; UI.toast(err.message, 'error'); }
    });
  }

  const TABS = () => [['rounds', 'รอบพัสดุ'], ...(M.staff() ? [['mine', 'พัสดุของฉัน']] : []), ['unknown', 'ไม่ทราบผู้รับ'], ['expect', 'พัสดุสำคัญ'], ...(M.logger() ? [['all', 'ทั้งหมด']] : [])];
  const tabsHtml = (box) => `<div class="tabs">${TABS().map(([k, label]) => `<button type="button" class="tab ${k === box ? 'active' : ''}" data-href="#/mail?box=${k}">${esc(label)}</button>`).join('')}</div>`;

  /* old files the nightly clean-up queued (rounds > 14 days, photos of closed parcels): a logger's page removes them, at most every 10 minutes */
  let purgeAt = 0;
  async function purge() {
    if (Date.now() - purgeAt < 6e5) return; purgeAt = Date.now();
    try {
      const paths = (await rpc('tk_mail_purge_take')) || []; if (!paths.length) return;
      await sb().storage.from('tk-mail').remove(paths);
      await rpc('tk_mail_purge_done', { p_paths: paths });
    } catch (e) { /* tried again later */ }
  }

  /* รอบพัสดุ + พัสดุสำคัญ */
  async function extraPage(box) {
    const at = location.hash, TITLE = 'รับฝากพัสดุ', key = box;
    if (!M.lists[key]) T().setPage(TITLE, '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
    let l;
    try {
      const c = M.lists[key];
      if (c && Date.now() - c.at < 30000) l = c.list;
      else { l = (await rpc(box === 'rounds' ? 'tk_mail_rounds' : 'tk_mail_expect_list')) || []; M.lists[key] = { at: Date.now(), list: l }; }
    } catch (e) { if (location.hash === at) T().setPage(TITLE, `<div class="notice warn">${esc(e.message)}</div>`); return; }
    if (location.hash !== at) return;
    const acts = [M.logger() ? `<a class="btn primary" href="#/mail/new">${icon('camera')}ลงรอบพัสดุ</a>` : '',
      M.staff() ? `<button type="button" class="btn amber" data-ex-new>${icon('triangle-alert')}แจ้งรอรับพัสดุสำคัญ</button>` : ''].join('');
    const intro = box === 'rounds' ? 'รูปโต๊ะวางพัสดุแต่ละรอบ (เก็บไว้ 14 วัน) · ซูมดูว่ามีกล่องของคุณไหม แล้วมารับที่ป้อมยาม / ห้องธุรการ'
      : M.logger() ? 'พัสดุที่ครูแจ้งให้ใส่ใจเป็นพิเศษ · เมื่อของมาถึงกด "มาถึงแล้ว" ระบบแจ้งครูให้' : 'แจ้งไว้เมื่อสั่งของด่วน พัสดุราชการ ของสด ของแตกง่าย หรือฝากรับแทน · เจ้าหน้าที่จะแจ้งเมื่อของมาถึง';
    const head = `<div class="svc-dh"><div><h2>${TITLE}</h2><p class="muted">${esc(intro)}</p></div>${acts ? `<div class="actions">${acts}</div>` : ''}</div>`;
    const body = box === 'rounds'
      ? (l.length ? `<div class="ml-rounds">${l.map((r) => `<div class="card ml-round"><div class="card-head"><h3>${icon('package-open')} ${esc(r.label)}</h3><span class="muted small">${esc(when(r.created_at))}</span></div><div class="card-body">
          <div class="ml-rpics">${(r.photos || []).map((p) => `<button type="button" class="ml-pic ml-rpic" data-ml-big="${esc(p)}" aria-label="ซูมดูรูปโต๊ะวางพัสดุ"><img alt="" loading="lazy" data-mlp="${esc(p)}"></button>`).join('')}</div>
          ${r.note ? `<div class="small">${esc(r.note)}</div>` : ''}<div class="muted small">ลงโดย ${esc(r.by_name || '')}</div>
          ${r.mine && Date.now() - new Date(r.created_at) < 864e5 ? `<div class="ml-acts"><button type="button" class="btn ghost sm" data-rd="${esc(r.id)}">${icon('trash-2', 'i16')}ลบรอบนี้</button></div>` : ''}</div></div>`).join('')}</div>`
        : `<div class="card"><div class="card-body">${UI.empty('ยังไม่มีรอบพัสดุใน 14 วัน', 'package-open')}</div></div>`)
      : `<div class="card"><div class="card-body ml-list">${l.length ? l.map((x) => { const st = EXS[x.status] || [x.status, 'b-neutral'], a = [];
          if (M.logger() && x.status === 'open') a.push(`<button type="button" class="btn blue" data-ex="arrived" data-id="${esc(x.id)}">${icon('package-open')}มาถึงแล้ว</button>`);
          if ((x.mine || M.logger()) && ['open', 'arrived'].includes(x.status)) a.push(`<button type="button" class="btn secondary" data-ex="done" data-id="${esc(x.id)}">${icon('check')}รับของแล้ว</button>`);
          if (x.mine && x.status === 'open') a.push(`<button type="button" class="btn ghost" data-ex="cancel" data-id="${esc(x.id)}">${icon('x')}ยกเลิก</button>`);
          return `<div class="ml-item"><span class="ml-pic none">${icon('triangle-alert')}</span><div class="ml-txt"><div class="ml-top"><b>${esc(EXK[x.kind] || x.kind)}${x.mine ? '' : ' · ' + esc(x.user_name || '')}</b><span class="badge ${st[1]}">${esc(st[0])}</span></div>
            <div class="small">${esc(x.detail)}</div>${x.for_name ? `<div class="small muted">ฝากรับแทน: ${esc(x.for_name)}</div>` : ''}
            <div class="muted small">แจ้งเมื่อ ${esc(when(x.created_at))}${x.arrived_at ? ` · มาถึง ${esc(when(x.arrived_at))} (${esc(x.arrived_name || '')})` : ''}</div>
            ${a.length ? `<div class="ml-acts">${a.join('')}</div>` : ''}</div></div>`; }).join('')
          : UI.empty(M.logger() ? 'ไม่มีพัสดุสำคัญที่ครูแจ้งไว้' : 'คุณยังไม่ได้แจ้งพัสดุสำคัญ', 'triangle-alert')}</div></div>`;
    T().setPage(TITLE, `${head}${tabsHtml(box)}${body}`);
    const root = document.getElementById('content');
    root.querySelectorAll('[data-ml-big]').forEach((b) => b.addEventListener('click', () => {
      const c = urls.get(b.dataset.mlBig); if (!c || !c.url) return;
      UI.dialog({ title: 'รูปโต๊ะวางพัสดุ', body: `<img class="ml-big" alt="รูปพัสดุ" src="${esc(c.url)}">`, cancelLabel: 'ปิด' });
    }));
    const again = () => { M.lists = {}; M.loadMe().then(() => { T().nav(); T().render(); }); };
    root.querySelectorAll('[data-rd]').forEach((b) => b.addEventListener('click', () => UI.confirm('ลบรอบพัสดุนี้? รูปจะหายจากหน้าครู', { title: 'ลบรอบพัสดุ', ok: 'ลบ', tone: 'danger',
      run: async () => { await rpc('tk_mail_round_delete', { p_id: b.dataset.rd }); again(); } })));
    root.querySelectorAll('[data-ex]').forEach((b) => b.addEventListener('click', async () => {
      const a = b.dataset.ex, txt = { arrived: ['พัสดุสำคัญนี้มาถึงแล้ว? ระบบจะแจ้งครูผู้แจ้ง', 'มาถึงแล้ว'], done: ['ได้รับพัสดุนี้แล้ว?', 'รับของแล้ว'], cancel: ['ยกเลิกการแจ้งรอรับพัสดุนี้?', 'ยกเลิกการแจ้ง'] }[a];
      UI.confirm(txt[0], { title: txt[1], ok: txt[1], tone: a === 'cancel' ? 'warn' : 'info', run: async () => { await rpc('tk_mail_expect_action', { p_id: b.dataset.id, p_action: a }); UI.toast('บันทึกแล้ว', 'success'); again(); } });
    }));
    const nb = root.querySelector('[data-ex-new]'); if (nb) nb.addEventListener('click', expectDialog);
    fillPics(root).catch(() => {});
  }

  function expectDialog() {
    const d = UI.dialog({ title: 'แจ้งรอรับพัสดุสำคัญ', submitLabel: 'แจ้งเจ้าหน้าที่',
      body: `<p class="muted small">ใช้เฉพาะพัสดุที่ต้องใส่ใจเป็นพิเศษ · เจ้าหน้าที่ป้อมยาม / ธุรการเห็นรายการนี้ และแจ้งคุณเมื่อของมาถึง</p>
        <div class="field full"><label>ประเภท <span class="req">*</span></label><div class="chips">${Object.entries(EXK).map(([k, v], i) => `<label class="chip"><input type="radio" name="kind" value="${k}" ${i ? '' : 'checked'}> ${esc(v)}</label>`).join('')}</div></div>
        <div class="field full"><label>รายละเอียด <span class="req">*</span></label><input class="input" name="detail" required minlength="2" maxlength="300" placeholder="เช่น ข้อสอบจาก สพม. ซองสีน้ำตาล / ผลไม้ 1 ลัง"></div>
        <div class="field full" data-for hidden><label>รับแทนใคร <span class="req">*</span></label><input class="input" name="for_name" maxlength="120" placeholder="ชื่อผู้ฝากให้รับแทน"></div>`,
      onSubmit: async (v) => { await rpc('tk_mail_expect_save', { p: { kind: v.kind, detail: v.detail, for_name: v.kind === 'proxy' ? v.for_name : '' } });
        UI.toast('แจ้งแล้ว · เจ้าหน้าที่จะแจ้งเมื่อของมาถึง', 'success'); M.lists = {}; await M.loadMe(); T().nav(); setTimeout(() => T().render(), 0); } });
    const fr = d.form.querySelector('[data-for]');
    d.form.querySelectorAll('input[name=kind]').forEach((r) => r.addEventListener('change', () => { fr.hidden = d.form.elements.kind.value !== 'proxy'; fr.querySelector('input').required = !fr.hidden; }));
  }

  /* ลงรอบพัสดุ (loggers): 1–3 photos of the table, one press; every teacher gets one notice */
  function roundPage() {
    const TITLE = 'แจ้งพัสดุเข้า';
    if (!M.logger()) return T().setPage(TITLE, `<div class="card"><div class="card-body">${UI.empty('เฉพาะเจ้าหน้าที่ป้อมยาม / ธุรการ', 'lock')}</div></div>`);
    T().setPage(TITLE, `<div class="svc-dh"><div><h2>ลงรอบพัสดุ</h2><p class="muted">ถ่ายรูปโต๊ะวางพัสดุ 1–3 รูป แล้วกดโพสต์ · ครูทุกคนได้แจ้งเตือน "พัสดุรอบนี้มาถึงแล้ว" และเข้ามาซูมดูเอง ไม่ต้องพิมพ์ชื่อหรือเลขพัสดุ</p></div>
      <div class="actions"><a class="btn secondary" href="#/mail/one">${icon('package')}ลงทีละชิ้น</a><a class="btn secondary" href="#/mail?box=expect">${icon('triangle-alert')}พัสดุสำคัญ${M.me.expect ? ` (${M.me.expect})` : ''}</a></div></div>
      <div class="card"><div class="card-body"><form id="mr-f" class="form-grid" novalidate>
        <div class="field full"><label>รูปโต๊ะวางพัสดุ (1–3 รูป) <span class="req">*</span></label><div class="ml-rpics" id="mr-pics"></div>
          <label class="btn blue ml-addpic"><input type="file" accept="image/*" capture="environment" id="mr-photo" hidden>${icon('camera')}<span>ถ่ายรูป / เลือกรูป</span></label></div>
        <div class="field full"><label>หมายเหตุ (ไม่บังคับ)</label><input class="input" name="note" maxlength="300" placeholder="เช่น มีของสด 1 กล่อง วางแยกไว้ในตู้เย็น"></div>
        <div class="field full"><button type="submit" class="btn primary" id="mr-save">${icon('send')}โพสต์รอบพัสดุ</button></div>
      </form></div></div>`);
    const f = document.getElementById('mr-f'), box = f.querySelector('#mr-pics'), inp = f.querySelector('#mr-photo'), add = f.querySelector('.ml-addpic');
    const pics = [];
    const draw = () => {
      box.innerHTML = pics.map((b, i) => `<span class="ml-pic ml-rpic"><img alt="รูปที่ ${i + 1}" src="${URL.createObjectURL(b)}"><button type="button" class="ml-rx" data-rx="${i}" aria-label="เอารูปที่ ${i + 1} ออก">${icon('x', 'i16')}</button></span>`).join('');
      add.hidden = pics.length >= 3; UI.refreshIcons();
      box.querySelectorAll('[data-rx]').forEach((b) => b.addEventListener('click', () => { pics.splice(+b.dataset.rx, 1); draw(); }));
    };
    draw();
    inp.addEventListener('change', async (e) => {
      const file = e.target.files[0]; inp.value = ''; if (!file || pics.length >= 3) return;
      try { pics.push(await UI.shrinkImage(file, 1800, 0.82)); draw(); } catch (err) { UI.toast(err.message, 'error'); }
    });
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const btn = f.querySelector('#mr-save');
      if (!pics.length) { UI.toast('ถ่ายรูปโต๊ะวางพัสดุอย่างน้อย 1 รูป', 'error'); return; }
      const id = crypto.randomUUID();
      btn.disabled = true; UI.busyOn(btn);
      try {
        const paths = [];
        for (let i = 0; i < pics.length; i++) {
          const path = `${id}/round-${i + 1}-${Date.now()}.jpg`;
          const { error } = await sb().storage.from('tk-mail').upload(path, pics[i], { contentType: 'image/jpeg' });
          if (error) throw new Error('อัปโหลดรูปไม่สำเร็จ: ' + error.message);
          paths.push(path);
        }
        await rpc('tk_mail_round_save', { p: { id, photos: paths, note: f.elements.note.value } });
        await UI.doneTick(btn);
        UI.toast('โพสต์รอบพัสดุแล้ว · แจ้งเตือนครูทุกคนแล้ว', 'success');
        M.lists = {}; M.loadMe().then(() => T().nav());
        location.hash = '#/mail?box=rounds';
      } catch (err) { UI.busyOff(btn, false); btn.disabled = false; UI.toast(err.message, 'error'); }
    });
  }

  /* home card "พัสดุรอรับของฉัน" (29 Dec 2026): shown only when tk_mail_me says I have parcels waiting (no request otherwise);
     the list itself (tk_mail_list mine) is asked when the card first comes on screen (repair.js lazyHome), kept 60 s or until the count changes. */
  M.homeShown = () => !!(M.ok() && M.staff() && M.me.mine > 0);
  M.homeStale = () => M.homeShown() && (!M.homeL || Date.now() - M.homeL.at > 60000 || M.homeL.n !== M.me.mine);
  M.loadHome = async () => {
    const n = M.me ? M.me.mine : 0;
    try { const l = await list('mine', true); M.homeL = { at: Date.now(), n, list: l.filter((x) => x.status === 'waiting') }; }
    catch (e) { M.homeL = { at: Date.now(), n, err: e.message, list: [] }; }
  };
  M.homeCard = () => {
    if (!M.homeShown()) return '';
    const H = M.homeL;
    const body = !H ? '<p class="muted">กำลังโหลด…</p>' : H.err ? `<p class="muted">${esc(H.err)}</p>`
      : H.list.length ? H.list.slice(0, 5).map((x) => { const k = KIND[x.kind] || KIND.other;
        return `<a class="hm-row" href="#/mail?box=mine"><span class="grow"><b>${icon(k[1], 'i16')} ${esc(k[0])} · ${esc(CARRIER[x.carrier] || x.carrier)}</b><small>รับไว้ที่${esc(PLACE[x.place] || x.place)} · ${esc(when(x.created_at))}${x.note ? ' · ' + esc(x.note) : ''}</small></span><span class="badge b-warning">รอรับ</span></a>`; }).join('')
      : UI.empty('ไม่มีพัสดุรอรับ', 'package-open');
    return `<div class="card" id="hm-mail"><div class="card-head"><h3>${icon('package-open')} พัสดุรอรับของฉัน (${Number(M.me.mine) || 0})</h3><a class="small" href="#/mail?box=mine">ดูทั้งหมด →</a></div><div class="card-body">${body}</div></div>`;
  };
  M.route = (sub, q) => (sub === 'new' ? roundPage() : sub === 'one' ? newPage() : page(q));
})();
