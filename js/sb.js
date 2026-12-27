/* งานสารบรรณ (TK ONE SERVICES) phase 1 = บันทึกข้อความภายใน (owner, 25 Dec 2026: "ใช่ 0123 เริ่มทำงานสารบรรณได้เลย").
   Flow: ครู → หัวหน้ากลุ่มงาน → รองผู้อำนวยการฝ่าย → ธุรการกลาง (ออกเลข "ที่ ธค. 0123/<ลำดับ>") → ผู้อำนวยการ → กลับไปที่ฝ่าย.
   The page only calls sb_* RPCs and reads sb_docs / sb_units under RLS: the database decides who sees and does what.
   Routes: #/sb (ภาพรวม), #/sb/new, #/sb/edit/<id>, #/sb/mine, #/sb/inbox, #/sb/reg (office), #/sb/units (TK admin), #/sb?id=<id>.
   Switch: tk_status().saraban (undefined = not installed). Files: private bucket sb-files, <memo id>/att-… | sign-<step>-…
   CSS prefix srb- (styles.css / repair.css own sb-). */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s), icon = (n, c) => UI.icon(n, c);
  const sb = () => T().Store.sb;
  const rpc = async (fn, args) => { const { data, error } = await sb().rpc(fn, args || {}); if (error) throw new Error(error.message); return data; };
  const day = (iso) => (iso ? new Date(iso).toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'long', year: 'numeric' }) : '');
  const when = (iso) => (iso ? new Date(iso).toLocaleString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit', hour: '2-digit', minute: '2-digit' }) : '');
  const URG = { normal: ['ปกติ', ''], urgent: ['ด่วน', 'b-warning'], most_urgent: ['ด่วนที่สุด', 'b-danger'] };
  const DEC = { approve: 'อนุมัติ', reject: 'ไม่อนุมัติ', ack: 'ทราบ' };
  const SCHOOL = 'โรงเรียนธรรมศาสตร์คลองหลวงวิทยาคม';
  const BUCKET = 'sb-files';
  const S = window.Sb = { me: { waiting: 0 }, list: null, at: 0, units: null, people: [] };
  const KIND = { memo: 'บันทึก', in: 'หนังสือรับ', out: 'หนังสือส่ง' };

  S.on = () => { const s = T().Store.tk; return !!(s && s.saraban !== undefined) && !T().hid('saraban'); };
  S.office = () => !!(S.me.clerk || S.me.director || S.me.admin);
  S.menu = () => [['sb', 'layout-dashboard', 'ภาพรวมสารบรรณ'], ['sb/new', 'file-plus', 'เขียนบันทึกข้อความ'], ['sb/mine', 'list', 'บันทึกของฉัน'],
    ['sb/inbox', 'inbox', S.me.waiting ? `รอฉันดำเนินการ (${S.me.waiting})` : 'รอฉันดำเนินการ'],
    ['sb/in', 'mail-open', S.office() ? 'หนังสือรับ' : 'หนังสือรับที่มอบหมายให้ฉัน'], ['sb/out', 'send', S.office() ? 'หนังสือส่ง' : 'ขอเลขหนังสือส่ง'],
    ...(S.office() ? [['sb/reg', 'book-open', 'ทะเบียนบันทึกข้อความ']] : []), ...(S.me.admin ? [['sb/units', 'network', 'โครงสร้างหน่วยงาน']] : [])];
  // one call at start / on a notice: what waits on me, my office roles, the number prefix
  S.loadMe = async () => { try { S.me = (await rpc('sb_me')) || { waiting: 0 }; } catch (e) { /* keep */ } return S.me; };
  S.onNotice = () => { S.at = 0; S.loadMe().then(() => { if (T().nav) T().nav(); if (/^#\/sb(\/|$|\?)/.test(location.hash)) T().render(); }); };

  // speed (owner, 27 Dec 2026): only this calendar year's items + anything still open, people embedded in the same request,
  // the unit list kept 10 minutes (the units page clears it after a change); "แสดงปีก่อนหน้า" sets S.allYears
  const PEOPLE = 'sb_doc_people(doc_id,user_id,user_name,unit_id,role,status,result,at)';
  const yearStart = () => { const y = Number(new Date().toLocaleString('en-US', { timeZone: 'Asia/Bangkok', year: 'numeric' })); return new Date(Date.UTC(y, 0, 1) - 7 * 3600e3).toISOString(); };
  const split = (rows) => { const ppl = []; (rows || []).forEach((x) => { (x.sb_doc_people || []).forEach((p) => ppl.push(p)); delete x.sb_doc_people; }); return ppl; };
  let pending = null;
  async function load(force) {
    if (!force && S.list && Date.now() - S.at < 60000) return S.list;
    if (pending) return pending;
    pending = (async () => {
      let q = sb().from('sb_docs').select('*,' + PEOPLE).order('created_at', { ascending: false }).limit(S.allYears ? 2000 : 500);
      if (!S.allYears) q = q.or(`created_at.gte.${yearStart()},status.not.in.(done,cancelled)`);
      const [{ data, error }, u] = await Promise.all([q,
        S.units && Date.now() - (S.unitsAt || 0) < 600000 ? { data: S.units } : sb().from('sb_units').select('id,kind,parent_id,name,head_id,sort,active').order('sort').order('name')]);
      if (error) throw new Error(error.message);
      if (u.data !== S.units) S.unitsAt = Date.now();
      S.people = split(data); S.list = data || []; S.units = u.data || []; S.at = Date.now();
      return S.list;
    })();
    try { return await pending; } finally { pending = null; }
  }
  // an older item opened from a link or a notice: read that one row (RLS decides) and keep it in the list
  S.one = async (id) => {
    let x = (S.list || []).find((r) => r.id === id);
    if (x || !/^[0-9a-f-]{36}$/.test(String(id))) return x;
    const { data } = await sb().from('sb_docs').select('*,' + PEOPLE).eq('id', id).limit(1);
    if (!data || !data.length) return null;
    S.people = S.people.concat(split(data)); S.list.push(data[0]); return data[0];
  };
  S.olderBtn = () => (S.allYears ? '' : `<button type="button" class="btn secondary" data-sb-older>${icon('history')}แสดงปีก่อนหน้า</button>`);
  document.addEventListener('click', (e) => { if (e.target.closest && e.target.closest('[data-sb-older]')) { S.allYears = true; S.at = 0; T().render(); } });
  const me = () => T().me();
  const unitName = (id) => ((S.units || []).find((u) => u.id === id) || {}).name || '';
  const myRow = (x) => S.people.find((p) => p.doc_id === x.id && p.user_id === me() && p.role === 'assign');
  const waitsOnMe = (x) => (x.status === 'head' && x.head_id === me()) || (x.status === 'deputy' && x.deputy_id === me())
    || (x.status === 'clerk' && S.me.clerk) || (x.status === 'director' && S.me.director) || (x.status === 'send' && S.me.clerk)
    || (x.status === 'assign' && !!myRow(x) && myRow(x).status !== 'done');
  S.waiting = () => (S.list || []).filter(waitsOnMe);
  function badge(x) {
    const m = { draft: x.return_at ? ['ส่งกลับแก้ไข', 'b-warning'] : ['ร่าง', 'b-neutral'], head: ['รอหัวหน้ากลุ่มงาน', 'b-info'], deputy: ['รอรองผู้อำนวยการ', 'b-info'],
      clerk: ['รอธุรการออกเลข', 'b-info'], director: [x.kind === 'memo' ? 'รอผู้อำนวยการ' : x.kind === 'in' ? 'รอผู้อำนวยการสั่งการ' : 'รอผู้อำนวยการลงนาม', 'b-info'],
      assign: ['รอผู้รับมอบดำเนินการ', 'b-info'], send: ['รอธุรการส่งหนังสือ', 'b-info'],
      done: x.kind === 'out' && x.director_decision === 'approve' ? ['ส่งแล้ว', 'b-success'] : x.kind === 'in' ? ['เสร็จสิ้น', 'b-success'] : [DEC[x.director_decision] ? 'ผอ. ' + DEC[x.director_decision] : 'เสร็จสิ้น', x.director_decision === 'reject' ? 'b-danger' : 'b-success'],
      cancelled: ['ยกเลิก', 'b-neutral'] }[x.status] || [x.status, 'b-neutral'];
    return `<span class="badge ${m[1]}">${esc(m[0])}</span>`;
  }
  const urg = (x) => (x.urgency && x.urgency !== 'normal' ? ` <span class="badge ${URG[x.urgency][1]}">${esc(URG[x.urgency][0])}</span>` : '');
  function table(list, empty) {
    if (!list.length) return UI.empty(empty, 'inbox');
    return `<div class="tbl-wrap srb-tbl"><table class="tbl"><thead><tr><th>เลขที่</th><th>เรื่อง</th><th>หน่วยงาน</th><th>เจ้าของเรื่อง</th><th>สถานะ</th><th></th></tr></thead><tbody>
      ${list.map((x) => `<tr><td>${esc(x.doc_no ? x.doc_no.replace(/^ที่ /, '') : '—')}<div class="muted small">${esc(when(x.submitted_at || x.created_at))}</div></td>
        <td>${x.kind !== 'memo' ? `<span class="badge b-neutral">${esc(KIND[x.kind] || '')}</span> ` : ''}${esc(x.subject)}${urg(x)}${x.secret ? ' <span class="badge b-danger">ลับ</span>' : ''}</td><td>${esc(unitName(x.unit_id))}</td><td>${esc(x.owner_name || '')}</td><td>${badge(x)}</td>
        <td><a class="btn ${waitsOnMe(x) ? 'primary' : 'secondary'} sm" href="#/sb?id=${esc(x.id)}">${icon(waitsOnMe(x) ? 'arrow-right' : 'eye', 'i16')}${waitsOnMe(x) ? 'ดำเนินการ' : 'ดู'}</a></td></tr>`).join('')}</tbody></table></div>`;
  }
  const loading = (title) => T().setPage(title, '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
  const fail = (title, e) => T().setPage(title, `<div class="notice warn">${esc(e.message || e)}</div>`);

  /* ---------- ภาพรวม ---------- */
  async function overview() {
    const here = location.hash; loading('งานสารบรรณ');
    try { await load(); } catch (e) { return fail('งานสารบรรณ', e); }
    if (location.hash !== here) return;
    const L = S.list, mine = L.filter((x) => x.owner_id === me() && x.kind === 'memo'), wait = S.waiting(), back = L.filter((x) => x.owner_id === me() && x.status === 'draft' && x.return_at);
    const year = new Date().getFullYear() + 543, issued = L.filter((x) => x.doc_year === year && x.kind === 'memo').length;
    const card = (label, n, href, tone, ic) => `<a class="stat card" href="#/${href}"><div class="stat-ic ${tone}">${icon(ic)}</div><div><div class="stat-label">${esc(label)}</div><div class="stat-val">${n}</div></div></a>`;
    T().setPage('งานสารบรรณ', `<div class="page-head acts-only"><div class="actions"><a class="btn primary" href="#/sb/new">${icon('file-plus')}เขียนบันทึกข้อความ</a>${S.me.clerk ? `<a class="btn green" href="#/sb/in/new">${icon('mail-plus')}ลงรับหนังสือ</a>` : ''}<a class="btn blue" href="#/sb/out/new">${icon('send')}ขอเลขหนังสือส่ง</a></div></div>
      <div class="grid g4 srb-cards">${card('รอฉันดำเนินการ', wait.length, 'sb/inbox', 'red', 'inbox')}${card('ถูกส่งกลับแก้ไข', back.length, 'sb/mine', 'amber', 'undo-2')}
        ${card('บันทึกของฉัน', mine.length, 'sb/mine', 'blue', 'list')}${S.office() ? card('ออกเลขแล้ว ปี ' + year, issued, 'sb/reg', 'green', 'book-open') : ''}</div>
      <div class="card"><div class="card-head"><h3>รอฉันดำเนินการ</h3></div><div class="card-body">${table(wait.slice(0, 20), 'ไม่มีบันทึกที่รอคุณ')}</div></div>
      <div class="card"><div class="card-head"><h3>บันทึกของฉันล่าสุด</h3><a class="small" href="#/sb/mine">ทั้งหมด</a></div><div class="card-body">${table(mine.slice(0, 5), 'ยังไม่มีบันทึก · กด "เขียนบันทึกข้อความ" เพื่อเริ่ม')}</div></div>`);
  }

  /* ---------- lists ---------- */
  async function listPage(kind) {
    const titles = { mine: 'บันทึกของฉัน', inbox: 'รอฉันดำเนินการ', reg: 'ทะเบียนบันทึกข้อความ' }, title = titles[kind];
    const here = location.hash; loading(title);
    try { await load(true); } catch (e) { return fail(title, e); }
    if (location.hash !== here) return;
    let L = kind === 'mine' ? S.list.filter((x) => x.owner_id === me() && x.kind === 'memo') : kind === 'inbox' ? S.waiting() : S.list.filter((x) => x.doc_seq && x.kind === 'memo');
    if (kind === 'reg') L = L.slice().sort((a, b) => (b.doc_year - a.doc_year) || (b.doc_seq - a.doc_seq));
    T().setPage(title, `${kind === 'reg' ? `<div class="page-head acts-only"><div class="actions"><button type="button" class="btn green" id="srb-csv">${icon('download')}ดาวน์โหลด CSV</button>${S.olderBtn()}</div></div>` : ''}
      <div class="card"><div class="card-body"><div class="tk-q"><input class="input" id="srb-q" type="search" maxlength="60" placeholder="ค้นหา เลขที่ / เรื่อง / เจ้าของเรื่อง / หน่วยงาน" aria-label="ค้นหา"></div><div id="srb-box">${table(L, 'ไม่มีรายการ')}</div></div></div>`);
    const box = document.getElementById('srb-box');
    document.getElementById('srb-q').addEventListener('input', (e) => {
      const s = e.target.value.trim().toLowerCase();
      const f = s ? L.filter((x) => [x.doc_no, x.subject, x.owner_name, unitName(x.unit_id), unitName(x.dept_id)].join(' ').toLowerCase().includes(s)) : L;
      box.innerHTML = table(f, 'ไม่พบรายการที่ตรงกับคำค้น'); UI.refreshIcons(); UI.paginate(box);
    });
    const csv = document.getElementById('srb-csv');
    if (csv) csv.addEventListener('click', () => {
      const q = (v) => `"${String(v == null ? '' : v).replace(/"/g, '""')}"`;
      const rows = [['เลขที่', 'ปี', 'วันที่ออกเลข', 'เรื่อง', 'เรียน', 'ฝ่าย', 'กลุ่มงาน', 'เจ้าของเรื่อง', 'ความเร่งด่วน', 'สถานะ', 'ผอ. สั่งการ']]
        .concat(L.map((x) => [x.doc_no, x.doc_year, when(x.clerk_at), x.subject, x.to_whom, unitName(x.dept_id), unitName(x.unit_id), x.owner_name, URG[x.urgency][0], x.status, DEC[x.director_decision] || '']));
      UI.download('ทะเบียนบันทึกข้อความ.csv', '\ufeff' + rows.map((r) => r.map(q).join(',')).join('\r\n'));
    });
  }

  /* ---------- write / edit ---------- */
  function groupOptions(cur) {
    const U = (S.units || []).filter((u) => u.active), depts = U.filter((u) => u.kind === 'dept');
    return depts.map((d) => { const g = U.filter((u) => u.kind === 'group' && u.parent_id === d.id); return g.length ? `<optgroup label="${esc(d.name)}">${g.map((u) => `<option value="${esc(u.id)}" ${u.id === cur ? 'selected' : ''}>${esc(u.name)}</option>`).join('')}</optgroup>` : ''; }).join('');
  }
  async function form(id) {
    const title = id ? 'แก้ไขบันทึกข้อความ' : 'เขียนบันทึกข้อความ', here = location.hash; loading(title);
    try { await load(true); } catch (e) { return fail(title, e); }
    if (location.hash !== here) return;
    const x = id ? S.list.find((r) => r.id === id) : null;
    if (id && (!x || x.owner_id !== me() || x.status !== 'draft')) return T().setPage(title, `<div class="card"><div class="card-body">${UI.empty('แก้ไขได้เฉพาะร่างของคุณ หรือบันทึกที่ถูกส่งกลับ', 'lock')}</div></div>`);
    const mid = x ? x.id : crypto.randomUUID(), opts = groupOptions(x && x.unit_id);
    let files = x ? (x.files || []).slice() : [], saved = !!x;
    T().setPage(title, `${x && x.return_at ? `<div class="notice warn">${icon('undo-2', 'i16')} ส่งกลับแก้ไขโดย ${esc(x.return_by || '')} (${esc(when(x.return_at))}): ${esc(x.return_note || '')}</div>` : ''}
      ${opts ? '' : `<div class="notice warn">${icon('info', 'i16')} ผู้ดูแลยังไม่ได้ตั้งโครงสร้างหน่วยงาน (ฝ่าย / กลุ่มงาน) · บันทึกร่างได้ แต่ส่งเรื่องไม่ได้</div>`}
      <form class="card" id="srb-f" novalidate><div class="card-body"><div class="form-grid">
        <div class="field full"><label>เรื่อง <span class="req">*</span></label><input class="input" name="subject" maxlength="300" required value="${esc(x ? x.subject : '')}"></div>
        <div class="field"><label>เรียน</label><input class="input" name="to_whom" maxlength="200" value="${esc(x ? x.to_whom : 'ผู้อำนวยการโรงเรียน')}"></div>
        <div class="field"><label>กลุ่มงาน (ฝ่าย) <span class="req">*</span></label><select class="select" name="unit_id"><option value="">— เลือก —</option>${opts}</select></div>
        <div class="field"><label>ตำแหน่งของผู้เขียน</label><input class="input" name="owner_title" maxlength="200" placeholder="เช่น ครู / ครูชำนาญการ" value="${esc(x ? x.owner_title || '' : '')}"></div>
        <div class="field"><label>ความเร่งด่วน</label><select class="select" name="urgency">${Object.entries(URG).map(([k, v]) => `<option value="${k}" ${x && x.urgency === k ? 'selected' : ''}>${v[0]}</option>`).join('')}</select></div>
        <div class="field full"><label>เนื้อความ</label><textarea class="input" name="body" rows="10" maxlength="20000" placeholder="พิมพ์เนื้อความของบันทึก หรือแนบไฟล์ด้านล่าง">${esc(x ? x.body : '')}</textarea></div>
        <div class="field full"><label>ไฟล์แนบ (PDF, Word หรือรูป ไม่เกิน 10 MB, สูงสุด 8 ไฟล์)</label><input type="file" id="srb-file" accept=".pdf,.doc,.docx,image/*" multiple><div id="srb-files" class="srb-files"></div></div>
        ${T().signField('ผู้เขียนบันทึก')}
      </div></div><div class="card-foot actions"><button type="button" class="btn secondary" id="srb-draft">${icon('save')}บันทึกร่าง</button>${x && !x.submitted_at ? `<button type="button" class="btn ghost" id="srb-del">${icon('trash-2')}ลบร่าง</button>` : ''}<button type="submit" class="btn primary">${icon('send')}ส่งเรื่อง</button></div></form>`);
    const f = document.getElementById('srb-f'), pad = T().signPad(f), fbox = document.getElementById('srb-files');
    const drawFiles = () => { fbox.innerHTML = files.map((a, i) => `<div class="srb-file">${icon(/pdf$/i.test(a.name) ? 'file-text' : 'paperclip', 'i16')}<span class="grow">${esc(a.name)}</span><button type="button" class="btn ghost sm" data-rm="${i}" aria-label="เอาไฟล์ออก">${icon('x', 'i16')}</button></div>`).join(''); UI.refreshIcons();
      fbox.querySelectorAll('[data-rm]').forEach((b) => b.addEventListener('click', () => { files.splice(Number(b.dataset.rm), 1); drawFiles(); })); };
    drawFiles();
    const payload = () => ({ id: mid, subject: f.subject.value.trim(), to_whom: f.to_whom.value.trim(), unit_id: f.unit_id.value || null, owner_title: f.owner_title.value.trim(), urgency: f.urgency.value, body: f.body.value, files });
    const busy = (on) => f.querySelectorAll('button').forEach((b) => { b.disabled = on; });
    const saveDraft = async () => { const r = await rpc('sb_memo_save', { p: payload() }); saved = true; return r; };
    document.getElementById('srb-file').addEventListener('change', async (e) => {
      const list = [...e.target.files]; e.target.value = '';
      if (!f.subject.value.trim() || f.subject.value.trim().length < 3) return UI.toast('ใส่เรื่องก่อนแนบไฟล์ (ระบบบันทึกร่างให้ก่อน)', 'error');
      busy(true);
      try {
        if (!saved) await saveDraft();
        for (const file of list) {
          if (files.length >= 8) { UI.toast('แนบได้สูงสุด 8 ไฟล์', 'error'); break; }
          if (file.size > 10 * 1024 * 1024) { UI.toast(`${file.name}: ใหญ่เกิน 10 MB`, 'error'); continue; }
          let blob = file, type = file.type, ext = (file.name.split('.').pop() || '').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 5);
          if (/^image\//.test(type)) { blob = await UI.shrinkImage(file, 1600, 0.85); type = 'image/jpeg'; ext = 'jpg'; }
          const path = `${mid}/att-${Date.now()}-${files.length}.${ext || 'bin'}`;
          const { error } = await sb().storage.from(BUCKET).upload(path, blob, { contentType: type || 'application/octet-stream', upsert: false });
          if (error) throw new Error(error.message);
          files.push({ path, name: file.name.slice(0, 200), type });
        }
        await saveDraft(); drawFiles();
      } catch (err) { UI.toast(err.message, 'error'); } finally { busy(false); }
    });
    document.getElementById('srb-draft').addEventListener('click', async () => {
      if (f.subject.value.trim().length < 3) return UI.toast('ใส่เรื่องอย่างน้อย 3 ตัวอักษร', 'error');
      busy(true);
      try { await saveDraft(); UI.toast('บันทึกร่างแล้ว', 'success'); location.hash = '#/sb?id=' + mid; } catch (err) { UI.toast(err.message, 'error'); } finally { busy(false); }
    });
    const del = document.getElementById('srb-del');
    if (del) del.addEventListener('click', async () => {
      if (!(await UI.confirm('ลบร่างบันทึกนี้?', { title: 'ลบร่าง', ok: 'ลบ', tone: 'danger' }))) return;
      try { await rpc('sb_memo_delete', { p_id: mid }); UI.toast('ลบร่างแล้ว', 'success'); location.hash = '#/sb/mine'; } catch (err) { UI.toast(err.message, 'error'); }
    });
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const p = payload(), miss = [];
      if (p.subject.length < 3) miss.push('เรื่อง');
      if (!p.unit_id) miss.push('กลุ่มงาน');
      if (p.body.trim().length < 3 && !files.length) miss.push('เนื้อความหรือไฟล์แนบ');
      if (pad.empty()) miss.push('ลายมือชื่อ');
      if (miss.length) return UI.toast('กรอกให้ครบก่อนส่ง: ' + miss.join(', '), 'error');
      if (!(await UI.confirm('ส่งบันทึกข้อความตามลำดับ หัวหน้ากลุ่มงาน → รองผู้อำนวยการ → ธุรการ → ผู้อำนวยการ? ส่งแล้วแก้ไขไม่ได้ จนกว่าจะถูกส่งกลับ', { title: 'ส่งเรื่อง', ok: 'ส่งเรื่อง' }))) return;
      busy(true);
      try {
        if (!saved) await saveDraft();
        const path = `${mid}/sign-own-${Date.now()}.jpg`;
        const { error } = await sb().storage.from(BUCKET).upload(path, await pad.blob(), { contentType: 'image/jpeg', upsert: false });
        if (error) throw new Error(error.message);
        await rpc('sb_memo_save', { p: { ...p, submit: true, sign: path } });
        UI.toast('ส่งเรื่องแล้ว', 'success'); S.at = 0; location.hash = '#/sb?id=' + mid;
      } catch (err) { UI.toast(err.message, 'error'); } finally { busy(false); }
    });
  }

  /* ---------- the memo sheet (screen + print) ---------- */
  const pic = (p) => UI.picImg(BUCKET, p, 'alt=""');
  const lines = (s) => esc(s || '').replace(/\n/g, '<br>');
  function sheet(x) {
    const sg = (sign, name, title, at) => `<div class="srb-sg"><div class="srb-sl">${sign ? pic(sign) : ''}</div><div>( ${esc(name || '................................')} )</div>${title ? `<div>${esc(title)}</div>` : ''}${at ? `<div class="srb-at">${esc(day(at))}</div>` : ''}</div>`;
    const box = (head, note, sign, name, title, at) => `<div class="srb-op"><b>${esc(head)}</b>${note ? `<p>${lines(note)}</p>` : '<p class="srb-dots">........................................................</p>'}${sg(sign, name, title, at)}</div>`;
    return `<div class="srb-sheet">
      <h1>บันทึกข้อความ</h1>
      <p><b>ส่วนราชการ</b> ${esc([unitName(x.unit_id), unitName(x.dept_id), SCHOOL].filter(Boolean).join(' '))}</p>
      <p class="srb-two"><span><b>ที่</b> ${esc(x.doc_no ? x.doc_no.replace(/^ที่ /, '') : '(รอธุรการออกเลข)')}</span><span><b>วันที่</b> ${esc(day(x.submitted_at || x.created_at))}</span></p>
      <p><b>เรื่อง</b> ${esc(x.subject)}${urg(x)}</p><hr>
      <p><b>เรียน</b> ${esc(x.to_whom)}</p>
      <div class="srb-body">${lines(x.body)}</div>
      ${(x.files || []).length ? `<p class="srb-att"><b>สิ่งที่ส่งมาด้วย</b> ${(x.files || []).map((a, i) => `<a href="#" data-file="${esc(a.path)}">${i + 1}. ${esc(a.name)}</a>`).join(' ')}</p>` : ''}
      ${sg(x.owner_sign, x.owner_name, x.owner_title, x.submitted_at)}
      <div class="srb-ops">
        ${x.head_id || x.head_sign ? box('ความเห็นหัวหน้ากลุ่มงาน', x.head_note, x.head_sign, x.head_name, 'หัวหน้า' + unitName(x.unit_id), x.head_at) : ''}
        ${box('ความเห็นรองผู้อำนวยการ', x.deputy_note, x.deputy_sign, x.deputy_name, 'รองผู้อำนวยการ' + unitName(x.dept_id).replace(/^ฝ่าย/, ' ฝ่าย'), x.deputy_at)}
        <div class="srb-op"><b>ธุรการกลาง</b><p>${x.doc_no ? `ลงทะเบียนแล้ว ${esc(x.doc_no)}` : '(รอออกเลข)'}${x.clerk_note ? '<br>' + lines(x.clerk_note) : ''}</p><div class="srb-sg"><div>${esc(x.clerk_name || '')}</div>${x.clerk_at ? `<div class="srb-at">${esc(day(x.clerk_at))}</div>` : ''}</div></div>
        ${box('คำสั่งการผู้อำนวยการ', [DEC[x.director_decision], x.director_note].filter(Boolean).join(' · '), x.director_sign, x.director_name, 'ผู้อำนวยการ' + SCHOOL, x.director_at)}
      </div></div>`;
  }
  async function openFile(path) {
    const { data, error } = await sb().storage.from(BUCKET).createSignedUrl(path, 600);
    if (error || !data) return UI.toast('เปิดไฟล์ไม่ได้', 'error');
    return data.signedUrl;
  }

  /* ---------- one memo ---------- */
  async function detail(id) {
    const here = location.hash; loading('บันทึกข้อความ');
    try { await load(true); } catch (e) { return fail('บันทึกข้อความ', e); }
    if (location.hash !== here) return;
    const x = await S.one(id).catch(() => null);
    if (location.hash !== here) return;
    if (x && x.kind !== 'memo' && S.io) return S.io.detail(x);
    if (!x) return T().setPage('บันทึกข้อความ', `<div class="card"><div class="card-body">${UI.empty('ไม่พบบันทึกนี้ หรือคุณไม่มีสิทธิ์ดู', 'search-x')}</div></div>`);
    const btn = (a, label, cls, ic) => `<button type="button" class="btn ${cls}" data-act="${a}">${icon(ic)}${label}</button>`;
    const acts = [];
    if (x.owner_id === me() && x.status === 'draft') acts.push(`<a class="btn primary" href="#/sb/edit/${esc(x.id)}">${icon('pencil')}แก้ไข / ส่งเรื่อง</a>`);
    if (waitsOnMe(x)) {
      if (x.status === 'head' || x.status === 'deputy') acts.push(btn('sign', 'ลงนาม เห็นควรเสนอ', 'primary', 'pen-line'));
      if (x.status === 'clerk') acts.push(btn('register', 'ออกเลขบันทึก', 'primary', 'hash'));
      if (x.status === 'director') acts.push(btn('decide', 'สั่งการ + ลงนาม', 'primary', 'stamp'));
      acts.push(btn('return', 'ส่งกลับแก้ไข', 'amber', 'undo-2'));
    }
    if (x.owner_id === me() && ['draft', 'head', 'deputy'].includes(x.status) && x.submitted_at) acts.push(btn('cancel', 'ยกเลิกเรื่อง', 'ghost', 'x'));
    acts.push(btn('print', 'พิมพ์ / PDF', 'secondary', 'printer'));
    if (canDrive(x)) acts.push(btn('drive', 'ส่งสำเนาเข้า Google Drive', 'green', 'cloud-upload'));
    const log = (x.log || []).slice().reverse().map((l) => `<li><b>${esc(l.action || '')}</b> · ${esc(l.by || '')} <span class="muted small">${esc(when(l.at))}</span>${l.note ? `<div class="small">${esc(l.note)}</div>` : ''}</li>`).join('');
    T().setPage('บันทึกข้อความ', `<div class="page-head acts-only"><div class="actions">${acts.join('')}</div></div>
      ${x.status === 'draft' && x.return_at ? `<div class="notice warn">${icon('undo-2', 'i16')} ส่งกลับแก้ไขโดย ${esc(x.return_by || '')}: ${esc(x.return_note || '')}</div>` : ''}
      <div class="srb-wrap"><div class="card"><div class="card-body"><div class="srb-head">${badge(x)} <span class="muted small">ขั้นตอน: ผู้เขียน → หัวหน้ากลุ่มงาน → รองผู้อำนวยการ → ธุรการ → ผู้อำนวยการ</span></div>${sheet(x)}</div></div>
      <div class="card"><div class="card-head"><h3>ประวัติ</h3></div><div class="card-body"><ul class="srb-log">${log}</ul></div></div></div>`);
    UI.hydratePhotos(document.getElementById('content'));
    document.querySelectorAll('[data-file]').forEach((a) => a.addEventListener('click', async (e) => {
      e.preventDefault(); const w = window.open('', '_blank'); const u = await openFile(a.dataset.file);
      if (u && w) { w.opener = null; w.location.href = u; } else if (w) w.close();
    }));
    document.querySelectorAll('[data-act]').forEach((b) => b.addEventListener('click', () => action(x, b.dataset.act)));
  }

  async function action(x, a) {
    if (a === 'print') return printMemo(x);
    if (a === 'drive') return toDrive(x, false);
    if (a === 'cancel') {
      if (!(await UI.confirm('ยกเลิกบันทึกนี้? ยกเลิกแล้วส่งต่อไม่ได้', { title: 'ยกเลิกเรื่อง', ok: 'ยกเลิกเรื่อง', tone: 'danger' }))) return;
      try { await rpc('sb_memo_action', { p_id: x.id, p_action: 'cancel', p: {} }); UI.toast('ยกเลิกแล้ว', 'success'); T().render(); } catch (e) { UI.toast(e.message, 'error'); }
      return;
    }
    if (a === 'register') {
      if (!(await UI.confirm(`ออกเลขบันทึก "${S.me.prefix || ''}/ลำดับถัดไป" แล้วเสนอผู้อำนวยการ?`, { title: 'ออกเลขบันทึก', ok: 'ออกเลข' }))) return;
      try { await rpc('sb_memo_action', { p_id: x.id, p_action: 'register', p: {} }); UI.toast('ออกเลขแล้ว ส่งถึงผู้อำนวยการ', 'success'); await S.loadMe(); T().nav(); T().render(); } catch (e) { UI.toast(e.message, 'error'); }
      return;
    }
    const sign = a === 'sign' || a === 'decide', step = { head: 'head', deputy: 'dep', director: 'dir' }[x.status];
    const body = `${a === 'decide' ? `<div class="field"><label>คำสั่งการ <span class="req">*</span></label><div class="srb-dec">${Object.entries(DEC).map(([k, v]) => `<label><input type="radio" name="decision" value="${k}" ${k === 'approve' ? 'checked' : ''}> ${v}</label>`).join('')}</div></div>` : ''}
      <div class="field"><label>${a === 'return' ? 'เหตุผลที่ส่งกลับแก้ไข <span class="req">*</span>' : 'ความเห็น'}</label><textarea class="input" name="note" rows="3" maxlength="2000">${a === 'sign' ? 'เห็นควรเสนอ' : ''}</textarea></div>
      ${sign ? T().signField('') : ''}`;
    const d = UI.dialog({ title: { sign: 'ลงนาม', decide: 'สั่งการ + ลงนาม', return: 'ส่งกลับแก้ไข' }[a], body, submitLabel: { sign: 'ลงนาม ส่งต่อ', decide: 'สั่งการ', return: 'ส่งกลับ' }[a],
      onSubmit: async (data, form) => {
        const note = form.note.value.trim();
        if (a === 'return' && note.length < 3) { UI.toast('ใส่เหตุผลที่ส่งกลับแก้ไข', 'error'); return false; }
        const p = { note };
        if (sign) {
          if (pad.empty()) { UI.toast('ลงลายมือชื่อก่อน', 'error'); return false; }
          const path = `${x.id}/sign-${step}-${Date.now()}.jpg`;
          const { error } = await sb().storage.from(BUCKET).upload(path, await pad.blob(), { contentType: 'image/jpeg', upsert: false });
          if (error) { UI.toast(error.message, 'error'); return false; }
          p.sign = path;
        }
        if (a === 'decide') p.decision = (form.querySelector('[name=decision]:checked') || {}).value;
        try { await rpc('sb_memo_action', { p_id: x.id, p_action: a === 'decide' ? 'decide' : a, p }); }
        catch (e) { UI.toast(e.message, 'error'); return false; }
        UI.toast(a === 'return' ? 'ส่งกลับให้เจ้าของเรื่องแล้ว' : a === 'decide' ? 'สั่งการแล้ว · กำลังเก็บสำเนาเข้า Google Drive' : 'บันทึกแล้ว ส่งต่อขั้นถัดไป', 'success');
        await S.loadMe(); T().nav(); T().render();
        if (a === 'decide') load(true).then(() => { const y = S.list.find((r) => r.id === x.id); if (y && y.status === 'done') toDrive(y, true); }).catch(() => {});
        return true;
      } });
    const pad = sign ? T().signPad(d.form) : null;
  }

  /* ---------- Drive copy of a finished memo: PDF drawn here, saved as sb-files/<id>/memo.pdf, the shared retry copies it to Drive ---------- */
  function canDrive(x) {
    if (x.status !== 'done' || !x.doc_seq) return false;
    const m = S.me || {};
    return x.owner_id === me() || x.clerk_id === me() || x.director_id === me() || !!(m.clerk || m.director || m.admin);
  }
  const libs = {};
  function script(src) {
    if (!libs[src]) libs[src] = new Promise((ok, no) => { const s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = () => { delete libs[src]; no(new Error('โหลดตัวสร้าง PDF ไม่สำเร็จ')); }; document.head.appendChild(s); });
    return libs[src];
  }
  async function memoPdf(x) {
    await Promise.all([script('js/vendor/html2canvas-1.4.1.min.js'), script('js/vendor/jspdf-2.5.1.umd.min.js')]);
    const stage = document.createElement('div');
    stage.className = 'srb-pdf'; stage.setAttribute('aria-hidden', 'true');
    stage.innerHTML = sheet(x);
    stage.querySelectorAll('[data-file]').forEach((a) => a.removeAttribute('href'));
    document.body.appendChild(stage);
    try {
      await UI.hydratePhotos(stage);
      await Promise.all([...stage.querySelectorAll('img')].map((i) => (i.complete ? 0 : new Promise((ok) => { i.onload = i.onerror = ok; }))));
      try { await Promise.all([document.fonts.load('16pt "TH Sarabun New"'), document.fonts.load('bold 16pt "TH Sarabun New"')]); } catch (e) { /* draw anyway */ }
      const canvas = await window.html2canvas(stage, { scale: 2, useCORS: true, backgroundColor: '#ffffff', logging: false, windowWidth: 794 });
      const pdf = new window.jspdf.jsPDF({ unit: 'pt', format: 'a4', orientation: 'portrait' });
      const W = 595.28, H = 841.89, pagePx = Math.floor(canvas.width * H / W);
      for (let y = 0, n = 0; y < canvas.height; y += pagePx, n++) {
        const h = Math.min(pagePx, canvas.height - y), c = document.createElement('canvas');
        c.width = canvas.width; c.height = h;
        const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, h); g.drawImage(canvas, 0, y, canvas.width, h, 0, 0, canvas.width, h);
        if (n) pdf.addPage();
        pdf.addImage(c.toDataURL('image/jpeg', 0.9), 'JPEG', 0, 0, W, h * W / canvas.width);
      }
      return pdf.output('blob');
    } finally { stage.remove(); }
  }
  let driving = false;
  async function toDrive(x, quiet) {
    if (driving) return; driving = true;
    try {
      const blob = await memoPdf(x), path = `${x.id}/memo.pdf`;
      const { error } = await sb().storage.from(BUCKET).upload(path, blob, { contentType: 'application/pdf', upsert: true });
      if (error) throw new Error('บันทึกไฟล์ PDF ไม่สำเร็จ: ' + error.message);
      sb().functions.invoke('drive-sync', { body: { bucket: BUCKET, path } }).catch(() => { /* the 15-minute retry copies it */ });
      UI.toast('เก็บ PDF แล้ว · สำเนาจะเข้า Google Drive (งานสารบรรณ) ภายในประมาณ 15–30 นาที', 'success');
    } catch (e) { UI.toast(e.message || 'ส่งสำเนาเข้า Drive ไม่สำเร็จ', quiet ? 'info' : 'error'); }
    finally { driving = false; }
  }

  async function printMemo(x) {
    const box = document.getElementById('print-sheet');
    box.innerHTML = `<div class="srb-print">${sheet(x)}</div>`;
    await UI.hydratePhotos(box);
    await Promise.all([...box.querySelectorAll('img')].map((i) => (i.complete ? 0 : new Promise((ok) => { i.onload = i.onerror = ok; }))));
    try { await Promise.all([document.fonts.load('16pt "TH Sarabun New"'), document.fonts.load('bold 16pt "TH Sarabun New"')]); } catch (e) { /* print anyway */ }
    const title = document.title; document.title = 'บันทึกข้อความ ' + (x.doc_no || x.subject).replace(/[\\/:*?"<>|]/g, '-');
    document.body.classList.add('printing-sheet');
    const done = () => { document.body.classList.remove('printing-sheet'); box.innerHTML = ''; document.title = title; window.removeEventListener('afterprint', done); };
    window.addEventListener('afterprint', done);
    window.print();
  }

  /* ---------- โครงสร้างหน่วยงาน (TK admin) ---------- */
  async function unitsPage() {
    const here = location.hash; loading('โครงสร้างหน่วยงาน');
    if (!S.me.admin) return T().setPage('โครงสร้างหน่วยงาน', `<div class="card"><div class="card-body">${UI.empty('เฉพาะผู้ดูแลระบบ TK ONE', 'lock')}</div></div>`);
    let staff;
    try { const [st] = await Promise.all([rpc('repair_staff_list'), load(true)]); staff = st || []; } catch (e) { return fail('โครงสร้างหน่วยงาน', e); }
    if (location.hash !== here) return;
    const nm = (id) => { const s = staff.find((p) => p.id === id); return s ? s.name || s.email : ''; };
    const U = S.units, depts = U.filter((u) => u.kind === 'dept');
    const row = (u, lead) => `<tr class="${u.active ? '' : 'srb-off'}"><td>${lead}${esc(u.name)}${u.active ? '' : ' <span class="badge b-neutral">ซ่อนอยู่</span>'}</td><td>${esc(nm(u.head_id)) || '<span class="muted">ยังไม่ได้ตั้ง</span>'}</td>
      <td><button type="button" class="btn secondary sm" data-ed="${esc(u.id)}">${icon('pencil', 'i16')}แก้ไข</button></td></tr>`;
    T().setPage('โครงสร้างหน่วยงาน', `<div class="page-head acts-only"><div class="actions"><button type="button" class="btn primary" id="srb-adddept">${icon('plus')}เพิ่มฝ่าย</button><button type="button" class="btn green" id="srb-addgrp" ${depts.length ? '' : 'disabled'}>${icon('plus')}เพิ่มกลุ่มงาน</button></div></div>
      <div class="card"><div class="card-head"><h3>เลขหนังสือ</h3></div><div class="card-body"><form id="srb-pre" class="srb-pre"><div class="field grow"><label>รหัสหน้าเลข (ออกเป็น "ที่ รหัส/ลำดับ" เริ่มลำดับใหม่ทุกปี พ.ศ.)</label><input class="input" name="prefix" maxlength="40" value="${esc(S.me.prefix || 'ธค. 0123')}"></div><button class="btn secondary" type="submit">${icon('save')}บันทึก</button></form></div></div>
      <div class="card"><div class="card-head"><h3>ฝ่าย / กลุ่มงาน</h3></div><div class="card-body"><p class="muted small" style="margin-top:0">หัวหน้าของฝ่าย = รองผู้อำนวยการที่ลงนามขั้นที่ 2 · หัวหน้าของกลุ่มงาน = ผู้ลงนามขั้นที่ 1 · ผู้ทำหน้าที่ธุรการกลาง / ผู้อำนวยการ ตั้งที่ ผู้ใช้และสิทธิ์</p>
      ${U.length ? `<div class="tbl-wrap srb-tbl"><table class="tbl" data-no-page><thead><tr><th>หน่วยงาน</th><th>หัวหน้า</th><th></th></tr></thead><tbody>
        ${depts.map((dp) => row(dp, `${icon('building-2', 'i16')} `) + U.filter((g) => g.kind === 'group' && g.parent_id === dp.id).map((g) => row(g, '<span class="srb-indent">└</span> ')).join('')).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีหน่วยงาน · กด "เพิ่มฝ่าย" เพื่อเริ่ม', 'network')}</div></div>`);
    document.getElementById('srb-pre').addEventListener('submit', async (e) => {
      e.preventDefault();
      try { const v = await rpc('sb_settings_set', { p_prefix: e.target.prefix.value }); S.me.prefix = v; UI.toast('บันทึกรหัสแล้ว', 'success'); } catch (err) { UI.toast(err.message, 'error'); }
    });
    const people = `<option value="">— ยังไม่ตั้ง —</option>${staff.map((p) => `<option value="${esc(p.id)}">${esc(p.name || p.email)}</option>`).join('')}`;
    const edit = (u, kind) => {
      const d = UI.dialog({ title: (u ? 'แก้ไข' : 'เพิ่ม') + (kind === 'dept' ? 'ฝ่าย' : 'กลุ่มงาน'),
        body: `${kind === 'group' ? `<div class="field"><label>อยู่ในฝ่าย <span class="req">*</span></label><select class="select" name="parent_id">${depts.map((dp) => `<option value="${esc(dp.id)}" ${u && u.parent_id === dp.id ? 'selected' : ''}>${esc(dp.name)}</option>`).join('')}</select></div>` : ''}
          <div class="field"><label>ชื่อ <span class="req">*</span></label><input class="input" name="name" maxlength="200" required value="${esc(u ? u.name : '')}"></div>
          <div class="field"><label>${kind === 'dept' ? 'รองผู้อำนวยการฝ่าย' : 'หัวหน้ากลุ่มงาน'}</label><select class="select" name="head_id">${people}</select></div>
          <div class="field"><label>ลำดับที่แสดง</label><input class="input" name="sort" type="number" min="0" max="999" value="${u ? u.sort : 0}"></div>
          ${u ? `<label class="srb-chk"><input type="checkbox" name="active" ${u.active ? 'checked' : ''}> ใช้งานอยู่ (เอาออกเพื่อซ่อนจากแบบฟอร์ม)</label>` : ''}`,
        submitLabel: 'บันทึก',
        footer: `${u ? `<button type="button" class="btn ghost" data-del>${icon('trash-2')}ลบ</button>` : ''}<button type="button" class="btn ghost" data-close>ยกเลิก</button><button type="submit" class="btn primary">บันทึก</button>`,
        onSubmit: async (data, form) => {
          if (form.name.value.trim().length < 2) { UI.toast('ใส่ชื่อ', 'error'); return false; }
          try {
            await rpc('sb_unit_save', { p: { id: u ? u.id : null, kind, parent_id: form.parent_id ? form.parent_id.value : null, name: form.name.value.trim(), head_id: form.head_id.value || null,
              sort: Number(form.sort.value) || 0, active: form.active ? form.active.checked : true } });
          } catch (e) { UI.toast(e.message, 'error'); return false; }
          UI.toast('บันทึกแล้ว', 'success'); S.units = null; S.unitsAt = 0; unitsPage(); return true;
        } });
      if (u && u.head_id) d.form.head_id.value = u.head_id;
      const del = d.form.closest('.dialog') && d.form.closest('.dialog').querySelector('[data-del]');
      if (del) del.addEventListener('click', async () => {
        if (!(await UI.confirm(`ลบ "${u.name}"? ถ้ามีบันทึกหรือกลุ่มงานอ้างอิงอยู่ ระบบจะซ่อนแทนการลบ`, { title: 'ลบหน่วยงาน', ok: 'ลบ', tone: 'danger' }))) return;
        try { const r = await rpc('sb_unit_delete', { p_id: u.id }); UI.toast(r === 'hidden' ? 'มีข้อมูลอ้างอิงอยู่ จึงซ่อนไว้แทน' : 'ลบแล้ว', 'success'); d.close(); S.units = null; unitsPage(); } catch (e) { UI.toast(e.message, 'error'); }
      });
    };
    document.getElementById('srb-adddept').addEventListener('click', () => edit(null, 'dept'));
    document.getElementById('srb-addgrp').addEventListener('click', () => edit(null, 'group'));
    document.querySelectorAll('[data-ed]').forEach((b) => b.addEventListener('click', () => { const u = U.find((v) => v.id === b.dataset.ed); edit(u, u.kind); }));
  }

  // shared with js/sbio.js (หนังสือรับ / ส่ง)
  S._ = { rpc, sb, esc, icon, day, when, URG, BUCKET, SCHOOL, KIND, load, me, unitName, waitsOnMe, myRow, badge, urg, table, loading, fail, openFile, groupOptions };
  S.route = (sub, q) => {
    if (q.get('id')) return detail(q.get('id'));
    if (sub === 'new') return form(null);
    if (sub.startsWith('edit/')) return form(sub.slice(5));
    if (sub === 'mine' || sub === 'inbox') return listPage(sub);
    if (sub === 'reg') return S.office() ? listPage('reg') : T().setPage('ทะเบียนบันทึกข้อความ', `<div class="card"><div class="card-body">${UI.empty('เฉพาะธุรการกลาง ผู้อำนวยการ และผู้ดูแลระบบ', 'lock')}</div></div>`);
    if (sub === 'units') return unitsPage();
    if (/^(in|out)(\/|$)/.test(sub) && S.io) return S.io.route(sub, q);
    return overview();
  };
})();
