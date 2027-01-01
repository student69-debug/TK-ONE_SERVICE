/* งานสารบรรณ = ทะเบียนเลขหนังสือกลางของโรงเรียน (owner, 27 Dec 2026). SHARED FILE: the same bytes live in
   TK ONE SERVICES (THK-Repair, the master copy), TK HR, Student Life and THK-Academic — edit the master and copy it.
   Design: THK-Repair/docs/specs/2026-12-27-saraban-register-design.md. The page only calls sb_* RPCs and reads sb_* tables
   under RLS: the database decides who sees and does what (ธุรการกลาง approves → the number is issued in the database).
   Host contract: Sb.init({ sb, me() → {id, name}, site: 'onestop'|'hr'|'life'|'acad', dept, base: '#/sb', setPage?(title, html),
   render?(), nav?(), hidden?(), tabs? (false = the host draws its own sub-menu from Sb.menu()) }). Routes after the base: '' overview · new · edit/<id> · mine · queue · in · reg · settings · ?id=<id>.
   Mount with Sb.mount(el, path, q) (path without the base, q = URLSearchParams) or Sb.route(path, q) when the host gave setPage.
   CSS prefix srb- (css/saraban.css). */
(function () {
  const S = window.Sb = { me: { waiting: 0 }, ready: false, list: null, routes: [], at: 0, host: null };
  const esc = (s) => UI.esc(s == null ? '' : s), icon = (n, c) => UI.icon(n, c);
  const H = () => S.host || {};
  const db = () => H().sb;
  const uid = () => { const m = H().me && H().me(); return m && m.id; };
  const base = () => H().base || '#/sb';
  const href = (p) => base() + (p ? (p.startsWith('?') ? p : '/' + p) : '');
  const rpc = async (fn, args) => { const { data, error } = await db().rpc(fn, args || {}); if (error) throw new Error(error.message); return data; };
  const BUCKET = 'sb-files';

  const REG = { memo: 'บันทึกข้อความ', in: 'หนังสือเข้า', order: 'คำสั่ง', adm: 'รับนักเรียน', out: 'หนังสือออก', ann: 'ประกาศ', cert: 'เกียรติบัตร' };
  const DEPT = { hr: 'ฝ่ายบริหารงานบุคคล', gen: 'ฝ่ายบริหารทั่วไป', acad: 'ฝ่ายบริหารวิชาการ', life: 'ฝ่ายบริหารกิจการนักเรียน', budget: 'ฝ่ายบริหารงบประมาณ' };
  const URG = { normal: 'ปกติ', urgent: 'ด่วน', very: 'ด่วนมาก', most: 'ด่วนที่สุด' };
  const ST = { draft: ['ร่าง', 'b-neutral'], pending: ['รอธุรการกลาง', 'b-info'], returned: ['ส่งกลับแก้ไข', 'b-warning'], numbered: ['ได้เลขแล้ว', 'b-success'],
    wait_dir: ['รอ ผอ. สั่งการ', 'b-orange'], routed: ['ส่งฝ่ายแล้ว', 'b-success'], cancelled: ['ยกเลิกเลข', 'b-danger'], withdrawn: ['ผู้ขอยกเลิก', 'b-neutral'] };
  const ROLE = { main: 'ธุรการกลางหลัก', clerk: 'ธุรการกลาง (ผู้ช่วย)', dept_clerk: 'ธุรการฝ่าย', dept_head: 'หัวหน้าฝ่าย', dept_deputy: 'รองผู้อำนวยการฝ่าย' };
  const ACT = { save: 'บันทึกร่าง', send: 'ส่งขอเลข', resend: 'ส่งขอเลขอีกครั้ง', withdraw: 'ผู้ขอยกเลิก', approve: 'อนุมัติ · ออกเลข', return: 'ส่งกลับแก้ไข',
    cancel: 'ยกเลิกเลข', restore: 'เรียกคืนเลข', edit: 'แก้ไขข้อมูล', route: 'ส่งฝ่าย', unroute: 'ถอนฝ่าย', direct: 'ลงเลขโดยธุรการกลาง' };
  const FIELD_TH = { reg: 'ทะเบียน', circular: 'หนังสือเวียน', year: 'ปี', seq: 'เลข', seq_end: 'ถึงเลข', sub: 'เลขแทรก', dept: 'ฝ่าย', doc_date: 'ลงวันที่',
    from_text: 'จาก', to_text: 'ถึง', subject: 'เรื่อง', urgency: 'ชั้นความเร็ว', secret: 'ลับ', signer: 'ผู้ลงนาม', qty: 'จำนวน', ext_no: 'ที่ (ต้นทาง)',
    ext_date: 'ลงวันที่ (ต้นทาง)', recv_at: 'รับวันที่', dir_note: 'ผอ. สั่งการ', action_note: 'การปฏิบัติ', note: 'หมายเหตุ', files: 'ไฟล์แนบ',
    dir_files: 'ไฟล์คำสั่ง ผอ.', requester_name: 'ผู้ขอ', doc_no: 'เลขที่' };

  const day = (d) => (d ? new Date(String(d).length <= 10 ? d + 'T00:00:00+07:00' : d).toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: 'numeric' }) : '');
  const when = (iso) => (iso ? new Date(iso).toLocaleString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit', hour: '2-digit', minute: '2-digit' }) : '');
  const today = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Bangkok' });
  const badge = (x) => { const m = ST[x.status] || [x.status, 'b-neutral']; return `<span class="badge ${m[1]}">${esc(m[0])}</span>`; };
  const urg = (x) => (x.urgency && x.urgency !== 'normal' ? ` <span class="badge b-danger">${esc(URG[x.urgency])}</span>` : '');
  const secretB = (x) => (x.secret ? ' <span class="badge b-danger">ลับ</span>' : '');
  const regName = (x) => (x.reg === 'out' && x.circular ? 'หนังสือเวียน' : REG[x.reg] || x.reg);
  const myDepts = (roles) => (S.me.depts || []).filter((d) => !roles || roles.includes(d.role)).map((d) => d.dept);
  const isClerk = () => !!S.me.clerk;
  const canReg = () => isClerk() || !!S.me.exec || myDepts(['dept_clerk', 'dept_head', 'dept_deputy']).length > 0;
  // every teacher searches numbered, non-secret คำสั่ง / ประกาศ (owner, 30 Dec 2026; the database decides what each person reads)
  const PUBLIC_REG = ['order', 'ann'];
  const canSettings = () => !!(S.me.main || S.me.admin);
  const routesOf = (id) => S.routes.filter((r) => r.entry_id === id);
  // each department site lists only its own department's entries (owner, 1 Jan 2027: "ไม่ต้องแสดงข้ามฝ่าย … มีแต่ทั่วไปเห็นหมด");
  // TK ONE (site onestop = ฝ่ายบริหารทั่วไป) lists every department. An incoming letter routed to this department counts as its own.
  // Only the lists are narrowed (a page, not a right): opening ?id= still works, and the database decides who may read what.
  const allDepts = () => H().site === 'onestop' || !H().dept;
  const here = (L) => (allDepts() ? L : L.filter((x) => x.dept === H().dept || (x.reg === 'in' && routesOf(x.id).some((r) => r.dept === H().dept))));

  // an ordinary teacher sees only ขอเลขหนังสือ + คำขอของฉัน (owner, 1 Jan 2027: "ภาพรวมสารบรรณ ครูทั่วไปห้ามเห็น มีแต่ครูธุรการของแต่ละกลุ่มงาน");
  // the overview, incoming letters and the register are for the central clerks, department clerks / heads / deputies, executives and admins.
  const desk = () => isClerk() || !!S.me.exec || myDepts().length > 0 || canSettings();
  S.init = (host) => { S.host = host; };
  S.on = () => S.ready && !!(S.me.on || S.me.admin || S.me.main) && !(H().hidden && H().hidden());
  const rel = () => {
    if (!desk()) return [['new', 'file-plus', 'ขอเลขหนังสือ'], ['mine', 'list', 'คำขอของฉัน']];
    const m = [['', 'layout-dashboard', 'ภาพรวมสารบรรณ'], ['new', 'file-plus', 'ขอเลขหนังสือ'], ['mine', 'list', 'คำขอของฉัน']];
    if (isClerk()) m.push(['queue', 'inbox', S.me.waiting ? `รออนุมัติ / รอ ผอ. (${S.me.waiting})` : 'รออนุมัติ / รอ ผอ.']);
    if (isClerk() || myDepts().length) m.push(['in', 'mail-open', 'หนังสือเข้า']);
    m.push(canReg() ? ['reg', 'book-open', 'ทะเบียนหนังสือ'] : ['reg', 'search', 'ค้นหาคำสั่ง / ประกาศ']);
    if (canSettings()) m.push(['settings', 'settings-2', 'ตั้งค่าสารบรรณ']);
    return m;
  };
  // host menus need whole routes ('sb', 'sb/new'); the page's own tabs use the relative ones
  S.menu = () => { const root = base().replace(/^#\//, ''); return rel().map(([p, ic, l]) => [p ? root + '/' + p : root, ic, l]); };
  S.loadMe = async () => { try { S.me = (await rpc('sb_me')) || { waiting: 0 }; S.ready = true; } catch (e) { S.ready = false; } return S.me; };
  S.onNotice = () => { S.at = 0; S.loadMe().then(() => { if (H().nav) H().nav(); }); };
  S.title = (path) => ({ '': 'งานสารบรรณ', new: 'ขอเลขหนังสือ', mine: 'คำขอของฉัน', queue: 'รออนุมัติ / รอ ผอ. สั่งการ', in: 'หนังสือเข้า', reg: canReg() ? 'ทะเบียนหนังสือ' : 'ค้นหาคำสั่ง / ประกาศ',
    settings: 'ตั้งค่าสารบรรณ' })[String(path || '').split('/')[0]] || (String(path).startsWith('edit/') ? 'แก้ไขคำขอเลข' : 'งานสารบรรณ');

  async function load(force) {
    if (!force && S.list && Date.now() - S.at < 60000) return S.list;
    const [{ data, error }, rt] = await Promise.all([
      db().from('sb_entries').select('*').order('created_at', { ascending: false }).limit(1500),
      db().from('sb_routes').select('entry_id,dept,at,by_name').limit(5000)]);
    if (error) throw new Error(error.message);
    S.list = data || []; S.routes = (rt && rt.data) || []; S.at = Date.now();
    return S.list;
  }
  const stale = () => { S.at = 0; };
  const drive = (path) => { try { db().functions.invoke('drive-sync', { body: { bucket: BUCKET, path } }).catch(() => {}); } catch (e) { /* the 15-minute retry copies it */ } };

  /* ---------- small pieces ---------- */
  function table(list, empty, opts = {}) {
    if (!list.length) return UI.empty(empty, 'inbox');
    return `<div class="tbl-wrap"><table class="tbl srb-tbl"><thead><tr><th>เลขที่</th><th>เรื่อง</th><th>ฝ่าย</th><th>ผู้ขอ / จาก</th><th>สถานะ</th><th></th></tr></thead><tbody>
      ${list.map((x) => `<tr><td class="srb-no">${esc(x.doc_no || '—')}<div class="muted small">${esc(regName(x))}</div></td>
        <td class="srb-subj">${esc(x.subject)}${urg(x)}${secretB(x)}<div class="muted small">${esc(when(x.sent_at || x.created_at))}</div></td>
        <td>${x.reg === 'in' ? esc(routesOf(x.id).map((r) => DEPT[r.dept]).join(', ') || '—') : esc(DEPT[x.dept] || '—')}</td>
        <td>${esc(x.reg === 'in' ? x.from_text || x.requester_name || '' : x.requester_name || '')}</td><td>${badge(x)}</td>
        <td><a class="btn ${opts.act && opts.act(x) ? 'primary' : 'secondary'} sm" href="${esc(href('?id=' + x.id))}">${icon(opts.act && opts.act(x) ? 'arrow-right' : 'eye', 'i16')}${opts.act && opts.act(x) ? 'ดำเนินการ' : 'ดู'}</a></td></tr>`).join('')}
      </tbody></table></div>`;
  }
  const card = (label, n, to, tone, ic) => `<a class="srb-stat card ${tone}" href="${esc(href(to))}"><span class="srb-stat-ic">${icon(ic)}</span><span><span class="srb-stat-l">${esc(label)}</span><b>${n}</b></span></a>`;
  const deptOptions = (cur, blank, only) => (blank ? '<option value="">— ไม่ระบุ —</option>' : '') + (only || Object.keys(DEPT)).map((k) => `<option value="${k}" ${k === cur ? 'selected' : ''}>${esc(DEPT[k])}</option>`).join('');
  const urgOptions = (cur) => Object.keys(URG).map((k) => `<option value="${k}" ${k === (cur || 'normal') ? 'selected' : ''}>${esc(URG[k])}</option>`).join('');
  const fileName = (p) => String(p).split('/').slice(1).join('/').replace(/^\d{10,}-/, '');
  function filesHtml(paths, label) {
    if (!paths || !paths.length) return '';
    return `<div class="srb-files">${label ? `<div class="muted small">${esc(label)}</div>` : ''}${paths.map((p) => `<button type="button" class="btn ghost sm srb-file" data-file="${esc(p)}">${icon('paperclip', 'i16')}${esc(fileName(p))}</button>`).join('')}</div>`;
  }
  function bindFiles(root) {
    root.querySelectorAll('[data-file]').forEach((b) => b.addEventListener('click', async () => {
      const w = window.open('', '_blank');
      if (w) w.opener = null;
      const { data, error } = await db().storage.from(BUCKET).createSignedUrl(b.dataset.file, 600);
      if (error || !data) { if (w) w.close(); UI.toast('เปิดไฟล์ไม่ได้: ' + (error ? error.message : '')); return; }
      if (w) w.location.href = data.signedUrl; else location.href = data.signedUrl;
    }));
  }
  async function upload(id, file) {
    if (file.size > 10 * 1024 * 1024) throw new Error(`ไฟล์ ${file.name} ใหญ่เกิน 10 MB`);
    const ext = (file.name.match(/\.([A-Za-z0-9]{1,5})$/) || [, 'bin'])[1].toLowerCase();
    if (!['pdf', 'jpg', 'jpeg', 'png', 'webp', 'doc', 'docx'].includes(ext)) throw new Error('แนบได้เฉพาะ PDF, รูป, Word');
    const path = `${id}/${Date.now()}-${Math.random().toString(36).slice(2, 7)}.${ext}`;
    const { error } = await db().storage.from(BUCKET).upload(path, file, { contentType: file.type || undefined, upsert: false });
    if (error) throw new Error('อัปโหลดไฟล์ไม่สำเร็จ: ' + error.message);
    return path;
  }

  /* ---------- pages ---------- */
  async function overview(el) {
    await load();
    const L = here(S.list), me = uid();
    const mine = L.filter((x) => x.requester_id === me), back = mine.filter((x) => x.status === 'returned');
    const pend = L.filter((x) => x.status === 'pending'), wdir = L.filter((x) => x.status === 'wait_dir');
    const depts = myDepts(), inc = L.filter((x) => x.reg === 'in' && routesOf(x.id).some((r) => depts.includes(r.dept)));
    const year = new Date().getFullYear() + 543, issued = L.filter((x) => x.year === year && x.doc_no && x.status !== 'cancelled').length;
    el.innerHTML = `<div class="srb-head"><a class="btn primary" href="${esc(href('new'))}">${icon('file-plus')}ขอเลขหนังสือ</a>
        ${isClerk() ? `<a class="btn blue" href="${esc(href('new?direct=in'))}">${icon('mail-plus')}ลงรับหนังสือ</a><a class="btn secondary" href="${esc(href('new?direct=1'))}">${icon('hash')}ลงเลขโดยตรง</a>` : ''}</div>
      ${S.me.on ? '' : '<div class="notice warn">ระบบงานสารบรรณยังปิดอยู่ (เห็นได้เฉพาะผู้ดูแล) · เปิดได้ที่ TK ONE SERVICES → จัดการระบบ</div>'}
      <div class="srb-stats">${isClerk() ? card('รออนุมัติออกเลข', pend.length, 'queue', 'red', 'inbox') + card('รอ ผอ. สั่งการ', wdir.length, 'queue', 'amber', 'stamp') : ''}
        ${card('ถูกส่งกลับแก้ไข', back.length, 'mine', 'amber', 'undo-2')}${card('คำขอของฉัน', mine.length, 'mine', 'blue', 'list')}
        ${depts.length ? card('หนังสือเข้าถึงฝ่าย', inc.length, 'in', 'green', 'mail-open') : ''}${canReg() ? card('ออกเลขแล้ว ปี ' + year, issued, 'reg', 'green', 'book-open') : ''}</div>
      ${isClerk() ? `<div class="card"><div class="card-head"><h3>รอธุรการกลางดำเนินการ</h3><a class="small" href="${esc(href('queue'))}">ทั้งหมด</a></div><div class="card-body">${table(pend.concat(wdir).slice(0, 15), 'ไม่มีรายการที่รอ', { act: () => true })}</div></div>` : ''}
      ${back.length ? `<div class="card"><div class="card-head"><h3>ถูกส่งกลับให้แก้ไข</h3></div><div class="card-body">${table(back, '', { act: () => true })}</div></div>` : ''}
      <div class="card"><div class="card-head"><h3>คำขอของฉันล่าสุด</h3><a class="small" href="${esc(href('mine'))}">ทั้งหมด</a></div><div class="card-body">${table(mine.slice(0, 10), 'ยังไม่มีคำขอ · กด "ขอเลขหนังสือ" แล้วแนบเอกสารที่ทำเสร็จแล้ว')}</div></div>`;
  }

  async function listPage(el, kind) {
    await load(true);
    const me = uid(), L = here(S.list), depts = myDepts();
    let list, act = null, empty;
    if (kind === 'mine') { list = L.filter((x) => x.requester_id === me); empty = 'ยังไม่มีคำขอ'; act = (x) => x.status === 'returned' || x.status === 'draft'; }
    else if (kind === 'queue') { list = L.filter((x) => x.status === 'pending' || x.status === 'wait_dir').reverse(); empty = 'ไม่มีรายการที่รอ'; act = () => true; }
    else { list = L.filter((x) => x.reg === 'in' && x.status !== 'withdrawn' && (isClerk() || S.me.exec || routesOf(x.id).some((r) => depts.includes(r.dept)))); empty = 'ยังไม่มีหนังสือเข้า'; }
    el.innerHTML = `<div class="srb-head">${kind === 'in' && isClerk() ? `<a class="btn blue" href="${esc(href('new?direct=in'))}">${icon('mail-plus')}ลงรับหนังสือ</a>` : `<a class="btn primary" href="${esc(href('new'))}">${icon('file-plus')}ขอเลขหนังสือ</a>`}</div>
      <div class="card"><div class="card-body"><input class="input srb-q" type="search" maxlength="60" placeholder="ค้นหา เลขที่ / เรื่อง / ผู้ขอ" aria-label="ค้นหา"><div class="srb-box"></div></div></div>`;
    const box = el.querySelector('.srb-box'), draw = (f) => { box.innerHTML = table(f, empty, { act }); UI.refreshIcons(); if (UI.paginate) UI.paginate(box); };
    draw(list);
    el.querySelector('.srb-q').addEventListener('input', (e) => {
      const s = e.target.value.trim().toLowerCase();
      draw(s ? list.filter((x) => [x.doc_no, x.subject, x.requester_name, x.from_text, x.to_text].join(' ').toLowerCase().includes(s)) : list);
    });
  }

  /* register: filters + table + CSV + print */
  async function regPage(el, q) {
    await load(true);
    const years = [...new Set(S.list.map((x) => x.year).filter(Boolean))].sort((a, b) => b - a);
    const cy = new Date().getFullYear() + 543; if (!years.includes(cy)) years.unshift(cy);
    const full = canReg(), regs = full ? Object.keys(REG) : PUBLIC_REG;
    const lock = full && !allDepts();  // department site: own department only (public คำสั่ง / ประกาศ search stays school-wide)
    const f = { reg: regs.includes(q.get('reg')) ? q.get('reg') : regs[0], year: +(q.get('year') || cy), dept: lock ? H().dept : (q.get('dept') || ''), month: q.get('m') || '', st: q.get('st') || '' };
    // month range (owner, 30 Dec 2026: "ค้นหาเป็นช่วงเดือน"): m = from, m2 = to (m alone = one month, as before)
    f.month2 = /^(1[0-2]|[1-9])$/.test(q.get('m2') || '') && f.month && +q.get('m2') >= +f.month ? q.get('m2') : '';
    const mName = (m) => new Date(2020, m - 1, 1).toLocaleDateString('th-TH', { month: 'long' });
    const mOpts = (sel, none) => `<option value="">${none}</option>` + Array.from({ length: 12 }, (_, i) => `<option value="${i + 1}" ${String(i + 1) === sel ? 'selected' : ''}>${mName(i + 1)}</option>`).join('');
    const mText = f.month ? (f.month2 && f.month2 !== f.month ? ` เดือน${mName(f.month)}–${mName(f.month2)}` : ` เดือน${mName(f.month)}`) : '';
    el.innerHTML = `<div class="card"><div class="card-body srb-filters">
      <div class="chips" role="tablist">${regs.map((k) => `<button type="button" class="chip ${k === f.reg ? 'on' : ''}" data-reg="${k}">${esc(REG[k])}</button>`).join('')}</div>
      ${full ? '' : '<p class="muted small">แสดงคำสั่งและประกาศที่ออกเลขแล้วและไม่ใช่เรื่องลับ · กด ดู เพื่อเปิดไฟล์</p>'}
      <div class="srb-frow"><label class="field"><span>ปี</span><select class="select" data-f="year">${years.map((y) => `<option ${y === f.year ? 'selected' : ''}>${y}</option>`).join('')}</select></label>
        <label class="field"><span>ตั้งแต่เดือน</span><select class="select" data-f="m">${mOpts(f.month, 'ทั้งปี')}</select></label>
        <label class="field"><span>ถึงเดือน</span><select class="select" data-f="m2" ${f.month ? '' : 'disabled'}>${mOpts(f.month2 || f.month, 'เดือนเดียว')}</select></label>
        <label class="field"><span>ฝ่าย</span><select class="select" data-f="dept" ${lock ? 'disabled' : ''}>${lock ? '' : '<option value="">ทุกฝ่าย</option>'}${(lock ? [H().dept] : Object.keys(DEPT)).map((k) => `<option value="${k}" ${k === f.dept ? 'selected' : ''}>${esc(DEPT[k])}</option>`).join('')}</select></label>
        <label class="field"><span>สถานะ</span><select class="select" data-f="st"><option value="">มีเลขทั้งหมด</option><option value="cancelled" ${f.st === 'cancelled' ? 'selected' : ''}>เฉพาะที่ยกเลิก</option></select></label></div>
      <div class="srb-frow"><input class="input srb-q" type="search" maxlength="60" placeholder="ค้นหา เลขที่ / เรื่อง / จาก / ถึง" aria-label="ค้นหา">
        <button type="button" class="btn green" data-csv>${icon('download')}ดาวน์โหลด (Excel / CSV)</button><button type="button" class="btn secondary" data-print>${icon('printer')}พิมพ์ทะเบียน</button></div>
      </div></div><div class="card"><div class="card-body srb-box"></div></div>`;
    const go = (patch) => { const p = new URLSearchParams({ reg: f.reg, year: f.year, ...(f.dept ? { dept: f.dept } : {}), ...(f.month ? { m: f.month } : {}), ...(f.month && f.month2 ? { m2: f.month2 } : {}), ...(f.st ? { st: f.st } : {}), ...patch });
      for (const [k, v] of [...p]) if (!v) p.delete(k); location.hash = href('reg?' + p.toString()); };
    el.querySelectorAll('[data-reg]').forEach((b) => b.addEventListener('click', () => go({ reg: b.dataset.reg })));
    el.querySelectorAll('[data-f]').forEach((s) => s.addEventListener('change', () => go(s.dataset.f === 'm' ? { m: s.value, m2: s.value && f.month2 && +f.month2 >= +s.value ? f.month2 : '' } : { [s.dataset.f]: s.value })));
    const rows = () => {
      const s = (el.querySelector('.srb-q').value || '').trim().toLowerCase();
      return S.list.filter((x) => x.reg === f.reg && x.year === f.year && x.doc_no && (f.st === 'cancelled' ? x.status === 'cancelled' : true)
        && (!f.dept || x.dept === f.dept || routesOf(x.id).some((r) => r.dept === f.dept))
        && (!f.month || ((mm) => mm >= +f.month && mm <= +(f.month2 || f.month))(+new Date(x.numbered_at || x.created_at).toLocaleDateString('en-CA', { timeZone: 'Asia/Bangkok' }).slice(5, 7)))
        && (!s || [x.doc_no, x.subject, x.from_text, x.to_text, x.requester_name].join(' ').toLowerCase().includes(s)))
        .sort((a, b) => (a.seq - b.seq) || (a.sub - b.sub));
    };
    const cols = regCols(f.reg);
    const draw = () => {
      const r = rows(), box = el.querySelector('.srb-box');
      box.innerHTML = r.length ? `<div class="muted small">${r.length} รายการ</div><div class="tbl-wrap"><table class="tbl srb-tbl"><thead><tr>${cols.map((c) => `<th>${esc(c[0])}</th>`).join('')}<th></th></tr></thead><tbody>
        ${r.map((x) => `<tr class="${x.status === 'cancelled' ? 'srb-cx' : ''}">${cols.map((c) => `<td>${esc(c[1](x))}</td>`).join('')}<td><a class="btn secondary sm" href="${esc(href('?id=' + x.id))}">${icon('eye', 'i16')}ดู</a></td></tr>`).join('')}
        </tbody></table></div>` : UI.empty('ไม่มีรายการในช่วงนี้', 'book-open');
      UI.refreshIcons(); if (UI.paginate) UI.paginate(box);
    };
    draw();
    el.querySelector('.srb-q').addEventListener('input', draw);
    el.querySelector('[data-csv]').addEventListener('click', () => {
      const qq = (v) => `"${String(v == null ? '' : v).replace(/"/g, '""')}"`;
      const r = rows(), all = [cols.map((c) => c[0]).concat(['สถานะ'])].concat(r.map((x) => cols.map((c) => c[1](x)).concat([(ST[x.status] || [''])[0]])));
      UI.download(`ทะเบียน${REG[f.reg]}_${f.year}${f.month ? '_' + f.month + (f.month2 && f.month2 !== f.month ? '-' + f.month2 : '') : ''}.csv`, all.map((a) => a.map(qq).join(',')).join('\r\n'));
    });
    el.querySelector('[data-print]').addEventListener('click', () => printSheet(`ทะเบียน${REG[f.reg]} ปี ${f.year}${mText}`, cols, rows()));
  }
  function regCols(reg) {
    // the central clerk's sheet columns (27 Dec 2026); การปฏิบัติ = the department (incoming: the departments it was sent to)
    const no = ['เลขที่', (x) => x.doc_no + (x.status === 'cancelled' ? ' (ยกเลิก)' : '')], got = ['รับวันที่', (x) => when(x.numbered_at)], dt = ['ลงวันที่', (x) => day(x.doc_date)];
    const subj = ['เรื่อง', (x) => (x.secret ? '[ลับ] ' : '') + x.subject], from = ['จาก', (x) => x.from_text || ''], to = ['ถึง', (x) => x.to_text || ''];
    const urg = ['ชั้นความเร็ว', (x) => URG[x.urgency] || ''], sign = ['ผู้ลงนาม', (x) => x.signer || ''];
    const act = ['การปฏิบัติ', (x) => [DEPT[x.dept], x.action_note].filter(Boolean).join(' · ')], note = ['หมายเหตุ', (x) => [x.note, x.requester_name].filter(Boolean).join(' · ')];
    if (reg === 'in') return [['เลขรับ', no[1]], ['รับวันที่', (x) => when(x.recv_at || x.numbered_at)], urg, ['ที่', (x) => x.ext_no || ''],
      ['ลงวันที่', (x) => day(x.ext_date)], from, ['ผู้อำนวยการ', (x) => x.dir_note || ''], subj,
      ['การปฏิบัติ', (x) => routesOf(x.id).map((r) => DEPT[r.dept]).join(', ')], ['หมายเหตุ', (x) => x.note || '']];
    if (reg === 'out') return [no, got, urg, dt, from, to, subj, act, note];
    if (reg === 'order') return [no, got, dt, sign, subj, act, note];
    if (reg === 'ann') return [no, got, dt, from, sign, subj, act, note];
    if (reg === 'cert') return [no, got, dt, ['จำนวน', (x) => x.qty || ''], from, sign, subj, act, note];
    return [no, got, dt, from, to, subj, act, note];   // memo, adm
  }
  function printSheet(title, cols, rows) {
    const f = document.createElement('iframe');
    f.setAttribute('aria-hidden', 'true'); f.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0';
    document.body.appendChild(f);
    const d = f.contentDocument;
    d.open();
    d.write(`<!doctype html><html lang="th"><head><meta charset="utf-8"><title>${esc(title)}</title><style>
      @page{size:A4 landscape;margin:12mm}body{font-family:"TH Sarabun New","Sarabun",sans-serif;font-size:14pt;color:#000}
      h1{font-size:18pt;text-align:center;margin:0 0 8px}table{width:100%;border-collapse:collapse}th,td{border:1px solid #000;padding:2px 5px;vertical-align:top;text-align:left}
      th{background:#eee}tr{page-break-inside:avoid}.cx{text-decoration:line-through;color:#555}</style></head><body>
      <h1>${esc(title)}</h1><table><thead><tr>${cols.map((c) => `<th>${esc(c[0])}</th>`).join('')}</tr></thead><tbody>
      ${rows.map((x) => `<tr class="${x.status === 'cancelled' ? 'cx' : ''}">${cols.map((c) => `<td>${esc(c[1](x))}</td>`).join('')}</tr>`).join('')}</tbody></table></body></html>`);
    d.close();
    setTimeout(() => { f.contentWindow.focus(); f.contentWindow.print(); setTimeout(() => f.remove(), 60000); }, 300);
  }

  /* form: request (teacher) or direct entry (clerk: direct=1 any register / direct=in incoming) */
  function fieldsFor(reg, x, direct) {
    const v = (k) => esc(x && x[k] != null ? x[k] : '');
    const F = (label, html, full, req) => `<div class="field ${full ? 'full' : ''}"><label>${esc(label)}${req ? ' <span class="req">*</span>' : ''}</label>${html}</div>`;
    const inp = (n, ph, req, type = 'text', max = 300) => `<input class="input" name="${n}" type="${type}" ${type === 'text' ? `maxlength="${max}"` : ''} value="${v(n)}" ${ph ? `placeholder="${esc(ph)}"` : ''} ${req ? 'required' : ''}>`;
    const subj = F(reg === 'cert' ? 'เรื่อง / กิจกรรม' : 'เรื่อง', `<input class="input" name="subject" maxlength="500" value="${v('subject')}" required>`, true, true);
    const date = F('ลงวันที่', inp('doc_date', '', false, 'date'));
    const act = F('การปฏิบัติ', inp('action_note', 'เช่น แจ้งครูทุกคน', false, 'text', 500));
    const note = F('หมายเหตุ', `<textarea class="textarea" name="note" maxlength="2000" rows="2">${v('note')}</textarea>`, true);
    const urgS = F('ชั้นความเร็ว', `<select class="select" name="urgency">${urgOptions(x && x.urgency)}</select>`);
    const sec = `<label class="srb-tick full"><input type="checkbox" name="secret" ${x && x.secret ? 'checked' : ''}> หนังสือลับ (ไม่ต้องแนบไฟล์ ไม่เก็บไฟล์ออนไลน์ · ส่งตัวหนังสือให้ธุรการกลางโดยตรง)</label>`;
    const from = (ph) => F('จาก', inp('from_text', ph, false, 'text', 300));
    const to = (ph, req) => F('ถึง', inp('to_text', ph, req), false, req);
    const signer = F('ผู้ลงนาม', inp('signer', 'ผู้อำนวยการ', false, 'text', 200));
    // columns of the central clerk's sheet (27 Dec 2026): การปฏิบัติ there = the department, chosen above
    if (reg === 'in') return urgS + F('ที่ (เลขของหนังสือ)', inp('ext_no', 'เช่น ศธ 04002/ว1234', false, 'text', 120)) + F('ลงวันที่ (ของหนังสือ)', inp('ext_date', '', false, 'date'))
      + F('จาก', inp('from_text', 'หน่วยงานที่ส่งมา', true), false, true) + subj
      + (direct ? F('รับวันที่', `<input class="input" name="recv_at" type="datetime-local" value="${esc(new Date(Date.now() + 7 * 3600e3).toISOString().slice(0, 16))}">`) : '') + note + sec;
    if (reg === 'out') return `<label class="srb-tick full"><input type="checkbox" name="circular" ${x && x.circular ? 'checked' : ''}> หนังสือเวียน (ว) · เลขเรียงต่อกับหนังสือออก เช่น 124 → ว125 → 126</label>`
      + urgS + date + from('ผู้อำนวยการ') + to('เช่น ผู้ปกครองนักเรียน', true) + subj + note + sec;
    if (reg === 'memo' || reg === 'adm') return date + from('ชื่อผู้ขอ เช่น อ.…') + to('ผู้อำนวยการ') + subj + note + sec;
    if (reg === 'order') return date + signer + subj + note;
    if (reg === 'ann') return date + from('ชื่อผู้ขอ เช่น อ.…') + signer + subj + note;
    if (reg === 'cert') return F('จำนวนเกียรติบัตร (ใบ)', `<input class="input" name="qty" type="number" min="1" max="2000" inputmode="numeric" value="${v('qty')}" required>`, false, true) + date + from('ชื่อผู้ขอ เช่น อ.…') + signer + subj + note;
    return date + subj + act + note;
  }
  async function formPage(el, id, q) {
    const direct = isClerk() && q.get('direct') ? q.get('direct') : '';
    if (q.get('direct') && !isClerk()) { el.innerHTML = `<div class="notice warn">ลงเลขโดยตรงได้เฉพาะธุรการกลาง</div>`; return; }
    let x = null;
    if (id) {
      await load(true);
      x = S.list.find((r) => r.id === id);
      if (!x || x.requester_id !== uid() || !['draft', 'returned'].includes(x.status)) { el.innerHTML = UI.empty('แก้ได้เฉพาะคำขอของคุณที่ยังไม่ส่ง หรือที่ถูกส่งกลับ', 'lock'); return; }
    }
    const eid = x ? x.id : (crypto.randomUUID ? crypto.randomUUID() : 'xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx'.replace(/x/g, () => (Math.random() * 16 | 0).toString(16)));
    let reg = x ? x.reg : (direct === 'in' ? 'in' : q.get('reg') || 'memo');
    let files = x ? (x.files || []).slice() : [];
    const pending = [];   // File objects chosen, uploaded on save
    const regs = direct === 'in' ? ['in'] : Object.keys(REG);   // the sheet's order
    const regLabel = (k) => (k === 'in' && !direct ? 'ส่งหนังสือเข้าให้ลงรับ' : REG[k]);
    const draw = () => {
      el.innerHTML = `${x && x.status === 'returned' ? `<div class="notice warn">${icon('undo-2', 'i16')} ธุรการกลางส่งกลับ: ${esc(x.return_note || '')}</div>` : ''}
      <form class="card srb-form" novalidate><div class="card-body">
        <div class="field full"><label>ทะเบียน</label><div class="chips">${regs.map((k) => `<button type="button" class="chip ${k === reg ? 'on' : ''}" data-reg="${k}">${esc(regLabel(k))}</button>`).join('')}</div>
          <span class="help">${direct ? 'ธุรการกลางลงเลขเอง ระบบออกเลขถัดไปให้ทันที (หรือกำหนดเลขเอง)' : reg === 'in' ? 'หนังสือที่ฝ่ายได้รับมาเอง (เช่น ทางอีเมล) ส่งให้ธุรการกลางลงรับและออกเลขรับ' : 'ทำเอกสารให้เสร็จก่อน แล้วแนบไฟล์ ธุรการกลางตรวจและออกเลขให้'}</span></div>
        <div class="form-grid">
          ${reg === 'in' && direct ? '' : `<div class="field"><label>ฝ่าย <span class="req">*</span></label><select class="select" name="dept" ${direct ? '' : 'required'}>${deptOptions((x && x.dept) || H().dept, !!direct, !direct && !allDepts() ? [...new Set([H().dept, x && x.dept].filter(Boolean))] : null)}</select></div>`}
          ${fieldsFor(reg, x, !!direct)}
          ${direct ? `<div class="field"><label>ผู้ขอ / เจ้าของเรื่อง</label><input class="input" name="requester_name" maxlength="200" placeholder="เว้นว่าง = ชื่อคุณ"></div>
            <div class="field"><label>กำหนดเลขเอง (ถ้าต้องการ)</label><div class="srb-num"><input class="input" name="seq" type="number" min="1" max="999999" inputmode="numeric" placeholder="ว่าง = เลขถัดไป"><span>/</span><input class="input" name="sub" type="number" min="0" max="99" inputmode="numeric" placeholder="แทรก"></div></div>` : ''}
          ${x && x.secret ? '' : `<div class="field full"><label>ไฟล์เอกสาร${direct && reg !== 'in' ? '' : ' <span class="req">*</span>'}</label>
            <label class="btn secondary srb-pickbtn">${icon('paperclip')}${files.length || pending.length ? 'เพิ่มไฟล์' : 'เลือกไฟล์'}<input type="file" data-pick multiple accept=".pdf,.jpg,.jpeg,.png,.webp,.doc,.docx,application/pdf,image/*"></label>
            <span class="help">PDF / รูป / Word ไม่เกิน 10 MB ต่อไฟล์${reg === 'cert' ? ' · เกียรติบัตรต้องแนบบันทึกข้อความขออนุญาต' : ''}</span>
            <div class="srb-picked-n ${files.length || pending.length ? 'ok' : 'muted'} small">${files.length || pending.length ? `${icon('check-circle', 'i16')} แนบแล้ว ${files.length + pending.length} ไฟล์` : 'ยังไม่ได้แนบไฟล์'}</div>
            <div class="srb-picked">${files.map((p, i) => `<span class="srb-pf">${icon('paperclip', 'i16')}${esc(fileName(p))}<button type="button" class="icon-btn" data-rm="${i}" aria-label="เอาออก">${icon('x', 'i16')}</button></span>`).join('')}
              ${pending.map((f, i) => `<span class="srb-pf new">${icon('upload', 'i16')}${esc(f.name)}<button type="button" class="icon-btn" data-rmp="${i}" aria-label="เอาออก">${icon('x', 'i16')}</button></span>`).join('')}</div></div>`}
        </div></div>
        <div class="card-body srb-actions">${direct ? `<button type="submit" class="btn primary" data-go="direct">${icon('hash')}${reg === 'in' ? 'ลงรับและออกเลขรับ' : 'ออกเลข'}</button>`
          : `<button type="button" class="btn secondary" data-go="draft">${icon('save')}บันทึกร่าง</button><button type="submit" class="btn primary" data-go="send">${icon('send')}ส่งขอเลข</button>`}
          <a class="btn ghost" href="${esc(href(''))}">ยกเลิก</a></div></form>`;
      UI.refreshIcons();
      const form = el.querySelector('form');
      el.querySelectorAll('[data-reg]').forEach((b) => b.addEventListener('click', () => { keep(form); reg = b.dataset.reg; draw(); }));
      el.querySelector('[data-pick]') && el.querySelector('[data-pick]').addEventListener('change', (e) => { keep(form); pending.push(...e.target.files); draw(); });
      form.secret && form.secret.addEventListener('change', () => { keep(form); if (form.secret.checked) { files = []; pending.length = 0; } draw(); });
      el.querySelectorAll('[data-rm]').forEach((b) => b.addEventListener('click', () => { keep(form); files.splice(+b.dataset.rm, 1); draw(); }));
      el.querySelectorAll('[data-rmp]').forEach((b) => b.addEventListener('click', () => { keep(form); pending.splice(+b.dataset.rmp, 1); draw(); }));
      el.querySelector('[data-go="draft"]') && el.querySelector('[data-go="draft"]').addEventListener('click', () => save(form, false));
      form.addEventListener('submit', (e) => { e.preventDefault(); if (!form.checkValidity()) { form.reportValidity(); return; } save(form, true); });
    };
    let kept = {};
    const keep = (form) => { kept = Object.fromEntries(new FormData(form).entries()); ['circular', 'secret'].forEach((k) => { kept[k] = form[k] ? form[k].checked : false; }); x = { ...(x || {}), ...kept }; };
    const save = async (form, send) => {
      const btns = form.querySelectorAll('button'); btns.forEach((b) => { b.disabled = true; });
      try {
        const v = Object.fromEntries(new FormData(form).entries());
        const secret = !!(form.secret && form.secret.checked);
        if (secret) { files = []; pending.length = 0; }
        if (!secret && (send || direct === 'in' || (direct && reg === 'in')) && !files.length && !pending.length && !(direct && reg !== 'in')) throw new Error('ต้องแนบไฟล์เอกสารอย่างน้อย 1 ไฟล์');
        for (const f of pending.splice(0)) files.push(await upload(eid, f));
        const p = { id: eid, reg, dept: v.dept || null, site: H().site, subject: v.subject, doc_date: v.doc_date, from_text: v.from_text, to_text: v.to_text,
          urgency: v.urgency, secret: !!(form.secret && form.secret.checked), circular: !!(form.circular && form.circular.checked), signer: v.signer, qty: v.qty,
          ext_no: v.ext_no, ext_date: v.ext_date, action_note: v.action_note, note: v.note, files };
        if (direct) {
          Object.assign(p, { requester_name: v.requester_name, seq: v.seq, sub: v.sub, recv_at: v.recv_at ? new Date(v.recv_at + ':00+07:00').toISOString() : '' });
          await rpc('sb_direct', { p });
          files.forEach(drive);
          UI.toast('ออกเลขเรียบร้อยแล้ว');
        } else {
          await rpc('sb_save', { p: { ...p, send } });
          UI.toast(send ? 'ส่งขอเลขแล้ว · รอธุรการกลางอนุมัติ' : 'บันทึกร่างแล้ว');
        }
        stale(); S.loadMe().then(() => { if (H().nav) H().nav(); });
        location.hash = href('?id=' + eid);
      } catch (e) { UI.toast('ไม่สำเร็จ: ' + e.message); btns.forEach((b) => { b.disabled = false; }); }
    };
    draw();
  }

  /* detail + clerk tools */
  async function detail(el, id) {
    await load(true);
    const x = S.list.find((r) => r.id === id);
    if (!x) { el.innerHTML = UI.empty('ไม่พบรายการ หรือคุณไม่มีสิทธิ์เปิดดู', 'lock'); return; }
    const { data: hist } = await db().from('sb_history').select('at,by_name,action,changes').eq('entry_id', id).order('at', { ascending: true }).limit(200);
    const mine = x.requester_id === uid(), rt = routesOf(id);
    const row = (k, v) => (v ? `<div class="srb-row"><dt>${esc(k)}</dt><dd>${v}</dd></div>` : '');
    const histTxt = (h) => {
      const c = h.changes || {}, parts = [];
      Object.keys(c).forEach((k) => {
        if (k === 'note') parts.push('เหตุผล: ' + c.note);
        else if (k === 'depts') parts.push('ฝ่าย: ' + (c.depts || []).map((d) => DEPT[d] || d).join(', '));
        else if (k === 'dept' && !Array.isArray(c[k])) parts.push('ฝ่าย: ' + (DEPT[c[k]] || c[k]));
        else if (Array.isArray(c[k]) && c[k].length === 2) parts.push(`${FIELD_TH[k] || k}: ${fmtV(c[k][0])} → ${fmtV(c[k][1])}`);
        else if (k === 'dir_note' && c[k]) parts.push('ผอ. สั่งการ: ' + c[k]);
      });
      return parts.join(' · ');
    };
    el.innerHTML = `<div class="card"><div class="card-head"><h3>${esc(regName(x))} ${x.doc_no ? 'เลขที่ ' + esc(x.doc_no) : ''}</h3><span>${badge(x)}${urg(x)}${secretB(x)}</span></div>
      <div class="card-body"><dl class="srb-dl">
        ${row('เรื่อง', esc(x.subject))}${row('ฝ่าย', esc(DEPT[x.dept] || ''))}${row('ที่ (ต้นทาง)', esc(x.ext_no || ''))}${row('ลงวันที่ (ต้นทาง)', esc(day(x.ext_date)))}
        ${row('รับวันที่', esc(when(x.recv_at)))}${row('จาก', esc(x.from_text || ''))}${row('ถึง', esc(x.to_text || ''))}${row('ลงวันที่', esc(day(x.doc_date)))}
        ${row('ผู้ลงนาม', esc(x.signer || ''))}${row('จำนวน', x.qty ? esc(x.qty + ' ใบ') : '')}${row('การปฏิบัติ', esc(x.action_note || ''))}${row('หมายเหตุ', esc(x.note || ''))}
        ${row('ผู้ขอ', esc((x.requester_name || '') + (x.sent_at ? ' · ส่ง ' + when(x.sent_at) : '')))}
        ${row('ออกเลขโดย', x.numbered_name ? esc(x.numbered_name + ' · ' + when(x.numbered_at)) : '')}
        ${row('ผอ. สั่งการ', esc(x.dir_note || ''))}
        ${x.reg === 'in' ? row('ส่งถึงฝ่าย', rt.length ? rt.map((r) => `<span class="srb-chip">${esc(DEPT[r.dept])}${isClerk() && x.status !== 'cancelled' ? `<button type="button" class="icon-btn" data-unroute="${esc(r.dept)}" aria-label="ถอนฝ่ายนี้">${icon('x', 'i16')}</button>` : ''}</span>`).join(' ') : '<span class="muted">ยังไม่ส่งฝ่าย</span>') : ''}
        ${row('ส่งกลับเพราะ', esc(x.status === 'returned' ? x.return_note || '' : ''))}${row('ยกเลิกเพราะ', esc(x.status === 'cancelled' ? x.cancel_note || '' : ''))}
      </dl>${filesHtml(x.files, 'ไฟล์เอกสาร')}${filesHtml(x.dir_files, 'ไฟล์คำสั่ง ผอ.')}</div>
      <div class="card-body srb-actions">
        ${mine && ['draft', 'returned'].includes(x.status) ? `<a class="btn primary" href="${esc(href('edit/' + x.id))}">${icon('pencil')}แก้ไขและส่ง</a>` : ''}
        ${mine && ['draft', 'pending', 'returned'].includes(x.status) ? `<button type="button" class="btn ghost" data-a="withdraw">${icon('x-circle')}ยกเลิกคำขอ</button>` : ''}
        ${isClerk() && x.status === 'pending' ? `<button type="button" class="btn primary" data-a="approve">${icon('check')}อนุมัติ · ออกเลข</button><button type="button" class="btn amber" data-a="return">${icon('undo-2')}ส่งกลับแก้ไข</button>` : ''}
        ${isClerk() && x.reg === 'in' && ['wait_dir', 'routed'].includes(x.status) ? `<button type="button" class="btn blue" data-a="route">${icon('send')}${x.status === 'routed' ? 'ส่งเพิ่มฝ่าย / แก้คำสั่ง ผอ.' : 'บันทึกคำสั่ง ผอ. และส่งฝ่าย'}</button>` : ''}
        ${isClerk() && x.status !== 'withdrawn' ? `<button type="button" class="btn secondary" data-a="edit">${icon('pencil')}แก้ไขข้อมูล / เลข</button>` : ''}
        ${isClerk() && x.status === 'cancelled' ? `<button type="button" class="btn secondary" data-a="restore">${icon('rotate-ccw')}เรียกคืนเลข</button>` : ''}
        ${isClerk() && !['cancelled', 'withdrawn'].includes(x.status) && x.doc_no ? `<button type="button" class="btn accent" data-a="cancel">${icon('ban')}ยกเลิกเลข</button>` : ''}
      </div></div>
      <div class="card"><div class="card-head"><h3>ประวัติ</h3></div><div class="card-body"><ol class="srb-hist">${(hist || []).map((h) => `<li><b>${esc(ACT[h.action] || h.action)}</b> · ${esc(h.by_name || '')} · <span class="muted">${esc(when(h.at))}</span>${histTxt(h) ? `<div class="small">${esc(histTxt(h))}</div>` : ''}</li>`).join('') || '<li class="muted">—</li>'}</ol></div></div>`;
    UI.refreshIcons(); bindFiles(el);
    const act = (a, p) => rpc('sb_clerk', { p_id: id, p_action: a, p: p || {} });
    const after = (msg) => { UI.toast(msg); stale(); S.loadMe().then(() => { if (H().nav) H().nav(); }); redraw(); };
    el.querySelectorAll('[data-unroute]').forEach((b) => b.addEventListener('click', async () => {
      if (await UI.confirm(`ถอน${DEPT[b.dataset.unroute]}ออกจากหนังสือนี้?`, { title: 'ถอนฝ่าย', ok: 'ถอนฝ่าย', tone: 'warn' })) {
        try { await act('unroute', { dept: b.dataset.unroute }); after('ถอนฝ่ายแล้ว'); } catch (e) { UI.toast('ไม่สำเร็จ: ' + e.message); }
      }
    }));
    const on = (a, fn) => { const b = el.querySelector(`[data-a="${a}"]`); if (b) b.addEventListener('click', fn); };
    on('withdraw', async () => {
      if (await UI.confirm('ยกเลิกคำขอเลขนี้?', { title: 'ยกเลิกคำขอ', ok: 'ยกเลิกคำขอ', tone: 'danger' })) {
        try { await rpc('sb_withdraw', { p_id: id }); after('ยกเลิกคำขอแล้ว'); } catch (e) { UI.toast('ไม่สำเร็จ: ' + e.message); }
      }
    });
    on('approve', () => UI.dialog({ title: 'อนุมัติและออกเลข', submitLabel: 'ออกเลข', body: `<p>${esc(regName(x))} · ${esc(x.subject)}</p>
        <div class="field"><label>เลข</label><div class="srb-num"><input class="input" name="seq" type="number" min="1" max="999999" inputmode="numeric" placeholder="ว่าง = เลขถัดไป"><span>/</span><input class="input" name="sub" type="number" min="0" max="99" inputmode="numeric" placeholder="แทรก"></div>
        <span class="help">ปกติเว้นว่างไว้ ระบบออกเลขถัดไปให้ · กรอกเลขเองเฉพาะกรณีด่วน (เลขซ้ำระบบไม่รับ)</span></div>`,
      onSubmit: async (v) => { const r = await act('approve', { seq: v.seq, sub: v.sub }); (x.files || []).forEach(drive); setTimeout(() => after('ออกเลข ' + (r && r.doc_no ? r.doc_no : '') + ' แล้ว'), 0); } }));
    on('return', () => UI.dialog({ title: 'ส่งกลับให้แก้ไข', submitLabel: 'ส่งกลับ', submitClass: 'accent', body: `<div class="field"><label>เหตุผล <span class="req">*</span></label><textarea class="textarea" name="note" minlength="3" maxlength="1000" required></textarea></div>`,
      onSubmit: async (v) => { await act('return', { note: v.note }); setTimeout(() => after('ส่งกลับแล้ว'), 0); } }));
    on('cancel', () => UI.dialog({ title: 'ยกเลิกเลข ' + (x.doc_no || ''), submitLabel: 'ยกเลิกเลข', submitClass: 'accent', body: `<p class="muted">เลขนี้จะยังอยู่ในทะเบียน ขึ้นว่า "ยกเลิก" และระบบจะไม่ออกเลขนี้ให้รายการอื่นเอง</p><div class="field"><label>เหตุผล <span class="req">*</span></label><textarea class="textarea" name="note" minlength="3" maxlength="1000" required></textarea></div>`,
      onSubmit: async (v) => { await act('cancel', { note: v.note }); setTimeout(() => after('ยกเลิกเลขแล้ว'), 0); } }));
    on('restore', async () => {
      if (await UI.confirm('เรียกคืนเลขนี้กลับมาใช้?', { title: 'เรียกคืนเลข', ok: 'เรียกคืน' })) {
        try { await act('restore'); after('เรียกคืนแล้ว'); } catch (e) { UI.toast('ไม่สำเร็จ: ' + e.message); }
      }
    });
    on('route', () => {
      const has = rt.map((r) => r.dept);
      const dlg = UI.dialog({ title: 'คำสั่ง ผอ. และส่งฝ่าย', submitLabel: 'บันทึกและส่ง', body: `<div class="field"><label>ผอ. สั่งการ (ตามที่เขียนบนหนังสือ)</label><textarea class="textarea" name="dir_note" maxlength="2000">${esc(x.dir_note || '')}</textarea></div>
          <div class="field"><label>ส่งถึงฝ่าย (เลือกได้หลายฝ่าย)</label><div class="srb-ticks">${Object.keys(DEPT).map((k) => `<label class="srb-tick"><input type="checkbox" name="d_${k}" ${has.includes(k) ? 'checked disabled' : ''}> ${esc(DEPT[k])}</label>`).join('')}</div>
          <span class="help">ธุรการฝ่าย หัวหน้าฝ่าย และรองผู้อำนวยการฝ่ายที่เลือกได้แจ้งเตือนและเปิดอ่านได้</span></div>
          <div class="field"><label>รูปหน้าที่ ผอ. เขียน (ถ้ามี)</label><input class="input" type="file" name="pic" accept=".pdf,.jpg,.jpeg,.png,.webp,image/*"></div>`,
        onSubmit: async (v, form) => {
          const depts = Object.keys(DEPT).filter((k) => form['d_' + k].checked && !has.includes(k));
          if (!depts.length && !has.length) throw new Error('เลือกอย่างน้อย 1 ฝ่าย');
          const p = { depts, dir_note: v.dir_note || '' };
          const f = form.pic && form.pic.files[0];
          if (f) { const path = await upload(id, f); p.dir_files = (x.dir_files || []).concat(path); }
          await act('route', p);
          (p.dir_files || []).forEach(drive);
          setTimeout(() => after('บันทึกและส่งฝ่ายแล้ว'), 0);
        } });
      return dlg;
    });
    on('edit', () => editDialog(x, act, after));
  }
  function editDialog(x, act, after) {
    const v = (k) => esc(x[k] == null ? '' : x[k]);
    const F = (label, html, full) => `<div class="field ${full ? 'full' : ''}"><label>${esc(label)}</label>${html}</div>`;
    UI.dialog({ title: 'แก้ไขข้อมูล / เลข', size: 'lg', submitLabel: 'บันทึกการแก้ไข', body: `<div class="notice warn">${icon('history', 'i16')} ทุกการแก้ไขถูกเก็บประวัติ (ใคร เมื่อไร ค่าเดิม → ค่าใหม่)</div><div class="form-grid">
        ${F('ทะเบียน', `<select class="select" name="reg">${Object.keys(REG).map((k) => `<option value="${k}" ${k === x.reg ? 'selected' : ''}>${esc(REG[k])}</option>`).join('')}</select>`)}
        ${F('ฝ่าย', `<select class="select" name="dept">${deptOptions(x.dept, true)}</select>`)}
        ${F('ปี (พ.ศ.)', `<input class="input" name="year" type="number" min="2500" max="2700" value="${v('year')}">`)}
        ${F('เลข / เลขแทรก', `<div class="srb-num"><input class="input" name="seq" type="number" min="1" max="999999" value="${v('seq')}"><span>/</span><input class="input" name="sub" type="number" min="0" max="99" value="${x.sub ? v('sub') : ''}" placeholder="แทรก"></div>`)}
        ${x.reg === 'cert' ? F('ถึงเลข', `<input class="input" name="seq_end" type="number" min="1" max="999999" value="${v('seq_end')}">`) + F('จำนวน', `<input class="input" name="qty" type="number" min="1" max="2000" value="${v('qty')}">`) : ''}
        ${x.reg === 'out' ? `<label class="srb-tick full"><input type="checkbox" name="circular" ${x.circular ? 'checked' : ''}> หนังสือเวียน (ว)</label>` : ''}
        ${F('เรื่อง', `<input class="input" name="subject" maxlength="500" value="${v('subject')}" required>`, true)}
        ${F('จาก', `<input class="input" name="from_text" maxlength="300" value="${v('from_text')}">`)}${F('ถึง', `<input class="input" name="to_text" maxlength="300" value="${v('to_text')}">`)}
        ${F('ลงวันที่', `<input class="input" name="doc_date" type="date" value="${v('doc_date')}">`)}${F('ชั้นความเร็ว', `<select class="select" name="urgency">${urgOptions(x.urgency)}</select>`)}
        ${x.reg === 'in' ? F('ที่ (ต้นทาง)', `<input class="input" name="ext_no" maxlength="120" value="${v('ext_no')}">`) + F('ลงวันที่ (ต้นทาง)', `<input class="input" name="ext_date" type="date" value="${v('ext_date')}">`) : ''}
        ${x.reg === 'order' ? F('ผู้ลงนาม', `<input class="input" name="signer" maxlength="200" value="${v('signer')}">`) : ''}
        ${F('ผู้ขอ', `<input class="input" name="requester_name" maxlength="200" value="${v('requester_name')}">`)}${F('การปฏิบัติ', `<input class="input" name="action_note" maxlength="500" value="${v('action_note')}">`)}
        ${F('หมายเหตุ', `<textarea class="textarea" name="note" maxlength="2000">${v('note')}</textarea>`, true)}
        <label class="srb-tick full"><input type="checkbox" name="secret" ${x.secret ? 'checked' : ''}> หนังสือลับ</label>
        ${F('เหตุผลที่แก้ (เก็บในประวัติ)', '<input class="input" name="why" maxlength="300">', true)}</div>`,
      onSubmit: async (val, form) => {
        const set = {};
        ['reg', 'dept', 'year', 'seq', 'seq_end', 'qty', 'subject', 'from_text', 'to_text', 'doc_date', 'urgency', 'ext_no', 'ext_date', 'signer', 'requester_name', 'action_note', 'note']
          .forEach((k) => { if (k in val && String(val[k] ?? '') !== String(x[k] ?? '')) set[k] = val[k]; });
        const sub = val.sub === '' ? 0 : +val.sub; if (sub !== (x.sub || 0)) set.sub = String(sub);
        ['circular', 'secret'].forEach((k) => { if (form[k] && form[k].checked !== !!x[k]) set[k] = form[k].checked; });
        if (!Object.keys(set).length) return;
        await act('edit', { set, note: val.why || '' });
        setTimeout(() => after('บันทึกการแก้ไขแล้ว'), 0);
      } });
  }
  const fmtV = (v) => (v == null || v === '' ? '—' : v === true ? 'ใช่' : v === false ? 'ไม่ใช่' : Array.isArray(v) ? v.length + ' ไฟล์' : DEPT[v] || REG[v] || URG[v] || String(v));

  /* settings: formats, start numbers, people */
  async function settingsPage(el) {
    if (!canSettings()) { el.innerHTML = UI.empty('เฉพาะธุรการกลางหลักหรือผู้ดูแลระบบ', 'lock'); return; }
    const [{ data: st }, people, staff] = await Promise.all([db().from('sb_settings').select('formats,starts').eq('id', 1).maybeSingle(), rpc('sb_people_list'), rpc('sb_staff')]);
    const fm = (st && st.formats) || {}, starts = (st && st.starts) || {}, cy = new Date().getFullYear() + 543;
    const FK = { memo: 'บันทึกข้อความ', in: 'หนังสือเข้า', order: 'คำสั่ง', adm: 'รับนักเรียน', out: 'หนังสือออก', circ: 'หนังสือเวียน', ann: 'ประกาศ', cert: 'เกียรติบัตร' };
    const roles = S.me.admin ? Object.keys(ROLE) : Object.keys(ROLE).filter((r) => r !== 'main');
    el.innerHTML = `<div class="card"><div class="card-head"><h3>ผู้รับผิดชอบงานสารบรรณ</h3></div><div class="card-body">
        <p class="muted small">ธุรการกลางหลักตั้งโดยผู้ดูแลระบบ TK ONE SERVICES · ธุรการกลางหลักตั้งผู้ช่วยและคนของแต่ละฝ่ายได้</p>
        <div class="tbl-wrap"><table class="tbl srb-tbl" data-no-page><thead><tr><th>ชื่อ</th><th>หน้าที่</th><th>ฝ่าย</th><th></th></tr></thead><tbody>
        ${(people || []).map((p) => `<tr><td>${esc(p.name)}</td><td>${esc(ROLE[p.role] || p.role)}</td><td>${esc(DEPT[p.dept] || '—')}</td><td>${p.role !== 'main' || S.me.admin ? `<button type="button" class="btn ghost sm" data-del="${esc(p.user_id)}|${esc(p.role)}|${esc(p.dept || '')}">${icon('trash-2', 'i16')}เอาออก</button>` : ''}</td></tr>`).join('') || '<tr><td colspan="4" class="muted">ยังไม่มี</td></tr>'}
        </tbody></table></div>
        <form class="srb-add" data-add><input class="input" name="who" list="srb-staff" placeholder="พิมพ์ชื่อบุคลากร" required aria-label="ชื่อบุคลากร"><datalist id="srb-staff">${(staff || []).map((s) => `<option value="${esc(s.name)}"></option>`).join('')}</datalist>
          <select class="select" name="role" aria-label="หน้าที่">${roles.map((r) => `<option value="${r}">${esc(ROLE[r])}</option>`).join('')}</select>
          <select class="select" name="dept" aria-label="ฝ่าย"><option value="">— ฝ่าย (สำหรับคนของฝ่าย) —</option>${Object.keys(DEPT).map((k) => `<option value="${k}">${esc(DEPT[k])}</option>`).join('')}</select>
          <button type="submit" class="btn primary">${icon('user-plus')}เพิ่ม</button></form></div></div>
      <div class="card"><div class="card-head"><h3>รูปแบบเลข</h3></div><form class="card-body" data-fmt><p class="muted small">{n} = เลข · {m} = เลขสุดท้ายของช่วง (เกียรติบัตร) · {y} = ปี พ.ศ.</p><div class="form-grid">
        ${Object.keys(FK).map((k) => `<div class="field"><label>${esc(FK[k])}</label><input class="input" name="${k}" maxlength="60" value="${esc(fm[k] || '{n}')}" required></div>`).join('')}</div>
        <button type="submit" class="btn primary">${icon('save')}บันทึกรูปแบบเลข</button></form></div>
      <div class="card"><div class="card-head"><h3>เลขเริ่มต้นของปี</h3></div><form class="card-body" data-start><p class="muted small">ใช้เมื่อเริ่มใช้ระบบกลางปี (ต่อจากเลขในชีตเดิม) · เลขถัดไป = มากกว่าเลขที่ใช้แล้ว หรือเลขเริ่มต้นนี้</p><div class="form-grid">
        ${Object.keys(REG).map((k) => `<div class="field"><label>${esc(REG[k])} ปี ${cy}</label><input class="input" name="${k}:${cy}" type="number" min="1" max="999999" value="${esc(starts[k + ':' + cy] || '')}" placeholder="1"></div>`).join('')}</div>
        <button type="submit" class="btn primary">${icon('save')}บันทึกเลขเริ่มต้น</button></form></div>`;
    UI.refreshIcons();
    const re = () => mount(el.closest('[data-sb-root]') || el, 'settings', new URLSearchParams());
    el.querySelectorAll('[data-del]').forEach((b) => b.addEventListener('click', async () => {
      const [u, r, d] = b.dataset.del.split('|');
      if (!(await UI.confirm('เอาหน้าที่นี้ออก?', { title: 'เอาออก', ok: 'เอาออก', tone: 'danger' }))) return;
      try { await rpc('sb_people_set', { p_user: u, p_role: r, p_dept: d || null, p_on: false }); UI.toast('เอาออกแล้ว'); re(); } catch (e) { UI.toast('ไม่สำเร็จ: ' + e.message); }
    }));
    el.querySelector('[data-add]').addEventListener('submit', async (e) => {
      e.preventDefault();
      const f = e.target, who = (staff || []).find((s) => s.name === f.who.value.trim());
      if (!who) { UI.toast('ไม่พบชื่อนี้ในรายชื่อบุคลากร · เลือกจากรายการ'); return; }
      const dept = f.role.value.startsWith('dept_') ? f.dept.value : null;
      if (f.role.value.startsWith('dept_') && !dept) { UI.toast('เลือกฝ่ายก่อน'); return; }
      try { await rpc('sb_people_set', { p_user: who.id, p_role: f.role.value, p_dept: dept, p_on: true }); UI.toast('เพิ่มแล้ว'); re(); } catch (err) { UI.toast('ไม่สำเร็จ: ' + err.message); }
    });
    el.querySelector('[data-fmt]').addEventListener('submit', async (e) => {
      e.preventDefault();
      try { await rpc('sb_settings_set', { p: { formats: Object.fromEntries(new FormData(e.target).entries()) } }); UI.toast('บันทึกรูปแบบเลขแล้ว'); S.loadMe(); } catch (err) { UI.toast('ไม่สำเร็จ: ' + err.message); }
    });
    el.querySelector('[data-start]').addEventListener('submit', async (e) => {
      e.preventDefault();
      const s = Object.fromEntries([...new FormData(e.target).entries()].filter(([, v]) => v));
      try { await rpc('sb_settings_set', { p: { starts: s } }); UI.toast('บันทึกเลขเริ่มต้นแล้ว'); } catch (err) { UI.toast('ไม่สำเร็จ: ' + err.message); }
    });
  }

  /* ---------- router ---------- */
  let redrawFn = null;
  const redraw = () => { if (redrawFn) redrawFn(); };
  async function mount(el, path, q) {
    path = String(path || '').replace(/^\/+/, '');
    q = q || new URLSearchParams();
    el.setAttribute('data-sb-root', '');
    if (!S.ready) await S.loadMe();
    if (!desk() && !q.get('id') && !['new', 'mine'].includes(path) && !path.startsWith('edit/')) path = 'mine';  // ordinary teacher: overview / register → คำขอของฉัน
    redrawFn = () => mount(el, path, q);
    const tabs = H().tabs === false ? '' : rel().map(([p, ic, label]) => `<a class="srb-tab ${(p === path || (p === '' && q.get('id'))) && !(p === '' && path) ? 'on' : ''}" href="${esc(href(p))}">${icon(ic, 'i16')}${esc(label)}</a>`).join('');
    el.innerHTML = `${tabs ? `<nav class="srb-tabs" aria-label="งานสารบรรณ">${tabs}</nav>` : ''}<div class="srb-page"><div class="muted">กำลังโหลด…</div></div>`;
    UI.refreshIcons();
    const page = el.querySelector('.srb-page');
    if (!S.ready) await S.loadMe();
    try {
      if (q.get('id')) await detail(page, q.get('id'));
      else if (path === '') await overview(page);
      else if (path === 'new') await formPage(page, null, q);
      else if (path.startsWith('edit/')) await formPage(page, path.slice(5), q);
      else if (['mine', 'queue', 'in'].includes(path)) await listPage(page, path);
      else if (path === 'reg') await regPage(page, q);
      else if (path === 'settings') await settingsPage(page);
      else await overview(page);
    } catch (e) { page.innerHTML = `<div class="notice warn">โหลดไม่สำเร็จ: ${esc(e.message || e)}</div>`; }
    UI.refreshIcons();
  }
  S.mount = mount;
  S.route = (path, q) => {
    const h = H();
    h.setPage(S.title(path), '<div id="srb-root"></div>');
    const el = document.getElementById('srb-root');
    if (el) mount(el, path, q);
  };
})();
