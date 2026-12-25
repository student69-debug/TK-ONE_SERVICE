/* ความเห็น / ข้อเสนอแนะ / ร้องเรียน (owner, 25 Dec 2026): one box on the TK ONE home page for every service.
   Sent to the unit of that service (the database decides who reads: private.tk_fb_reader), the sender may hide their name,
   and after a job of theirs is finished the home page asks once for a 1–5 star rating (tk_fb_pending).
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

  /* ---- popup after a job of mine is finished: once per job (send or "ไม่ต้องถาม"), "ภายหลัง" = ask again next session ---- */
  F.checkPending = async function () {
    if (F.asked || sessionStorage.getItem('tk-fb-later')) return;
    F.asked = true;
    let list; try { list = await rpc('tk_fb_pending'); } catch (e) { return; }
    const x = (list || [])[0];
    if (!x || document.querySelector('#dialog-root .scrim') || !document.querySelector('.hm-apps')) return; // still on the home page, nothing else open
    const d = UI.dialog({ title: 'งานของคุณเสร็จแล้ว ช่วยให้คะแนนบริการ', submitLabel: 'ส่งคะแนน',
      body: `<p style="margin-top:0"><span class="badge b-info">${esc(SVC[x.svc] || '')}</span> <b>${esc(x.label || '')}</b></p>
        <div class="field"><label>พึงพอใจกับบริการแค่ไหน <span class="req">*</span></label>${starInput('rating')}</div>
        <div class="field"><label>ความเห็นเพิ่มเติม <span class="muted small">(ไม่บังคับ)</span></label><textarea class="input" name="message" rows="3" maxlength="2000" placeholder="สิ่งที่ชอบ หรือสิ่งที่อยากให้ปรับปรุง"></textarea></div>
        <label class="chip"><input type="checkbox" name="anonymous" value="1"> ไม่แสดงชื่อของฉันกับผู้ดูแล</label>`,
      footer: `<button type="button" class="btn ghost" data-fb="skip">ไม่ต้องถามงานนี้</button><button type="button" class="btn ghost" data-close data-fb="later">ภายหลัง</button><button type="submit" class="btn primary">ส่งคะแนน</button>`,
      onSubmit: async (v) => {
        if (!v.rating) { UI.toast('แตะดาวเพื่อให้คะแนน'); return false; }
        await rpc('tk_fb_send', { p: { svc: x.svc, kind: 'rate', ref_id: x.ref_id, rating: v.rating, message: (v.message || '').trim(), anonymous: !!v.anonymous } });
        F.data = null; UI.toast('ขอบคุณสำหรับคะแนน', 'success');
      } });
    bindStars(d.form);
    d.form.querySelector('[data-fb=later]').addEventListener('click', () => sessionStorage.setItem('tk-fb-later', '1'));
    d.form.querySelector('[data-fb=skip]').addEventListener('click', async (e) => {
      e.target.disabled = true;
      try { await rpc('tk_fb_send', { p: { svc: x.svc, kind: 'skip', ref_id: x.ref_id } }); d.close(); } catch (err) { e.target.disabled = false; UI.toast(err.message); }
    });
  };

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
