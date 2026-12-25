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
        <label class="chip"><input type="checkbox" name="anonymous" value="1"> ไม่แสดงชื่อของฉันกับผู้ดูแล</label>
        <div class="tkf-links small"><a href="#/fb?box=mine" data-close>ความเห็นที่ฉันส่งและคำตอบ →</a><a href="#/fb?box=in" data-close>ความเห็นที่ส่งถึงงานที่ฉันดูแล →</a></div>`,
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

  /* ---- the eagle on the home page only (owner, 25 Dec 2026: first an owl like Student Life's, then "เปลี่ยนจากรูปนกฮูก เป็น นกอินทรีย์ จะได้สื่อถึงมุมมองสูง ความรวดเร็ว ฉับไว").
     Original flat SVG drawn for TK ONE (white head, sharp brows, wing that flaps, speed lines, lightning badge). Drawn inside #content, so only the home page has it. */
  const EAGLE = `<svg viewBox="0 0 64 64" width="58" height="58" aria-hidden="true">
    <g class="tkf-speed" stroke="#94A3B8" stroke-width="1.6" stroke-linecap="round"><path d="M2 37h7M0.8 42.5h8.4M3 48h6"/></g>
        <path d="M24 51.5l-4.2 9.2 6.2-3 4 3.8 4-3.8 6.2 3-4.2-9.2z" fill="#F8FAFC" stroke="#CBD5E1" stroke-width=".7" stroke-linejoin="round"/>
    <path d="M30 29c8.5 0 14 6.5 14 14.5S38.5 57 30 57 16 51.5 16 43.5 21.5 29 30 29z" fill="#5B3A1E"/>
    <path d="M24.5 55.2l-2.4 4.6h3l1.2-2.8 1.2 2.8h3l-2.4-4.6z" fill="#F5B301"/><path d="M33.5 55.2l-2.4 4.6h3l1.2-2.8 1.2 2.8h3l-2.4-4.6z" fill="#F5B301"/>
    <path d="M25 41.5q2.5 2 5 0q2.5 2 5 0M24 46.5q3 2 6 0q3 2 6 0M26 51.5q2 1.6 4 0q2 1.6 4 0" stroke="#8A5E36" stroke-width="1.2" fill="none" stroke-linecap="round"/>
    <path d="M18 34c-5 4-7 12-5 19 .5 1.6 2.4 2 3.4.8 3-3.6 4.4-9.6 4-15.2-.2-2.4-1-4-2.4-4.6z" fill="#3F2812"/>
    <g class="tkf-wing">
      <path d="M41 40.5c3-6.4 8.2-11.4 15.2-15.4l2 1.6-3 3.4 4 .4-3.6 3.4 3.6.6-4.6 3.6 2.6 1.2c-4 3-9.6 4.4-16.2 3.9z" fill="#3F2812"/>
      <path d="M43.4 39.2l10.2-9" stroke="#6B4423" stroke-width="1.1" stroke-linecap="round"/>
    </g>
    <g class="tkf-head">
      <path d="M25 9.6l2-4.2 1.6 3.3 1.4-4.1 1.4 4.1 1.6-3.3 2 4.2" fill="#FFFFFF" stroke="#D6D9E0" stroke-width=".8" stroke-linejoin="round"/>
      <path d="M30 8c8.6 0 14.5 6 14.5 13.6 0 2.6-.7 5-2 7.1l3.2 2.6-5.4-.4C37.6 33.4 34 35 30 35s-7.6-1.6-10.3-4.1l-5.4.4 3.2-2.6c-1.3-2.1-2-4.5-2-7.1C15.5 14 21.4 8 30 8z" fill="#FFFFFF" stroke="#D6D9E0" stroke-width=".8"/>
      <g class="tkf-eyes">
        <circle cx="23.8" cy="20.2" r="3.8" fill="#F5B301"/><circle cx="36.2" cy="20.2" r="3.8" fill="#F5B301"/>
        <g class="tkf-look"><circle cx="24.4" cy="20.5" r="2" fill="#1B1035"/><circle cx="36.8" cy="20.5" r="2" fill="#1B1035"/>
          <circle cx="23.7" cy="19.6" r=".8" fill="#fff"/><circle cx="36.1" cy="19.6" r=".8" fill="#fff"/></g>
      </g>
      <path d="M19.4 16.4l8 1.6M40.6 16.4l-8 1.6" stroke="#3F2812" stroke-width="2.4" stroke-linecap="round"/>
      <path d="M25.5 23.6c2.8-1.2 6.2-1.2 9 0l-2.2 6.4c-.5 1.4-1.6 2.4-2.3 2.4s-1.8-1-2.3-2.4z" fill="#F5B301" stroke="#D08A00" stroke-width=".7" stroke-linejoin="round"/>
      <path d="M28.4 25.4h.01M31.6 25.4h.01" stroke="#8A5A00" stroke-width="1.2" stroke-linecap="round"/>
    </g>
    <g class="tkf-spark"><circle cx="56" cy="8.5" r="6.4" fill="#C70E14" stroke="#fff" stroke-width="1.8"/><path d="M57.2 4.4l-3.6 4.8h2.6l-1.3 4 3.8-5h-2.6z" fill="#FFD43B"/></g>
  </svg>`;
  F.mascot = () => `<div class="tkf-mascot"><span class="tkf-bubble" aria-hidden="true">ติชม / ร้องเรียน</span>
    <button type="button" class="tkf-fab" data-tkf-mascot aria-label="ส่งความเห็น ข้อเสนอแนะ หรือร้องเรียน ได้ทุกงาน" title="ส่งความเห็น / ร้องเรียน ได้ทุกงาน">${EAGLE}</button></div>`;
  F.bindMascot = (root) => { const b = (root || document).querySelector('[data-tkf-mascot]'); if (b) b.addEventListener('click', () => F.open()); };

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
      ${reader ? `<nav class="svc-sub" aria-label="ความเห็น / ร้องเรียน"><a href="#/fb?box=mine" class="${tab === 'mine' ? 'on' : ''}">${icon('send', 'i16')}<span>ความเห็นของฉัน</span></a><a href="#/fb?box=in" class="${tab === 'in' ? 'on' : ''}">${icon('inbox', 'i16')}<span>ส่งถึงงานที่ฉันดูแล${newN ? ` (${newN})` : ''}</span></a></nav>` : ''}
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
