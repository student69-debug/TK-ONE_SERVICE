/* งานสารบรรณ phase 2 = หนังสือรับ / หนังสือส่ง (owner, 25 Dec 2026: "เริ่มทำหนังสือรับ / ส่งได้เลย").
   หนังสือรับ: ธุรการ ลงรับ (เลขรับ n, new series each พ.ศ.) → ผอ. สั่งการ + มอบหมาย + ลงนาม → ผู้รับมอบ รับทราบ / ดำเนินการแล้ว.
   หนังสือส่ง: ครู / ธุรการ ขอ → ธุรการ ออกเลข "ที่ <prefix>/n" (own series) → ผอ. ลงนาม / ไม่อนุมัติ → ธุรการ แนบฉบับลงนาม + วิธีส่ง.
   ลับ = clerk / director + people on the letter only (the database decides; the page only draws).
   Routes (via Sb.route): #/sb/in, #/sb/in/new, #/sb/in/edit/<id>, #/sb/out, #/sb/out/new, #/sb/out/edit/<id>; one letter = #/sb?id=<id>. */
(function () {
  const S = window.Sb, T = () => window.TK;
  const H = () => S._;
  const METHOD = { post: 'ไปรษณีย์', email: 'อีเมล', hand: 'ส่งด้วยมือ', eoffice: 'ระบบ e-office / My Office', other: 'อื่น ๆ' };
  const thDate = (d) => (d ? new Date(d + 'T00:00:00+07:00').toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'long', year: 'numeric' }) : '');
  const today = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Bangkok' });
  const lock = (title, msg) => T().setPage(title, `<div class="card"><div class="card-body">${UI.empty(msg, 'lock')}</div></div>`);

  /* ---------- lists ---------- */
  async function list(kind) {
    const { esc, icon, load, loading, fail, table, me, when, unitName, KIND } = H();
    const office = S.office(), title = kind === 'in' ? (office ? 'หนังสือรับ' : 'หนังสือรับที่มอบหมายให้ฉัน') : (office ? 'หนังสือส่ง' : 'ขอเลขหนังสือส่ง');
    const here = location.hash; loading(title);
    try { await load(true); } catch (e) { return fail(title, e); }
    if (location.hash !== here) return;
    const mineIds = new Set(S.people.filter((p) => p.user_id === me()).map((p) => p.doc_id));
    let L = S.list.filter((x) => x.kind === kind && (office || x.owner_id === me() || mineIds.has(x.id)));
    L = L.slice().sort((a, b) => ((b.doc_year || 9999) - (a.doc_year || 9999)) || ((b.doc_seq || 1e9) - (a.doc_seq || 1e9)) || String(b.created_at).localeCompare(String(a.created_at)));
    const acts = [];
    if (kind === 'in' && S.me.clerk) acts.push(`<a class="btn green" href="#/sb/in/new">${icon('mail-plus')}ลงรับหนังสือ</a>`);
    if (kind === 'out') acts.push(`<a class="btn primary" href="#/sb/out/new">${icon('send')}ขอเลขหนังสือส่ง</a>`);
    if (office && L.length) acts.push(`<button type="button" class="btn secondary" id="sio-csv">${icon('download')}ดาวน์โหลด CSV</button>`);
    if (office && S.olderBtn()) acts.push(S.olderBtn());
    T().setPage(title, `${acts.length ? `<div class="page-head acts-only"><div class="actions">${acts.join('')}</div></div>` : ''}
      ${kind === 'in' && !S.me.clerk && !office ? `<p class="muted small">หนังสือรับที่ผู้อำนวยการมอบหมายให้คุณ (ลงรับโดยธุรการกลาง)</p>` : ''}
      <div class="card"><div class="card-body"><div class="tk-q"><input class="input" id="sio-q" type="search" maxlength="60" placeholder="ค้นหา เลขที่ / เรื่อง / จาก / ถึง" aria-label="ค้นหา"></div><div id="sio-box">${table(L, 'ไม่มีรายการ')}</div></div></div>`);
    const box = document.getElementById('sio-box');
    document.getElementById('sio-q').addEventListener('input', (e) => {
      const s = e.target.value.trim().toLowerCase();
      const f = s ? L.filter((x) => [x.doc_no, x.subject, x.owner_name, x.from_org, x.to_whom, x.ext_no].join(' ').toLowerCase().includes(s)) : L;
      box.innerHTML = table(f, 'ไม่พบรายการที่ตรงกับคำค้น'); UI.refreshIcons(); UI.paginate(box);
    });
    const csv = document.getElementById('sio-csv');
    if (csv) csv.addEventListener('click', () => {
      const q = (v) => `"${String(v == null ? '' : v).replace(/"/g, '""')}"`;
      const head = kind === 'in'
        ? ['เลขรับ', 'ปี', 'วันเวลารับ', 'ที่ (ของหนังสือ)', 'ลงวันที่', 'จาก', 'ถึง', 'เรื่อง', 'ความเร่งด่วน', 'ชั้นความลับ', 'การปฏิบัติ / ผู้รับมอบ', 'สถานะ']
        : ['เลขที่', 'ปี', 'วันที่ออกเลข', 'ถึง', 'เรื่อง', 'ผู้ขอ / ผู้รับผิดชอบ', 'กลุ่มงาน', 'ความเร่งด่วน', 'ชั้นความลับ', 'วิธีส่ง', 'วันที่ส่ง', 'สถานะ'];
      const rows = L.filter((x) => x.doc_seq).map((x) => kind === 'in'
        ? [x.doc_seq, x.doc_year, when(x.recv_at), x.ext_no, thDate(x.ext_date), x.from_org, x.to_whom, x.subject, H().URG[x.urgency][0], x.secret ? 'ลับ' : 'ปกติ',
           S.people.filter((p) => p.doc_id === x.id && p.role === 'assign').map((p) => p.user_name).join(' / '), x.status]
        : [x.doc_no, x.doc_year, when(x.clerk_at), x.to_whom, x.subject, x.owner_name, unitName(x.unit_id), H().URG[x.urgency][0], x.secret ? 'ลับ' : 'ปกติ', METHOD[x.send_method] || '', thDate(x.sent_on), x.status]);
      UI.download(`ทะเบียน${KIND[kind]}.csv`, '\ufeff' + [head].concat(rows).map((r) => r.map(q).join(',')).join('\r\n'));
    });
  }

  /* ---------- write / edit (in = clerk, out = anyone) ---------- */
  async function form(kind, id) {
    const { esc, icon, load, loading, fail, me, when, rpc, sb, BUCKET, URG, groupOptions } = H();
    const title = kind === 'in' ? (id ? 'แก้ไขหนังสือรับ' : 'ลงรับหนังสือ') : (id ? 'แก้ไขคำขอเลขหนังสือส่ง' : 'ขอเลขหนังสือส่ง'), here = location.hash;
    if (kind === 'in' && !S.me.clerk) return lock(title, 'ลงรับหนังสือได้เฉพาะเจ้าหน้าที่ธุรการกลาง');
    loading(title);
    try { await load(true); } catch (e) { return fail(title, e); }
    if (location.hash !== here) return;
    const x = id ? S.list.find((r) => r.id === id) : null;
    if (id && (!x || x.kind !== kind || x.owner_id !== me() || x.status !== 'draft')) return lock(title, 'แก้ไขได้เฉพาะร่างของคุณ หรือเรื่องที่ถูกส่งกลับ');
    const mid = x ? x.id : crypto.randomUUID();
    let files = x ? (x.files || []).filter((a) => !a.signed) : [], saved = !!x;
    const v = (k, d) => esc(x && x[k] != null ? x[k] : d || '');
    const urgSel = `<select class="select" name="urgency">${Object.entries(URG).map(([k, u]) => `<option value="${k}" ${x && x.urgency === k ? 'selected' : ''}>${u[0]}</option>`).join('')}</select>`;
    const secSel = `<select class="select" name="secret"><option value="0">ปกติ</option><option value="1" ${x && x.secret ? 'selected' : ''}>ลับ (เห็นเฉพาะธุรการ ผู้อำนวยการ และผู้รับมอบ)</option></select>`;
    const fields = kind === 'in' ? `
        <div class="field full"><label>เรื่อง <span class="req">*</span></label><input class="input" name="subject" maxlength="300" value="${v('subject')}"></div>
        <div class="field"><label>จาก (หน่วยงานที่ส่งมา) <span class="req">*</span></label><input class="input" name="from_org" maxlength="300" value="${v('from_org')}"></div>
        <div class="field"><label>ที่ (เลขที่หนังสือต้นทาง)</label><input class="input" name="ext_no" maxlength="100" placeholder="เช่น ศธ 04xxx/1234" value="${v('ext_no')}"></div>
        <div class="field"><label>ลงวันที่</label><input class="input" type="date" name="ext_date" max="${today()}" value="${v('ext_date')}"></div>
        <div class="field"><label>ถึง / เรียน</label><input class="input" name="to_whom" maxlength="200" value="${v('to_whom', 'ผู้อำนวยการโรงเรียน')}"></div>
        <div class="field"><label>ความเร่งด่วน</label>${urgSel}</div><div class="field"><label>ชั้นความลับ</label>${secSel}</div>
        <div class="field full"><label>สาระสำคัญ / หมายเหตุ</label><textarea class="input" name="body" rows="4" maxlength="20000">${v('body')}</textarea></div>
        <div class="field full"><label>ไฟล์สแกนหนังสือ <span class="req">*</span> (PDF หรือรูป ไม่เกิน 10 MB, สูงสุด 7 ไฟล์)</label><input type="file" id="sio-file" accept=".pdf,.doc,.docx,image/*" multiple><div id="sio-files" class="srb-files"></div></div>`
      : `
        <div class="field full"><label>เรื่อง <span class="req">*</span></label><input class="input" name="subject" maxlength="300" value="${v('subject')}"></div>
        <div class="field"><label>เรียน / ถึง (ผู้รับหนังสือ) <span class="req">*</span></label><input class="input" name="to_whom" maxlength="200" placeholder="เช่น ผู้อำนวยการสำนักงานเขตพื้นที่การศึกษา…" value="${esc(x && x.to_whom !== '-' ? x.to_whom : '')}"></div>
        <div class="field"><label>กลุ่มงาน (ผู้รับผิดชอบเรื่อง)</label><select class="select" name="unit_id"><option value="">— ไม่ระบุ —</option>${groupOptions(x && x.unit_id)}</select></div>
        <div class="field"><label>ความเร่งด่วน</label>${urgSel}</div><div class="field"><label>ชั้นความลับ</label>${secSel}</div>
        <div class="field full"><label>สาระสำคัญ <span class="req">*</span></label><textarea class="input" name="body" rows="6" maxlength="20000" placeholder="สรุปเรื่องที่จะส่ง หรือแนบร่างหนังสือด้านล่าง">${v('body')}</textarea></div>
        <div class="field full"><label>ร่างหนังสือ / เอกสารประกอบ (PDF, Word หรือรูป ไม่เกิน 10 MB, สูงสุด 7 ไฟล์)</label><input type="file" id="sio-file" accept=".pdf,.doc,.docx,image/*" multiple><div id="sio-files" class="srb-files"></div></div>`;
    T().setPage(title, `${x && x.return_at ? `<div class="notice warn">${icon('undo-2', 'i16')} ส่งกลับแก้ไขโดย ${esc(x.return_by || '')} (${esc(when(x.return_at))}): ${esc(x.return_note || '')}</div>` : ''}
      ${x && x.doc_no ? `<div class="notice">${icon('hash', 'i16')} ${esc(x.doc_no)} (เลขเดิม ใช้ต่อเมื่อส่งอีกครั้ง)</div>` : ''}
      <form class="card" id="sio-f" novalidate><div class="card-body"><div class="form-grid">${fields}</div></div>
      <div class="card-foot actions"><button type="button" class="btn secondary" id="sio-draft">${icon('save')}บันทึกร่าง</button>${x && !x.submitted_at ? `<button type="button" class="btn ghost" id="sio-del">${icon('trash-2')}ลบร่าง</button>` : ''}
        <button type="submit" class="btn primary">${icon(kind === 'in' ? 'mail-plus' : 'send')}${kind === 'in' ? 'ลงรับ และเสนอผู้อำนวยการ' : 'ส่งคำขอให้ธุรการออกเลข'}</button></div></form>`);
    const f = document.getElementById('sio-f'), fbox = document.getElementById('sio-files');
    const drawFiles = () => { fbox.innerHTML = files.map((a, i) => `<div class="srb-file">${icon(/pdf$/i.test(a.name) ? 'file-text' : 'paperclip', 'i16')}<span class="grow">${esc(a.name)}</span><button type="button" class="btn ghost sm" data-rm="${i}" aria-label="เอาไฟล์ออก">${icon('x', 'i16')}</button></div>`).join(''); UI.refreshIcons();
      fbox.querySelectorAll('[data-rm]').forEach((b) => b.addEventListener('click', () => { files.splice(Number(b.dataset.rm), 1); drawFiles(); })); };
    drawFiles();
    const val = (n) => (f[n] ? f[n].value.trim() : '');
    const payload = () => ({ id: mid, kind, subject: val('subject'), to_whom: val('to_whom'), from_org: val('from_org'), ext_no: val('ext_no'), ext_date: val('ext_date') || null,
      unit_id: val('unit_id') || null, urgency: f.urgency.value, secret: f.secret.value === '1', body: f.body.value, files });
    const busy = (on) => f.querySelectorAll('button').forEach((b) => { b.disabled = on; });
    const saveDraft = async () => { const r = await rpc('sb_io_save', { p: payload() }); saved = true; return r; };
    document.getElementById('sio-file').addEventListener('change', async (e) => {
      const picked = [...e.target.files]; e.target.value = '';
      if (val('subject').length < 3) return UI.toast('ใส่เรื่องก่อนแนบไฟล์ (ระบบบันทึกร่างให้ก่อน)', 'error');
      busy(true);
      try {
        if (!saved) await saveDraft();
        for (const file of picked) {
          if (files.length >= 7) { UI.toast('แนบได้สูงสุด 7 ไฟล์', 'error'); break; }
          if (file.size > 10 * 1024 * 1024) { UI.toast(`${file.name}: ใหญ่เกิน 10 MB`, 'error'); continue; }
          let blob = file, type = file.type, ext = (file.name.split('.').pop() || '').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 5);
          if (/^image\//.test(type)) { blob = await UI.shrinkImage(file, 2000, 0.85); type = 'image/jpeg'; ext = 'jpg'; }
          const path = `${mid}/att-${Date.now()}-${files.length}.${ext || 'bin'}`;
          const { error } = await sb().storage.from(BUCKET).upload(path, blob, { contentType: type || 'application/octet-stream', upsert: false });
          if (error) throw new Error(error.message);
          files.push({ path, name: file.name.slice(0, 200), type });
        }
        await saveDraft(); drawFiles();
      } catch (err) { UI.toast(err.message, 'error'); } finally { busy(false); }
    });
    document.getElementById('sio-draft').addEventListener('click', async () => {
      if (val('subject').length < 3) return UI.toast('ใส่เรื่องอย่างน้อย 3 ตัวอักษร', 'error');
      busy(true);
      try { await saveDraft(); UI.toast('บันทึกร่างแล้ว', 'success'); location.hash = '#/sb?id=' + mid; } catch (err) { UI.toast(err.message, 'error'); } finally { busy(false); }
    });
    const del = document.getElementById('sio-del');
    if (del) del.addEventListener('click', async () => {
      if (!(await UI.confirm('ลบร่างนี้?', { title: 'ลบร่าง', ok: 'ลบ', tone: 'danger' }))) return;
      try { await rpc('sb_memo_delete', { p_id: mid }); UI.toast('ลบร่างแล้ว', 'success'); location.hash = '#/sb/' + kind; } catch (err) { UI.toast(err.message, 'error'); }
    });
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const p = payload(), miss = [];
      if (p.subject.length < 3) miss.push('เรื่อง');
      if (kind === 'in' && !p.from_org) miss.push('จาก');
      if (kind === 'in' && !files.length) miss.push('ไฟล์สแกนหนังสือ');
      if (kind === 'out' && p.to_whom.length < 2) miss.push('เรียน / ถึง');
      if (kind === 'out' && p.body.trim().length < 3 && !files.length) miss.push('สาระสำคัญหรือร่างหนังสือ');
      if (miss.length) return UI.toast('กรอกให้ครบก่อนส่ง: ' + miss.join(', '), 'error');
      const ask = kind === 'in' ? 'ลงรับหนังสือนี้ (ระบบออกเลขรับให้) แล้วเสนอผู้อำนวยการ?' : 'ส่งคำขอเลขหนังสือส่งให้ธุรการกลาง? ส่งแล้วแก้ไขไม่ได้ จนกว่าจะถูกส่งกลับ';
      if (!(await UI.confirm(ask, { title: kind === 'in' ? 'ลงรับหนังสือ' : 'ขอเลขหนังสือส่ง', ok: kind === 'in' ? 'ลงรับ' : 'ส่งคำขอ' }))) return;
      busy(true);
      try {
        await rpc('sb_io_save', { p: { ...p, submit: true } });
        UI.toast(kind === 'in' ? 'ลงรับแล้ว เสนอผู้อำนวยการแล้ว' : 'ส่งคำขอแล้ว', 'success'); S.at = 0; await S.loadMe(); T().nav(); location.hash = '#/sb?id=' + mid;
      } catch (err) { UI.toast(err.message, 'error'); } finally { busy(false); }
    });
  }

  /* ---------- one letter ---------- */
  function info(x) {
    const { esc, icon, when, unitName, URG, KIND } = H();
    const row = (k, v) => (v ? `<div class="sio-row"><dt>${esc(k)}</dt><dd>${v}</dd></div>` : '');
    const people = S.people.filter((p) => p.doc_id === x.id);
    const PST = { new: ['ยังไม่เปิดอ่าน', 'b-neutral'], ack: ['รับทราบแล้ว', 'b-info'], done: ['ดำเนินการแล้ว', 'b-success'] };
    const files = (x.files || []).map((a, i) => `<a href="#" data-file="${esc(a.path)}">${icon(a.signed ? 'file-check' : 'paperclip', 'i16')} ${i + 1}. ${esc(a.name)}</a>`).join('');
    return `<dl class="sio-dl">
      ${row(x.kind === 'in' ? 'เลขรับ' : 'เลขที่', esc(x.doc_no ? x.doc_no.replace(/^(ที่|เลขรับ) /, '') : '(ยังไม่ออกเลข)'))}
      ${row(x.kind === 'in' ? 'วันเวลารับ' : 'วันที่ออกเลข', esc(when(x.kind === 'in' ? x.recv_at : x.clerk_at)))}
      ${row('ประเภท', esc(KIND[x.kind]) + (x.secret ? ' <span class="badge b-danger">ลับ</span>' : '') + (x.urgency !== 'normal' ? ` <span class="badge ${URG[x.urgency][1]}">${esc(URG[x.urgency][0])}</span>` : ''))}
      ${row('เรื่อง', esc(x.subject))}
      ${x.kind === 'in' ? row('จาก', esc(x.from_org)) + row('ที่ (หนังสือต้นทาง)', esc(x.ext_no)) + row('ลงวันที่', esc(thDate(x.ext_date))) : ''}
      ${row(x.kind === 'in' ? 'ถึง / เรียน' : 'เรียน / ถึง', esc(x.to_whom !== '-' ? x.to_whom : ''))}
      ${x.kind === 'out' ? row('ผู้ขอ / ผู้รับผิดชอบ', esc(x.owner_name) + (x.unit_id ? ' · ' + esc(unitName(x.unit_id)) : '')) : row('ผู้ลงรับ', esc(x.owner_name))}
      ${row('สาระสำคัญ', x.body ? esc(x.body).replace(/\n/g, '<br>') : '')}
      ${row('ไฟล์', files ? `<div class="sio-files">${files}</div>` : '')}
      ${x.director_at ? row(x.kind === 'in' ? 'ผู้อำนวยการสั่งการ' : 'ผู้อำนวยการ', `${x.kind === 'out' ? `<b>${x.director_decision === 'approve' ? 'ลงนามแล้ว' : 'ไม่อนุมัติ'}</b> · ` : ''}${esc(x.director_note || '')}
          <div class="sio-sign">${x.director_sign ? UI.picImg(H().BUCKET, x.director_sign, 'alt=""') : ''}<div>( ${esc(x.director_name || '')} )</div><div class="muted small">${esc(when(x.director_at))}</div></div>`) : ''}
      ${people.length ? row('ผู้รับมอบ', `<ul class="sio-people">${people.map((p) => `<li><b>${esc(p.user_name || '')}</b>${p.unit_id ? ` <span class="muted small">${esc(unitName(p.unit_id))}</span>` : ''} ${p.role === 'cc' ? '<span class="badge b-neutral">สำเนาเรียน</span>' : `<span class="badge ${PST[p.status][1]}">${PST[p.status][0]}</span>`}${p.result ? `<div class="small">${esc(p.result)}</div>` : ''}</li>`).join('')}</ul>`) : ''}
      ${x.sent_on ? row('ส่งหนังสือ', `${esc(METHOD[x.send_method] || '')} · ${esc(thDate(x.sent_on))}${x.send_note ? ' · ' + esc(x.send_note) : ''}`) : ''}
    </dl>`;
  }
  S.io = {};
  S.io.detail = (x) => {
    const { esc, icon, when, me, badge, waitsOnMe, myRow, KIND } = H();
    const btn = (a, label, cls, ic) => `<button type="button" class="btn ${cls}" data-act="${a}">${icon(ic)}${label}</button>`;
    const acts = [], mine = x.owner_id === me(), w = waitsOnMe(x), row = myRow(x);
    if (mine && x.status === 'draft') acts.push(`<a class="btn primary" href="#/sb/${x.kind}/edit/${esc(x.id)}">${icon('pencil')}${x.kind === 'in' ? 'แก้ไข / ลงรับ' : 'แก้ไข / ส่งคำขอ'}</a>`);
    if (w && x.status === 'clerk') acts.push(btn('register', 'ออกเลขหนังสือส่ง', 'primary', 'hash'));
    if (w && x.status === 'director') acts.push(btn('decide', x.kind === 'in' ? 'สั่งการ / มอบหมาย + ลงนาม' : 'พิจารณา + ลงนาม', 'primary', 'stamp'));
    if (w && x.status === 'send') acts.push(btn('dispatch', 'แนบฉบับลงนาม + บันทึกการส่ง', 'primary', 'send'));
    if (w && x.status === 'assign' && row) {
      if (row.status === 'new') acts.push(btn('ack', 'รับทราบ', 'blue', 'check'));
      acts.push(btn('done', 'ดำเนินการแล้ว', 'green', 'check-check'));
    }
    if (w && ['clerk', 'director'].includes(x.status)) acts.push(btn('return', 'ส่งกลับแก้ไข', 'amber', 'undo-2'));
    if ((mine && ['draft', 'clerk'].includes(x.status) && x.submitted_at) || (S.me.clerk && ['draft', 'clerk', 'director'].includes(x.status) && x.submitted_at)) acts.push(btn('cancel', 'ยกเลิกเรื่อง', 'ghost', 'x'));
    const log = (x.log || []).slice().reverse().map((l) => `<li><b>${esc(l.action || '')}</b> · ${esc(l.by || '')} <span class="muted small">${esc(when(l.at))}</span>${l.note ? `<div class="small">${esc(l.note)}</div>` : ''}</li>`).join('');
    const steps = x.kind === 'in' ? 'ธุรการลงรับ → ผู้อำนวยการสั่งการ → ผู้รับมอบดำเนินการ' : 'ผู้ขอ → ธุรการออกเลข → ผู้อำนวยการลงนาม → ธุรการส่งหนังสือ';
    T().setPage(KIND[x.kind], `${acts.length ? `<div class="page-head acts-only"><div class="actions">${acts.join('')}</div></div>` : ''}
      ${x.status === 'draft' && x.return_at ? `<div class="notice warn">${icon('undo-2', 'i16')} ส่งกลับแก้ไขโดย ${esc(x.return_by || '')}: ${esc(x.return_note || '')}</div>` : ''}
      <div class="srb-wrap"><div class="card"><div class="card-body"><div class="srb-head">${badge(x)} <span class="muted small">ขั้นตอน: ${steps}</span></div>${info(x)}</div></div>
      <div class="card"><div class="card-head"><h3>ประวัติ</h3></div><div class="card-body"><ul class="srb-log">${log}</ul></div></div></div>`);
    UI.hydratePhotos(document.getElementById('content'));
    document.querySelectorAll('[data-file]').forEach((a) => a.addEventListener('click', async (e) => {
      e.preventDefault(); const wnd = window.open('', '_blank'); const u = await H().openFile(a.dataset.file);
      if (u && wnd) { wnd.opener = null; wnd.location.href = u; } else if (wnd) wnd.close();
    }));
    document.querySelectorAll('[data-act]').forEach((b) => b.addEventListener('click', () => act(x, b.dataset.act)));
  };

  const after = async (msg) => { UI.toast(msg, 'success'); S.at = 0; await S.loadMe(); T().nav(); T().render(); };
  async function act(x, a) {
    const { esc, icon, rpc, sb, BUCKET, unitName } = H();
    const call = async (p) => rpc('sb_io_action', { p_id: x.id, p_action: a, p });
    if (a === 'cancel') {
      if (!(await UI.confirm('ยกเลิกเรื่องนี้? ยกเลิกแล้วส่งต่อไม่ได้', { title: 'ยกเลิกเรื่อง', ok: 'ยกเลิกเรื่อง', tone: 'danger' }))) return;
      try { await call({}); after('ยกเลิกแล้ว'); } catch (e) { UI.toast(e.message, 'error'); }
      return;
    }
    if (a === 'register') {
      if (!(await UI.confirm(x.doc_no ? `เสนอผู้อำนวยการลงนาม (ใช้เลขเดิม ${x.doc_no})?` : `ออกเลขหนังสือส่ง "ที่ ${S.me.prefix || ''}/ลำดับถัดไป" แล้วเสนอผู้อำนวยการลงนาม?`, { title: 'ออกเลขหนังสือส่ง', ok: 'ออกเลข' }))) return;
      try { await call({}); after('ออกเลขแล้ว ส่งถึงผู้อำนวยการ'); } catch (e) { UI.toast(e.message, 'error'); }
      return;
    }
    if (a === 'ack') {
      try { await call({}); after('รับทราบแล้ว'); } catch (e) { UI.toast(e.message, 'error'); }
      return;
    }
    if (a === 'return' || a === 'done') {
      UI.dialog({ title: a === 'return' ? 'ส่งกลับแก้ไข' : 'ดำเนินการแล้ว', submitLabel: a === 'return' ? 'ส่งกลับ' : 'บันทึกผล',
        body: `<div class="field"><label>${a === 'return' ? 'เหตุผลที่ส่งกลับแก้ไข' : 'ผลการดำเนินการ'} <span class="req">*</span></label><textarea class="input" name="note" rows="4" maxlength="2000"></textarea></div>`,
        onSubmit: async (data, form) => {
          const note = form.note.value.trim();
          if (note.length < 3) { UI.toast(a === 'return' ? 'ใส่เหตุผลที่ส่งกลับแก้ไข' : 'ใส่ผลการดำเนินการ', 'error'); return false; }
          try { await call({ note }); } catch (e) { UI.toast(e.message, 'error'); return false; }
          after(a === 'return' ? 'ส่งกลับให้เจ้าของเรื่องแล้ว' : 'บันทึกผลแล้ว'); return true;
        } });
      return;
    }
    if (a === 'decide') {
      let staff = [];
      if (x.kind === 'in') { try { staff = (await rpc('sb_staff')) || []; } catch (e) { return UI.toast(e.message, 'error'); } }
      const picked = [];
      const U = (S.units || []).filter((u) => u.active && u.head_id);
      const nm = (id) => (staff.find((p) => p.id === id) || {}).name || '';
      const body = x.kind === 'in' ? `
        <div class="field"><label>มอบหมายให้หน่วยงาน (ส่งถึงหัวหน้าหน่วยงาน)</label><select class="select" name="unit"><option value="">— เลือกหน่วยงาน —</option>${U.map((u) => `<option value="${esc(u.id)}">${esc(u.kind === 'group' ? '└ ' + u.name : u.name)}</option>`).join('')}</select></div>
        <div class="field"><label>หรือมอบหมายให้บุคคล</label><select class="select" name="person"><option value="">— เลือกครู / บุคลากร —</option>${staff.map((p) => `<option value="${esc(p.id)}">${esc(p.name)}</option>`).join('')}</select></div>
        <div id="sio-pick" class="sio-pick"></div>
        <div class="field"><label>คำสั่งการ / ความเห็น</label><textarea class="input" name="note" rows="3" maxlength="2000" placeholder="เช่น มอบงานวิชาการดำเนินการ / ทราบ เก็บเข้าแฟ้ม"></textarea></div>
        ${T().signField('ผู้อำนวยการ')}`
        : `<div class="field"><label>การพิจารณา <span class="req">*</span></label><div class="srb-dec"><label><input type="radio" name="decision" value="approve" checked> ลงนาม ส่งหนังสือได้</label><label><input type="radio" name="decision" value="reject"> ไม่อนุมัติ</label></div></div>
        <div class="field"><label>ความเห็น</label><textarea class="input" name="note" rows="3" maxlength="2000"></textarea></div>
        ${T().signField('ผู้อำนวยการ')}`;
      const d = UI.dialog({ title: x.kind === 'in' ? 'สั่งการ / มอบหมาย' : 'พิจารณาหนังสือส่ง', body, submitLabel: x.kind === 'in' ? 'สั่งการ' : 'บันทึก',
        onSubmit: async (data, form) => {
          if (pad.empty()) { UI.toast('ลงลายมือชื่อก่อน', 'error'); return false; }
          if (x.kind === 'in' && !picked.length && !(await UI.confirm('ไม่ได้มอบหมายใคร: บันทึกเป็น "ทราบ / เก็บเข้าแฟ้ม" และปิดเรื่อง?', { title: 'ไม่มอบหมาย', ok: 'ปิดเรื่อง' }))) return false;
          const path = `${x.id}/sign-dir-${Date.now()}.jpg`;
          const { error } = await sb().storage.from(BUCKET).upload(path, await pad.blob(), { contentType: 'image/jpeg', upsert: false });
          if (error) { UI.toast(error.message, 'error'); return false; }
          const p = { note: form.note.value.trim(), sign: path };
          if (x.kind === 'in') p.assign = picked.map((k) => ({ user: k.user, unit: k.unit || null }));
          else p.decision = (form.querySelector('[name=decision]:checked') || {}).value;
          try { await call(p); } catch (e) { UI.toast(e.message, 'error'); return false; }
          after('บันทึกแล้ว'); return true;
        } });
      const pad = T().signPad(d.form);
      if (x.kind === 'in') {
        const box = d.form.querySelector('#sio-pick');
        const draw = () => { box.innerHTML = picked.length ? picked.map((k, i) => `<span class="sio-chip">${esc(k.label)}<button type="button" data-rm="${i}" aria-label="เอาออก">${icon('x', 'i16')}</button></span>`).join('') : '<span class="muted small">ยังไม่ได้มอบหมาย</span>'; UI.refreshIcons();
          box.querySelectorAll('[data-rm]').forEach((b) => b.addEventListener('click', () => { picked.splice(Number(b.dataset.rm), 1); draw(); })); };
        const add = (user, unit, label) => { if (!user) return; if (picked.some((k) => k.user === user)) return UI.toast('เลือกคนนี้แล้ว', 'info'); if (picked.length >= 30) return UI.toast('มอบหมายได้ไม่เกิน 30 คน', 'error'); picked.push({ user, unit, label }); draw(); };
        d.form.unit.addEventListener('change', (e) => { const u = U.find((v) => v.id === e.target.value); if (u) add(u.head_id, u.id, `${unitName(u.id)} (${nm(u.head_id) || 'หัวหน้า'})`); e.target.value = ''; });
        d.form.person.addEventListener('change', (e) => { if (e.target.value) add(e.target.value, null, nm(e.target.value)); e.target.value = ''; });
        draw();
      }
      return;
    }
    if (a === 'dispatch') {
      UI.dialog({ title: 'แนบฉบับลงนาม + บันทึกการส่ง', submitLabel: 'บันทึกการส่ง',
        body: `<div class="field"><label>ไฟล์หนังสือฉบับลงนาม <span class="req">*</span> (PDF หรือรูป ไม่เกิน 10 MB)</label><input type="file" name="file" accept=".pdf,image/*"></div>
          <div class="field"><label>วิธีส่ง <span class="req">*</span></label><select class="select" name="method">${Object.entries(METHOD).map(([k, m]) => `<option value="${k}">${esc(m)}</option>`).join('')}</select></div>
          <div class="field"><label>วันที่ส่ง <span class="req">*</span></label><input class="input" type="date" name="sent_on" value="${today()}" max="${today()}"></div>
          <div class="field"><label>หมายเหตุ (เช่น เลขพัสดุ)</label><input class="input" name="note" maxlength="500"></div>`,
        onSubmit: async (data, form) => {
          const file = form.file.files[0];
          if (!file) { UI.toast('แนบไฟล์ฉบับลงนามก่อน', 'error'); return false; }
          if (file.size > 10 * 1024 * 1024) { UI.toast('ไฟล์ใหญ่เกิน 10 MB', 'error'); return false; }
          if (!form.sent_on.value) { UI.toast('ใส่วันที่ส่ง', 'error'); return false; }
          let blob = file, type = file.type || 'application/pdf', ext = 'pdf';
          if (/^image\//.test(type)) { blob = await UI.shrinkImage(file, 2000, 0.85); type = 'image/jpeg'; ext = 'jpg'; }
          const path = `${x.id}/signed-${Date.now()}.${ext}`;
          const { error } = await sb().storage.from(BUCKET).upload(path, blob, { contentType: type, upsert: false });
          if (error) { UI.toast(error.message, 'error'); return false; }
          try { await call({ signed: path, method: form.method.value, sent_on: form.sent_on.value, note: form.note.value.trim() }); } catch (e) { UI.toast(e.message, 'error'); return false; }
          sb().functions.invoke('drive-sync', { body: { bucket: BUCKET, path } }).catch(() => { /* the 15-minute retry copies it */ });
          after('บันทึกการส่งแล้ว · สำเนาฉบับลงนามจะเข้า Google Drive'); return true;
        } });
    }
  }

  S.io.route = (sub, q) => {
    if (sub === 'in') return list('in');
    if (sub === 'out') return list('out');
    if (sub === 'in/new') return form('in', null);
    if (sub === 'out/new') return form('out', null);
    let m = sub.match(/^(in|out)\/edit\/([0-9a-f-]{36})$/);
    if (m) return form(m[1], m[2]);
    return list(sub.startsWith('in') ? 'in' : 'out');
  };
})();
