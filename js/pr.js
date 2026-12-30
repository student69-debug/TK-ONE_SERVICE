/* ขอขึ้นจอ LED / เพจโรงเรียน (owner, 30 Dec 2026: "เพิ่มขาเข้า ให้ครูส่งเรื่องขอขึ้นจอ LED หรือเพจประชาสัมพันธ์ของโรงเรียนได้ ให้มีหัวหน้างาน
   และทีมงานเพื่อรับเรื่องเป็นส่วนกลาง"). Lives under ประกาศ / ข่าวสาร: route #/news/pr?t=mine|wait|all.
   Any staff member sends a request (tk_pr_save); the PR head / team (repair_roles pr_head / pr_team, TK admins until someone has the role)
   press รับเรื่อง → ขึ้นแล้ว (optional https link) or ไม่รับ with a reason (tk_pr_action). Reads: tk_pr_requests under RLS (own, or PR staff).
   Pictures: private bucket tk-pr, <request id>/pr-<n>-<t>.jpg, uploaded before the request is saved. */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s == null ? '' : s), icon = (n, c) => UI.icon(n, c);
  const sb = () => T().Store.sb;
  const rpc = async (fn, args) => { const { data, error } = await sb().rpc(fn, args || {}); if (error) throw new Error(error.message); return data; };
  const when = (iso) => (iso ? new Date(iso).toLocaleString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit', hour: '2-digit', minute: '2-digit' }) : '');
  const day = (d) => (d ? new Date(d + 'T00:00:00+07:00').toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: 'numeric' }) : '');
  const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Bangkok' }).format(new Date());
  const CH = { led: 'จอ LED', page: 'เพจโรงเรียน' };
  const ST = { pending: ['รอรับเรื่อง', 'b-warning'], accepted: ['รับเรื่องแล้ว', 'b-info'], posted: ['ขึ้นแล้ว', 'b-success'], rejected: ['ไม่รับ', 'b-danger'], cancelled: ['ยกเลิก', 'b-neutral'] };
  const P = window.Pr = { me: null, list: null, at: 0 };
  P.menuItem = () => ['news/pr', 'send', 'ขอขึ้นจอ LED / เพจ'];

  async function load(force) {
    if (!force && P.list && Date.now() - P.at < 30000) return;
    const [me, l] = await Promise.all([rpc('tk_pr_me'), sb().from('tk_pr_requests').select('*').order('created_at', { ascending: false }).limit(300)]);
    if (l.error) throw new Error(l.error.message);
    P.me = me || {}; P.list = l.data || []; P.at = Date.now();
  }
  P.onNotice = () => { P.at = 0; };

  const urls = new Map();
  async function fillPics(root) {
    const els = [...root.querySelectorAll('img[data-prp]')]; if (!els.length) return;
    const need = [...new Set(els.map((e) => e.dataset.prp))].filter((p) => { const c = urls.get(p); return !(c && Date.now() - c.at < 3e6); });
    if (need.length) {
      const { data } = await sb().storage.from('tk-pr').createSignedUrls(need, 3600);
      const got = Object.fromEntries((data || []).filter((d) => d.signedUrl).map((d) => [d.path, d.signedUrl]));
      need.forEach((p) => urls.set(p, { url: got[p] || '', at: Date.now() }));
    }
    els.forEach((e) => { const c = urls.get(e.dataset.prp); if (c && c.url) e.src = c.url; else e.closest('.pr-pic').classList.add('none'); });
  }

  function item(x) {
    const st = ST[x.status] || [x.status, 'b-neutral'], staff = !!(P.me && P.me.staff), mine = x.by_user === (T().Store.profile || {}).id, a = [];
    if (staff && x.status === 'pending') a.push(`<button type="button" class="btn blue" data-pr="accept" data-id="${esc(x.id)}">${icon('check')}รับเรื่อง</button>`);
    if (staff && ['pending', 'accepted'].includes(x.status)) a.push(`<button type="button" class="btn green" data-pr="post" data-id="${esc(x.id)}">${icon('megaphone')}ขึ้นแล้ว</button>`,
      `<button type="button" class="btn ghost" data-pr="reject" data-id="${esc(x.id)}">${icon('x')}ไม่รับ</button>`);
    if (mine && x.status === 'pending') a.push(`<button type="button" class="btn ghost" data-pr="cancel" data-id="${esc(x.id)}">${icon('x')}ยกเลิกคำขอ</button>`);
    const link = x.post_url && /^https:\/\//.test(x.post_url) ? `<a class="small" href="${esc(x.post_url)}" target="_blank" rel="noopener noreferrer">${icon('link', 'i16')}ดูโพสต์</a>` : '';
    return `<div class="card pr-item"><div class="card-body">
      <div class="pr-top"><b>${esc(x.title)}</b><span class="badge ${st[1]}">${esc(st[0])}</span></div>
      <div class="muted small">${(x.channels || []).map((c) => esc(CH[c] || c)).join(' · ')} · ต้องการให้ขึ้น ${esc(day(x.want_from))}${x.want_to ? ' – ' + esc(day(x.want_to)) : ''} · จาก ${esc(x.by_name || '')} · ${esc(when(x.created_at))}</div>
      <div class="pr-body">${esc(x.body)}</div>
      ${(x.photos || []).length ? `<div class="pr-pics">${x.photos.map((p) => `<button type="button" class="pr-pic" data-pr-big="${esc(p)}" aria-label="ดูรูป"><img alt="" loading="lazy" data-prp="${esc(p)}"></button>`).join('')}</div>` : ''}
      ${x.handler_name ? `<div class="muted small">ผู้รับเรื่อง ${esc(x.handler_name)}${x.posted_at ? ' · ขึ้นเมื่อ ' + esc(when(x.posted_at)) : ''}</div>` : ''}
      ${x.reject_note ? `<div class="notice warn small">ไม่รับ: ${esc(x.reject_note)}</div>` : ''}${link}
      ${a.length ? `<div class="pr-acts">${a.join('')}</div>` : ''}</div></div>`;
  }

  P.page = async (q) => {
    const at = location.hash, TITLE = 'ขอขึ้นจอ LED / เพจ';
    if (!P.list) T().setPage(TITLE, '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
    try { await load(); } catch (e) { if (location.hash === at) T().setPage(TITLE, `<div class="notice warn">${esc(e.message)}</div>`); return; }
    if (location.hash !== at) return;
    const staff = !!P.me.staff, me = (T().Store.profile || {}).id;
    const t = staff && ['wait', 'all'].includes(q.get('t')) ? q.get('t') : (staff && !q.get('t') ? 'wait' : 'mine');
    const list = t === 'mine' ? P.list.filter((x) => x.by_user === me) : t === 'wait' ? P.list.filter((x) => ['pending', 'accepted'].includes(x.status)).reverse() : P.list;
    const tabs = [['mine', 'คำขอของฉัน'], ...(staff ? [['wait', 'รอดำเนินการ' + (P.list.filter((x) => x.status === 'pending').length ? ` (${P.list.filter((x) => x.status === 'pending').length})` : '')], ['all', 'ทั้งหมด']] : [])];
    T().setPage(TITLE, `<div class="svc-dh"><div><h2>${TITLE}</h2><p class="muted">ส่งเรื่องให้งานประชาสัมพันธ์นำขึ้นจอ LED หน้าโรงเรียน หรือเพจโรงเรียน · หัวหน้างานและทีมงานรับเรื่องส่วนกลาง และแจ้งผลกลับทุกขั้น</p></div>
      <div class="actions"><button type="button" class="btn primary" data-pr-new>${icon('send')}ส่งคำขอขึ้นจอ / เพจ</button></div></div>
      <div class="tabs">${tabs.map(([k, l]) => `<button type="button" class="tab ${k === t ? 'active' : ''}" data-href="#/news/pr?t=${k}">${esc(l)}</button>`).join('')}</div>
      <div class="pr-list">${list.length ? list.map(item).join('') : `<div class="card"><div class="card-body">${UI.empty(t === 'mine' ? 'ยังไม่มีคำขอ' : 'ไม่มีคำขอที่รอ', 'megaphone')}</div></div>`}</div>`);
    const root = document.getElementById('content');
    root.querySelector('[data-pr-new]').addEventListener('click', form);
    root.querySelectorAll('[data-pr-big]').forEach((b) => b.addEventListener('click', () => {
      const c = urls.get(b.dataset.prBig); if (!c || !c.url) return;
      UI.dialog({ title: 'รูปประกอบ', body: `<img class="ml-big" alt="รูปประกอบ" src="${esc(c.url)}">`, cancelLabel: 'ปิด' });
    }));
    root.querySelectorAll('[data-pr]').forEach((b) => b.addEventListener('click', () => act(b.dataset.pr, P.list.find((x) => x.id === b.dataset.id))));
    fillPics(root).catch(() => {});
  };

  const done = async (msg) => { UI.toast(msg, 'success'); await load(true).catch(() => {}); T().render(); };
  function act(a, x) {
    if (!x) return;
    const run = (p) => rpc('tk_pr_action', { p_id: x.id, p_action: a, p: p || {} });
    if (a === 'accept') return UI.confirm(`รับเรื่อง "${x.title}"? ผู้ขอจะได้แจ้งเตือน`, { title: 'รับเรื่อง', ok: 'รับเรื่อง', run: async () => { await run(); await done('รับเรื่องแล้ว'); } });
    if (a === 'cancel') return UI.confirm(`ยกเลิกคำขอ "${x.title}"?`, { title: 'ยกเลิกคำขอ', ok: 'ยกเลิกคำขอ', tone: 'warn', run: async () => { await run(); await done('ยกเลิกแล้ว'); } });
    if (a === 'post') return UI.dialog({ title: 'ขึ้นแล้ว', submitLabel: 'บันทึกและแจ้งผู้ขอ', body: `<p class="muted">${esc(x.title)}</p>
      <div class="field full"><label>ลิงก์โพสต์ (ถ้ามี)</label><input class="input" name="url" type="url" maxlength="500" placeholder="https://www.facebook.com/…"></div>`,
      onSubmit: async (v) => { if (v.url && !/^https:\/\//.test(v.url.trim())) throw new Error('ลิงก์ต้องขึ้นต้นด้วย https://'); await run({ url: v.url.trim() }); await done('บันทึกแล้ว · แจ้งผู้ขอแล้ว'); } });
    if (a === 'reject') return UI.dialog({ title: 'ไม่รับคำขอ', submitLabel: 'ไม่รับ', submitClass: 'danger', body: `<p class="muted">${esc(x.title)}</p>
      <div class="field full"><label>เหตุผล <span class="req">*</span></label><input class="input" name="note" required minlength="3" maxlength="500"></div>`,
      onSubmit: async (v) => { await run({ note: v.note }); await done('บันทึกแล้ว · แจ้งผู้ขอแล้ว'); } });
  }

  function form() {
    const pics = [], t0 = today();
    const d = UI.dialog({ title: 'ส่งคำขอขึ้นจอ LED / เพจโรงเรียน', submitLabel: 'ส่งคำขอ',
      body: `<div class="field full"><label>ช่องทาง <span class="req">*</span></label><div class="chips"><label class="chip"><input type="checkbox" name="led" checked> จอ LED</label><label class="chip"><input type="checkbox" name="page"> เพจโรงเรียน</label></div></div>
        <div class="field full"><label>หัวข้อ <span class="req">*</span></label><input class="input" name="title" required minlength="3" maxlength="120" placeholder="เช่น ขอแสดงความยินดีนักเรียนชนะการแข่งขัน…"></div>
        <div class="field full"><label>ข้อความที่ต้องการให้ขึ้น <span class="req">*</span></label><textarea class="input" name="body" rows="5" required minlength="3" maxlength="3000"></textarea></div>
        <div class="form-grid"><div class="field"><label>ต้องการให้ขึ้นตั้งแต่ <span class="req">*</span></label><input class="input" type="date" name="want_from" required min="${t0}" value="${t0}"></div>
          <div class="field"><label>ถึงวันที่ (ไม่บังคับ)</label><input class="input" type="date" name="want_to" min="${t0}"></div></div>
        <div class="field full"><label>รูปประกอบ (ไม่เกิน 5 รูป)</label><div class="pr-pics" id="pr-pics"></div>
          <label class="btn secondary ml-addpic"><input type="file" accept="image/*" id="pr-file" multiple hidden>${icon('image')}<span>เลือกรูป</span></label></div>`,
      onSubmit: async (v) => {
        const ch = [v.led && 'led', v.page && 'page'].filter(Boolean);
        if (!ch.length) throw new Error('เลือกช่องทางอย่างน้อย 1 ช่อง');
        const id = crypto.randomUUID(), paths = [];
        for (let i = 0; i < pics.length; i++) {
          const path = `${id}/pr-${i + 1}-${Date.now()}.jpg`;
          const { error } = await sb().storage.from('tk-pr').upload(path, pics[i], { contentType: 'image/jpeg' });
          if (error) throw new Error('อัปโหลดรูปไม่สำเร็จ: ' + error.message);
          paths.push(path);
        }
        await rpc('tk_pr_save', { p: { id, channels: ch, title: v.title, body: v.body, want_from: v.want_from, want_to: v.want_to || '', photos: paths } });
        await done('ส่งคำขอแล้ว · งานประชาสัมพันธ์ได้แจ้งเตือนแล้ว');
      } });
    const box = d.form.querySelector('#pr-pics'), add = d.form.querySelector('.ml-addpic'), inp = d.form.querySelector('#pr-file');
    const draw = () => {
      box.innerHTML = pics.map((b, i) => `<span class="pr-pic"><img alt="รูปที่ ${i + 1}" src="${URL.createObjectURL(b)}"><button type="button" class="ml-rx" data-rx="${i}" aria-label="เอารูปที่ ${i + 1} ออก">${icon('x', 'i16')}</button></span>`).join('');
      add.hidden = pics.length >= 5; UI.refreshIcons();
      box.querySelectorAll('[data-rx]').forEach((b) => b.addEventListener('click', () => { pics.splice(+b.dataset.rx, 1); draw(); }));
    };
    inp.addEventListener('change', async () => {
      const files = [...inp.files].slice(0, 5 - pics.length); inp.value = '';
      for (const f of files) { try { pics.push(await UI.shrinkImage(f, 1600, 0.85)); } catch (e) { UI.toast(e.message, 'error'); } }
      draw();
    });
    draw();
  }
})();
