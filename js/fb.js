/* ความเห็น / ข้อเสนอแนะ / ร้องเรียน (owner, 25 Dec 2026): one box on the TK ONE home page for every service.
   Sent to the unit of that service (the database decides who reads: private.tk_fb_reader), the sender may hide their name,
   Opened from the owl on the home page (F.mascot). The per-job rating popup was removed the same day on the owner's word (tk_fb_pending stays in the DB, unused).
   The page only calls tk_fb_* functions; nothing is read from the table directly. */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s), icon = (n, c) => UI.icon(n, c);
  const sb = () => T().Store.sb;
  const SVC = { repair: 'งานแจ้งซ่อม', svc: 'งานจองห้องประชุม', veh: 'งานขอใช้รถ', sec: 'งานรักษาความปลอดภัย', fives: 'กิจกรรม 5ส.', other: 'ระบบ TK ONE / อื่น ๆ' };
  const KIND = { rate: ['ให้คะแนนบริการ', 'b-info'], suggest: ['ข้อเสนอแนะ', 'b-success'], complain: ['ร้องเรียน', 'b-danger'] };
  const STATUS = { new: ['ใหม่', 'b-warning'], answered: ['ตอบแล้ว', 'b-success'], closed: ['ปิดเรื่อง', 'b-neutral'] };
  const F = window.Fb = { data: null, asked: false };
  F.newCount = () => (F.data ? (F.data.inbox || []).filter((x) => x.status === 'new').length : 0);
  const rpc = async (fn, args) => { const { data, error } = await sb().rpc(fn, args || {}); if (error) throw new Error(error.message); return data; };
  const when = (iso) => (iso ? new Date(iso).toLocaleString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit', hour: '2-digit', minute: '2-digit' }) : '');
  const stars = (n) => `<span class="tkf-stars-ro" aria-label="${n} ดาว">${[1, 2, 3, 4, 5].map((i) => icon('star', i <= n ? 'i16 on' : 'i16')).join('')}</span>`;
  const starInput = (name, required) => `<div class="tkf-stars" role="radiogroup" aria-label="คะแนน">${[1, 2, 3, 4, 5].map((i) => `<label title="${i} ดาว"><input type="radio" name="${name}" value="${i}" ${required && i === 5 ? '' : ''}><span>${icon('star')}</span></label>`).join('')}</div>
    <div class="muted small tkf-star-t" aria-live="polite">แตะดาวเพื่อให้คะแนน</div>`;
  const STAR_T = ['', 'ต้องปรับปรุงมาก', 'ควรปรับปรุง', 'พอใช้', 'ดี', 'ดีมาก'];
  function bindStars(form) {
    const t = form.querySelector('.tkf-star-t');
    form.querySelectorAll('.tkf-stars input').forEach((r) => r.addEventListener('change', () => {
      form.querySelectorAll('.tkf-stars label').forEach((l, i) => l.classList.toggle('on', i < Number(r.value)));
      if (t) t.textContent = `${r.value} ดาว · ${STAR_T[r.value]}`;
    }));
  }

  /* ---- send (button on the home page) ---- */
  F.open = function (pre) {
    pre = pre || {};
    const svcOpts = Object.entries(SVC).filter(([k]) => k === 'other' || !T().hid(k)).map(([k, v]) => `<option value="${k}" ${pre.svc === k ? 'selected' : ''}>${esc(v)}</option>`).join('');
    const kinds = [['suggest', 'ข้อเสนอแนะ / ความเห็น', 'lightbulb'], ['complain', 'ร้องเรียน', 'megaphone'], ['rate', 'ให้คะแนนบริการ', 'star']];
    const d = UI.dialog({ title: 'ส่งความเห็น / ข้อเสนอแนะ / ร้องเรียน', submitLabel: 'ส่ง', size: '',
      body: `<p class="muted small" style="margin-top:0">ความเห็นจะถูกส่งถึงผู้ดูแลงานที่เลือก เพื่อนำไปปรับปรุงบริการ · ผู้ดูแลตอบกลับได้ คุณจะได้รับแจ้งเตือน</p>
        <div class="field"><label>เรื่องของงาน <span class="req">*</span></label><select class="select" name="svc" required>${svcOpts}</select></div>
        <div class="field"><label>ประเภท</label><div class="chips">${kinds.map(([k, l, ic], i) => `<label class="chip"><input type="radio" name="kind" value="${k}" ${(pre.kind || 'suggest') === k || (!pre.kind && i === 0) ? 'checked' : ''}> ${icon(ic, 'i16')}${esc(l)}</label>`).join('')}</div></div>
        <div class="field tkf-rate" hidden><label>คะแนนความพึงพอใจ <span class="req">*</span></label>${starInput('rating')}</div>
        <div class="field"><label>ข้อความ <span class="req tkf-msg-req">*</span> <span class="muted small">(<span class="tkf-n">0</span>/2,000)</span></label>
          <textarea class="input" name="message" rows="4" maxlength="2000" placeholder="เล่าสิ่งที่พบ หรือสิ่งที่อยากให้ปรับปรุง"></textarea><div class="tkf-err small" aria-live="polite"></div></div>
        <label class="chip"><input type="checkbox" name="anonymous" value="1"> ไม่แสดงชื่อของฉันกับผู้ดูแล</label>`,
      onSubmit: async (v, form) => {
        const kind = v.kind || 'suggest', msg = (v.message || '').trim();
        if (kind === 'rate' && !v.rating) { UI.toast('แตะดาวเพื่อให้คะแนน'); return false; }
        if (kind !== 'rate' && msg.length < 3) { const e = form.querySelector('.tkf-err'); e.textContent = 'พิมพ์ข้อความอย่างน้อย 3 ตัวอักษร'; form.message.focus(); return false; }
        await rpc('tk_fb_send', { p: { svc: v.svc, kind, rating: v.rating || '', message: msg, anonymous: !!v.anonymous } });
        F.data = null;
        UI.toast('ส่งแล้ว ขอบคุณสำหรับความเห็น', 'success');
        if (/^#\/fb/.test(location.hash)) T().render();
      } });
    const f = d.form, sync = () => {
      const k = (f.querySelector('[name=kind]:checked') || {}).value;
      f.querySelector('.tkf-rate').hidden = k !== 'rate';
      f.querySelector('.tkf-msg-req').hidden = k === 'rate';
    };
    f.querySelectorAll('[name=kind]').forEach((r) => r.addEventListener('change', sync)); sync(); bindStars(f);
    f.message.addEventListener('input', () => { f.querySelector('.tkf-n').textContent = f.message.value.length.toLocaleString('th-TH'); f.querySelector('.tkf-err').textContent = ''; });
  };

  /* ---- the owl on the home page only (owner, 25 Dec 2026: "เป็นรูปการ์ตูนที่ยืนอยู่หน้าแรก เฉพาะหน้าแรก … เหมือนรูปนก"; no per-job popup).
     Drawn inside #content, so it disappears with every other page. Same owl as Student Life's help button, own class names (tkf-). */
  const OWL = `<svg viewBox="0 0 64 64" width="58" height="58" aria-hidden="true">
    <ellipse cx="25" cy="58.8" rx="3.3" ry="1.9" fill="#F2A93B"/><ellipse cx="35" cy="58.8" rx="3.3" ry="1.9" fill="#F2A93B"/>
    <path d="M30 30c9 0 15.5 6.6 15.5 14.8S39 59 30 59 14.5 53 14.5 44.8 21 30 30 30z" fill="#6A3FC1"/>
    <path d="M30 37c5.6 0 9.6 4.6 9.6 10.2S35.6 57.6 30 57.6s-9.6-4.8-9.6-10.4S24.4 37 30 37z" fill="#B9A3EF"/>
    <path d="M25.5 45.2q1.5 1.4 3 0M31.5 45.2q1.5 1.4 3 0M28.5 49.6q1.5 1.4 3 0M25.5 53.6q1.5 1.2 3 0M31.5 53.6q1.5 1.2 3 0" stroke="#8F73DE" stroke-width="1.1" fill="none" stroke-linecap="round"/>
    <path d="M17.5 38.5c-4.2 3.2-5.6 9.5-3.8 15.2.4 1.3 2 1.8 3 .9 2.4-2.4 3.4-6.6 3.1-11.1-.1-2.3-.8-4.1-2.3-5z" fill="#4B2A93"/>
    <g class="tkf-head">
      <path d="M15 17.5L11.2 4.8c-.2-.8.7-1.4 1.3-.9l9.3 7.6z" fill="#6A3FC1"/><path d="M12.6 7.4l2.8 6.8 3.6-3z" fill="#F4C542"/>
      <path d="M45 17.5l3.8-12.7c.2-.8-.7-1.4-1.3-.9l-9.3 7.6z" fill="#6A3FC1"/><path d="M47.4 7.4l-2.8 6.8-3.6-3z" fill="#F4C542"/>
      <path d="M30 8.5c11.6 0 20 7.3 20 17.2C50 35 41.2 41 30 41S10 35 10 25.7C10 15.8 18.4 8.5 30 8.5z" fill="#6A3FC1"/>
      <path d="M30 16.2c-2.8-2.6-7.3-3.6-10.8-2.2-5.2 2.1-6.6 9.4-3 14.2 3 4 9 5.2 13.8 2.3 4.8 2.9 10.8 1.7 13.8-2.3 3.6-4.8 2.2-12.1-3-14.2-3.5-1.4-8-.4-10.8 2.2z" fill="#8E69E3"/>
      <path d="M14.6 16.2c2.6-2.9 7.2-3.9 10.6-2.3M45.4 16.2c-2.6-2.9-7.2-3.9-10.6-2.3" stroke="#F4C542" stroke-width="2" fill="none" stroke-linecap="round"/>
      <g class="tkf-eyes">
        <circle cx="22.2" cy="24.8" r="6.2" fill="#fff"/><circle cx="37.8" cy="24.8" r="6.2" fill="#fff"/>
        <g class="tkf-look">
          <circle cx="23" cy="25.3" r="4" fill="#6C3CE0"/><circle cx="38.6" cy="25.3" r="4" fill="#6C3CE0"/>
          <circle cx="23.3" cy="25.5" r="2.1" fill="#1B1035"/><circle cx="38.9" cy="25.5" r="2.1" fill="#1B1035"/>
          <circle cx="21.8" cy="23.7" r="1.25" fill="#fff"/><circle cx="37.4" cy="23.7" r="1.25" fill="#fff"/>
        </g>
      </g>
      <g fill="none" stroke="#E8B53A" stroke-width="1.7"><circle cx="22.2" cy="24.8" r="7.2"/><circle cx="37.8" cy="24.8" r="7.2"/><path d="M29.4 23.8q.6-.6 1.2 0"/></g>
      <path d="M27.8 31.2h4.4c.6 0 .9.6.6 1.1L30.6 36c-.3.5-1 .5-1.2 0l-2.2-3.7c-.3-.5 0-1.1.6-1.1z" fill="#F59E0B"/>
      <path d="M11.4 24.5C11.6 13.4 19.6 6.6 30 6.6s18.4 6.8 18.6 17.9" fill="none" stroke="#231D3D" stroke-width="2.6" stroke-linecap="round"/>
      <rect x="7" y="20.5" width="7" height="10.5" rx="3.2" fill="#2E2752"/><rect x="8.3" y="22.2" width="2.1" height="7" rx="1.05" fill="#5A4F96"/>
      <rect x="46" y="20.5" width="7" height="10.5" rx="3.2" fill="#2E2752"/><rect x="49.6" y="22.2" width="2.1" height="7" rx="1.05" fill="#5A4F96"/>
      <path d="M10.5 30.6c.4 4.6 4.2 7.4 10 7.2" fill="none" stroke="#231D3D" stroke-width="1.7" stroke-linecap="round"/><rect x="19.8" y="36.1" width="4.2" height="3.2" rx="1.6" fill="#231D3D"/>
    </g>
    <g class="tkf-wing">
      <path d="M41.6 48.4C39.6 44.2 41.4 39.6 45.6 37.4L55.6 29.2C56.6 28.6 57.6 29.6 57 30.6L48.8 41.8C46.8 44.6 44.4 46.8 41.6 48.4z" fill="#4B2A93"/>
      <path d="M44.2 44.4L52.8 34.2" stroke="#6A3FC1" stroke-width="1.2" stroke-linecap="round"/>
    </g>
    <g class="tkf-spark"><circle cx="56" cy="8.5" r="6.2" fill="#C70E14" stroke="#fff" stroke-width="1.8"/><path d="M56 5.4v3.7M56 11.4v.2" stroke="#fff" stroke-width="2" stroke-linecap="round"/></g>
  </svg>`;
  F.mascot = () => `<div class="tkf-owl"><span class="tkf-bubble" aria-hidden="true">ติชม / ร้องเรียน</span>
    <button type="button" class="tkf-fab" data-tkf-owl aria-label="ส่งความเห็น ข้อเสนอแนะ หรือร้องเรียน ได้ทุกงาน" title="ส่งความเห็น / ร้องเรียน ได้ทุกงาน">${OWL}</button></div>`;
  F.bindMascot = (root) => { const b = (root || document).querySelector('[data-tkf-owl]'); if (b) b.addEventListener('click', () => F.open()); };

  /* ---- page #/fb: my feedback · feedback sent to the services I look after ---- */
  F.page = async function (q) {
    const box = q.get('box') === 'in' ? 'in' : 'mine';
    if (!F.data || Date.now() - (F.at || 0) > 60000) { // read again when the page is opened after a minute (new feedback, answers)
      T().setPage('ความเห็น / ร้องเรียน', `<div class="card"><div class="card-body">${UI.skeleton ? UI.skeleton(3) : '<p class="muted">กำลังโหลด…</p>'}</div></div>`);
      try { F.data = await rpc('tk_fb_list'); F.at = Date.now(); } catch (e) { T().setPage('ความเห็น / ร้องเรียน', `<div class="notice warn">${esc(e.message)}</div>`); return; }
      if (!/^#\/fb/.test(location.hash)) return;
    }
    const D = F.data, reader = (D.reader_of || []).length > 0, tab = reader ? box : 'mine';
    const st = (q.get('st') || '');
    const list = (tab === 'in' ? D.inbox : D.mine) || [];
    const shown = st ? list.filter((x) => x.status === st || (st === 'complain' && x.kind === 'complain')) : list;
    const newN = (D.inbox || []).filter((x) => x.status === 'new').length;
    const avg = (() => { const r = (D.inbox || []).filter((x) => x.rating); return r.length ? (r.reduce((s, x) => s + x.rating, 0) / r.length).toFixed(1) : '–'; })();
    const cards = tab === 'in' ? `<div class="grid g4 tkf-cards">${[['ใหม่ ยังไม่ตอบ', newN, 'new', 'tone-amber', 'mail'], ['ร้องเรียน', (D.inbox || []).filter((x) => x.kind === 'complain').length, 'complain', 'tone-red', 'megaphone'],
      ['ตอบแล้ว', (D.inbox || []).filter((x) => x.status === 'answered').length, 'answered', 'tone-green', 'check'], ['คะแนนเฉลี่ย', avg, '', 'tone-blue', 'star']]
      .map(([l, n, k, tone, ic]) => `<a class="stat card ${st === k && k ? 'on' : ''}" href="#/fb?box=in${k ? '&st=' + k : ''}"><div class="stat-ic ${tone}">${icon(ic)}</div><div><div class="stat-label">${esc(l)}</div><div class="stat-val">${esc(n)}</div></div></a>`).join('')}</div>` : '';
    const row = (x) => `<div class="card tkf-item"><div class="card-body">
        <div class="tkf-head"><span class="badge ${KIND[x.kind] ? KIND[x.kind][1] : ''}">${esc(KIND[x.kind] ? KIND[x.kind][0] : x.kind)}</span><span class="badge b-neutral">${esc(SVC[x.svc] || x.svc)}</span>
          <span class="badge ${(STATUS[x.status] || ['', ''])[1]}">${esc((STATUS[x.status] || [x.status])[0])}</span>${x.rating ? stars(x.rating) : ''}<span class="grow"></span><span class="muted small">${esc(when(x.created_at))}</span></div>
        ${x.ref_label ? `<div class="muted small">${icon('link', 'i16')} ${esc(x.ref_label)}</div>` : ''}
        ${tab === 'in' ? `<div class="muted small">${x.anonymous ? `${icon('user-x', 'i16')} ไม่แสดงชื่อ` : `${icon('user', 'i16')} ${esc(x.by_name || '')}`}</div>` : ''}
        ${x.message ? `<p class="tkf-msg">${esc(x.message)}</p>` : ''}
        ${x.answer ? `<div class="tkf-ans">${icon('reply', 'i16')}<div><b>คำตอบ</b>${x.answer_name ? ` · ${esc(x.answer_name)}` : ''} <span class="muted small">${esc(when(x.answer_at))}</span><p>${esc(x.answer)}</p></div></div>` : ''}
        ${tab === 'in' && x.status !== 'closed' ? `<div class="actions"><button type="button" class="btn primary sm" data-tkf-ans="${esc(x.id)}">${icon('reply', 'i16')}${x.answer ? 'แก้คำตอบ' : 'ตอบกลับ'}</button>
          <button type="button" class="btn ghost sm" data-fb-close="${esc(x.id)}">${icon('archive', 'i16')}ปิดเรื่อง</button></div>` : ''}
      </div></div>`;
    T().setPage('ความเห็น / ร้องเรียน', `<div class="page-head acts-only"><div class="actions"><button type="button" class="btn primary" data-fb-new>${icon('message-square-plus')}ส่งความเห็น / ร้องเรียน</button></div></div>
      ${cards}
      <div class="tkf-list">${shown.map(row).join('') || `<div class="card"><div class="card-body">${UI.empty(tab === 'in' ? 'ยังไม่มีความเห็นส่งถึงงานที่คุณดูแล' : 'คุณยังไม่ได้ส่งความเห็น', 'message-square')}</div></div>`}</div>`);
    const root = document.querySelector('#content') || document;
    const nb = root.querySelector('[data-fb-new]'); if (nb) nb.addEventListener('click', () => F.open());
    root.querySelectorAll('[data-tkf-ans]').forEach((b) => b.addEventListener('click', () => {
      const x = (D.inbox || []).find((y) => y.id === b.dataset.tkfAns); if (!x) return;
      UI.dialog({ title: 'ตอบกลับความเห็น', submitLabel: 'ส่งคำตอบ',
        body: `${x.message ? `<blockquote class="tkf-quote">${esc(x.message)}</blockquote>` : ''}<div class="field"><label>คำตอบ <span class="req">*</span></label><textarea class="input" name="answer" rows="4" maxlength="2000" required>${esc(x.answer || '')}</textarea></div>
          <label class="chip"><input type="checkbox" name="close" value="1"> ปิดเรื่องนี้ด้วย</label><p class="muted small">ผู้ส่งจะได้รับแจ้งเตือนคำตอบ${x.anonymous ? ' (ระบบส่งให้โดยไม่เปิดเผยชื่อผู้ส่ง)' : ''}</p>`,
        onSubmit: async (v) => { await rpc('tk_fb_answer', { p_id: x.id, p_answer: v.answer, p_close: !!v.close }); F.data = null; T().render(); } });
    }));
    root.querySelectorAll('[data-fb-close]').forEach((b) => b.addEventListener('click', async () => {
      if (!(await UI.confirm('ปิดเรื่องนี้โดยไม่ตอบเพิ่ม?', { title: 'ปิดเรื่อง', ok: 'ปิดเรื่อง' }))) return;
      try { await rpc('tk_fb_answer', { p_id: b.dataset.fbClose, p_answer: '', p_close: true }); F.data = null; T().render(); } catch (e) { UI.toast(e.message); }
    }));
    UI.refreshIcons();
  };
})();
