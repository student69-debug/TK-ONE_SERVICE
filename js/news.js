/* ประกาศ / ข่าวสาร + แบบสำรวจ (TK ONE SERVICES, owner, 25 Dec 2026: "การประกาศเพิ่มที่ sidebar ได้เลย และ toggle เปิดปิด").
   Design: docs/specs/2026-12-25-tk-news-survey-design.md. The page only calls tk_news_* / tk_survey_* (the database decides who may
   read, announce, answer and see results). Routes: #/news (list), #/news?id=<id> (one item), #/news/manage (announcers).
   Switch: tk_status().news (undefined = not installed → nothing shows). Files: private bucket tk-news, <news id>/<file>. */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s), icon = (n, c) => UI.icon(n, c);
  const sb = () => T().Store.sb;
  const rpc = async (fn, args) => { const { data, error } = await sb().rpc(fn, args || {}); if (error) throw new Error(error.message); return data; };
  const when = (iso) => (iso ? new Date(iso).toLocaleString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit', hour: '2-digit', minute: '2-digit' }) : '');
  const day = (iso) => (iso ? new Date(iso).toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit' }) : '');
  const CAT = { normal: ['ทั่วไป', 'b-neutral'], urgent: ['ด่วน', 'b-danger'], event: ['กิจกรรม', 'b-info'] };
  const QT = { single: 'เลือกได้ 1 ข้อ', multi: 'เลือกได้หลายข้อ', text: 'ข้อความสั้น', scale: 'คะแนน 1–5' };
  const ST = { draft: ['ร่าง', 'b-neutral'], published: ['เผยแพร่อยู่', 'b-success'], hidden: ['ซ่อนแล้ว', 'b-warning'] };
  const N = window.News = { unread: 0, list: null, at: 0, manage: null };

  N.on = () => { const s = T().Store.tk; return !!(s && s.news !== undefined) && !T().hid('news'); };
  // who may post is decided by the database (private.tk_news_poster: TK admin, approver, deputy director, work heads; owner 25 Dec 2026)
  N.can = false;
  N.canPost = () => N.can;
  N.menu = () => [['news', 'megaphone', 'ประกาศทั้งหมด'], ...(window.Pr ? [Pr.menuItem()] : []), ...(N.canPost() ? [['news/manage', 'pencil-line', 'จัดการประกาศ']] : [])];
  // the menu number comes from the list itself (owner, 27 Dec 2026): one tk_news_feed call gives the list + can_post; tk_news_me only as a fallback
  N.loadUnread = async () => {
    if (N.list && Date.now() - N.at < 60000) return N.unread;
    try { await load(true); } catch (e) { try { const m = (await rpc('tk_news_me')) || {}; N.unread = m.unread || 0; N.can = !!m.can_post; } catch (e2) { /* keep the old values */ } }
    return N.unread;
  };
  // speed (owner, 27 Dec 2026): the home card and the ประกาศ page share one list and one running request
  let pending = null, noFeed = false;
  async function load(force) {
    if (!force && N.list && Date.now() - N.at < 60000) return N.list;
    if (pending) return pending;
    pending = (async () => {
      let l;
      if (!noFeed) {
        try { const f = (await rpc('tk_news_feed')) || {}; l = f.list || []; N.can = !!f.can_post; }
        catch (e) { noFeed = true; }   // function not installed (or refused): the old call below
      }
      if (!l) l = (await rpc('tk_news_list', { p_manage: false })) || [];
      N.list = l; N.at = Date.now(); N.unread = l.filter((x) => !x.is_read).length;
      return l;
    })();
    try { return await pending; } finally { pending = null; }
  }
  N.load = load;
  // a new announcement arrived in the bell: read the list again next time and refresh the count in the menu
  N.onNotice = () => { N.at = 0; N.loadUnread().then(() => { if (T().nav) T().nav(); }); };

  // text: escape first, then make web links clickable and keep line breaks
  const rich = (s) => esc(s).replace(/https?:\/\/[^\s<]+/g, (u) => `<a href="${u}" target="_blank" rel="noopener noreferrer">${u}</a>`).replace(/\n/g, '<br>');
  const snippet = (s) => { const t = String(s || '').replace(/\s+/g, ' ').trim(); return t.length > 140 ? t.slice(0, 140) + '…' : t; };
  const badges = (x) => `${x.category !== 'normal' ? `<span class="badge ${CAT[x.category][1]}">${CAT[x.category][0]}</span>` : ''}${x.kind === 'survey' ? '<span class="badge b-info">แบบสำรวจ</span>' : ''}${x.pinned ? `<span class="badge b-navy">${icon('pin', 'i16')}ปักหมุด</span>` : ''}${x.status && x.status !== 'published' ? `<span class="badge ${ST[x.status][1]}">${ST[x.status][0]}</span>` : ''}`;
  const surveyOpen = (x) => x.kind === 'survey' && x.status === 'published' && (!x.closes_at || new Date(x.closes_at) > new Date());

  async function signed(paths) {
    if (!paths.length) return {};
    const { data } = await sb().storage.from('tk-news').createSignedUrls(paths, 3600);
    const out = Object.fromEntries((data || []).filter((d) => d.signedUrl).map((d) => [d.path, d.signedUrl]));
    const now = Date.now(); paths.forEach((p) => urlCache.set(p, { url: out[p] || '', at: now }));
    return out;
  }
  /* picture previews: links live 60 min, reused for 50; one signing call per draw for the new ones only */
  const urlCache = new Map();
  const isImg = (f) => /^image\//.test(f.type || '') || /\.(jpe?g|png|webp)$/i.test(f.path || '');
  const imgsOf = (x) => (x.files || []).filter(isImg);
  const thumb = (x, cls) => { const im = imgsOf(x); return im.length ? `<span class="${cls}"><img alt="" loading="lazy" data-nwt="${esc(im[0].path)}">${im.length > 1 ? `<i>+${im.length - 1}</i>` : ''}</span>` : ''; };
  async function fillThumbs(root) {
    if (!root) return;
    const els = [...root.querySelectorAll('img[data-nwt]')]; if (!els.length) return;
    const fresh = (p) => { const c = urlCache.get(p); return c && Date.now() - c.at < 3e6; };
    const need = [...new Set(els.map((e) => e.dataset.nwt))].filter((p) => !fresh(p));
    if (need.length) { try { await signed(need); } catch (e) { return; } }
    els.forEach((e) => {
      const c = urlCache.get(e.dataset.nwt), box = e.parentElement;
      if (!c || !c.url) { if (box) box.remove(); return; }
      e.addEventListener('error', () => { if (box) box.remove(); }, { once: true });
      e.src = c.url;
    });
  }
  N.fillThumbs = fillThumbs;

  /* ---- list ---- */
  let flt = 'all', qtext = '';
  async function listPage(q) {
    const here = location.hash;
    if (q.get('id')) return detail(q.get('id'));
    T().setPage('ประกาศ / ข่าวสาร', '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
    let L; try { L = await load(); } catch (e) { return T().setPage('ประกาศ / ข่าวสาร', `<div class="notice warn">${esc(e.message)}</div>`); }
    if (location.hash !== here) return;
    if (T().nav) T().nav();
    const F = [['all', 'ทั้งหมด'], ['unread', `ยังไม่อ่าน${N.unread ? ` (${N.unread})` : ''}`], ['urgent', 'ด่วน'], ['survey', 'แบบสำรวจ']];
    const pick = (x) => (flt === 'unread' ? !x.is_read : flt === 'urgent' ? x.category === 'urgent' : flt === 'survey' ? x.kind === 'survey' : true);
    const draw = () => {
      const k = qtext.trim().toLowerCase();
      const l = L.filter(pick).filter((x) => !k || [x.title, x.body, x.by_name].join(' ').toLowerCase().includes(k));
      const box = document.getElementById('nw-list'); if (!box) return;
      box.innerHTML = l.length ? l.map((x) => `<a class="card nw-item${x.is_read ? '' : ' unread'}${imgsOf(x).length ? ' has-pic' : ''}" href="#/news?id=${esc(x.id)}"><div class="nw-txt">
          <div class="nw-top">${x.is_read ? '' : '<span class="nw-dot" aria-label="ยังไม่อ่าน"></span>'}<b>${esc(x.title)}</b></div>
          <div class="nw-bs">${badges(x)}${x.kind === 'survey' ? (x.answered ? '<span class="badge b-success">ตอบแล้ว</span>' : surveyOpen(x) ? '<span class="badge b-warning">ยังไม่ได้ตอบ</span>' : '<span class="badge b-neutral">ปิดรับแล้ว</span>') : ''}</div>
          <p class="muted small">${esc(snippet(x.body))}</p>
          <small class="muted">${esc(x.by_name || '')} · ${esc(when(x.published_at))}${x.files && x.files.length ? ` · ${icon('paperclip', 'i16')} ${x.files.length} ไฟล์` : ''}</small></div>${thumb(x, 'nw-thumb')}</a>`).join('')
        : UI.empty(k ? 'ไม่พบประกาศที่ตรงกับคำค้น' : 'ยังไม่มีประกาศ', 'megaphone');
      UI.refreshIcons();
      fillThumbs(box);
    };
    T().setPage('ประกาศ / ข่าวสาร', `<div class="page-head acts-only"><div class="actions">${N.canPost() ? `<button type="button" class="btn primary" id="nw-new">${icon('plus')}ลงประกาศ</button><button type="button" class="btn green" id="nw-newq">${icon('list-checks')}สร้างแบบสำรวจ</button>` : ''}</div></div>
      <div class="card"><div class="card-body"><div class="nw-tools"><div class="chips">${F.map(([k, l]) => `<button type="button" class="chip${flt === k ? ' on' : ''}" data-f="${k}">${esc(l)}</button>`).join('')}</div>
        <input class="input" type="search" id="nw-q" maxlength="60" value="${esc(qtext)}" placeholder="ค้นหาหัวข้อ เนื้อหา ผู้ลงประกาศ" aria-label="ค้นหาประกาศ"></div></div></div>
      <div id="nw-list" class="nw-list"></div>`);
    draw();
    document.querySelectorAll('[data-f]').forEach((b) => b.addEventListener('click', () => { flt = b.dataset.f; document.querySelectorAll('[data-f]').forEach((c) => c.classList.toggle('on', c === b)); draw(); }));
    document.getElementById('nw-q').addEventListener('input', (e) => { qtext = e.target.value; draw(); });
    const nb = document.getElementById('nw-new'); if (nb) nb.addEventListener('click', () => editor(null, 'news'));
    const nq = document.getElementById('nw-newq'); if (nq) nq.addEventListener('click', () => editor(null, 'survey'));
  }

  /* ---- one announcement ---- */
  async function detail(id) {
    const here = location.hash;
    let x = (N.list || []).find((n) => n.id === id);
    if (!x) {
      try { x = (await load(true)).find((n) => n.id === id); } catch (e) { /* below */ }
      if (!x && N.canPost()) { try { x = ((await rpc('tk_news_list', { p_manage: true })) || []).find((n) => n.id === id); } catch (e) { /* below */ } }
      if (location.hash !== here) return;
      if (!x) return T().setPage('ประกาศ / ข่าวสาร', `${backBtn()}${UI.empty('ไม่พบประกาศนี้ (อาจหมดอายุหรือถูกซ่อนแล้ว)', 'megaphone-off')}`);
    }
    if (!x.is_read && x.status === 'published') {
      x.is_read = true; N.unread = Math.max(0, N.unread - 1);
      rpc('tk_news_read', { p_id: x.id }).catch(() => {});
    }
    const files = x.files || [], imgs = files.filter(isImg), docs = files.filter((f) => !imgs.includes(f));
    T().setPage('ประกาศ / ข่าวสาร', `${backBtn()}<article class="card nw-detail"><div class="card-body">
      <div class="nw-bs">${badges(x)}</div><h2 class="nw-title">${esc(x.title)}</h2>
      <p class="muted small">${esc(x.by_name || '')} · ${esc(when(x.published_at || x.updated_at))}${x.ends_at ? ` · แสดงถึง ${esc(day(x.ends_at))}` : ''}</p>
      ${x.body ? `<div class="nw-body">${rich(x.body)}</div>` : ''}
      ${imgs.length ? `<div class="nw-imgs">${imgs.map((f) => `<a data-nwf="${esc(f.path)}" target="_blank" rel="noopener"><img alt="${esc(f.name)}" data-nwi="${esc(f.path)}"></a>`).join('')}</div>` : ''}
      ${docs.length ? `<div class="nw-docs">${docs.map((f) => `<a class="btn secondary" data-nwf="${esc(f.path)}" target="_blank" rel="noopener">${icon('file-text', 'i16')}${esc(f.name)}</a>`).join('')}</div>` : ''}
      ${x.kind === 'survey' ? `<div id="nw-survey"></div>` : ''}
      ${x.can_edit ? `<div class="nw-own"><h3>${icon('settings-2')} สำหรับผู้ลงประกาศ</h3><p class="muted small">อ่านแล้ว ${Number(x.reads || 0)} คน${x.kind === 'survey' ? ` · ตอบแล้ว ${Number(x.answer_count || 0)} คน` : ''}</p>
        <div class="actions">${ownButtons(x)}</div></div>` : ''}
    </div></article>`);
    if (T().nav) T().nav();
    const urls = await signed(files.map((f) => f.path));
    document.querySelectorAll('[data-nwi]').forEach((im) => { if (urls[im.dataset.nwi]) im.src = urls[im.dataset.nwi]; });
    document.querySelectorAll('[data-nwf]').forEach((a) => { if (urls[a.dataset.nwf]) a.href = urls[a.dataset.nwf]; });
    if (x.kind === 'survey') surveyBox(x);
    bindOwn(x);
  }
  const backBtn = () => `<p><a class="btn ghost" href="#/news">${icon('arrow-left', 'i16')}ประกาศทั้งหมด</a></p>`;
  const ownButtons = (x) => `<button type="button" class="btn blue" data-nw-edit>${icon('pencil', 'i16')}แก้ไข</button>
    ${x.status !== 'published' ? `<button type="button" class="btn primary" data-nw-pub>${icon('send', 'i16')}เผยแพร่</button>` : `<button type="button" class="btn amber" data-nw-hide>${icon('eye-off', 'i16')}ซ่อน</button>`}
    <button type="button" class="btn green" data-nw-res>${icon('chart-column', 'i16')}${x.kind === 'survey' ? 'ผลแบบสำรวจ / ' : ''}คนที่ยังไม่อ่าน</button>
    ${x.status === 'draft' ? `<button type="button" class="btn secondary" data-nw-del>${icon('trash-2', 'i16')}ลบร่าง</button>` : ''}`;
  function bindOwn(x, after) {
    const again = async () => { N.at = 0; N.manage = null; if (after) return after(); render(); };
    const on = (sel, fn) => document.querySelectorAll(sel).forEach((b) => { if (!b.dataset.nwBound) { b.dataset.nwBound = '1'; b.addEventListener('click', () => fn(b)); } });
    on('[data-nw-edit]', () => editor(x, x.kind));
    on('[data-nw-pub]', () => publishDialog(x, again));
    on('[data-nw-hide]', async () => { if (await UI.confirm('ซ่อนประกาศนี้? ครูจะไม่เห็นอีก (กดเผยแพร่ใหม่ได้ ไม่แจ้งเตือนซ้ำ)', { title: 'ซ่อนประกาศ', ok: 'ซ่อน', tone: 'warn' })) { try { await rpc('tk_news_hide', { p_id: x.id }); UI.toast('ซ่อนแล้ว'); again(); } catch (e) { UI.toast(e.message); } } });
    on('[data-nw-del]', async () => { if (await UI.confirm('ลบร่างนี้?', { title: 'ลบร่าง', ok: 'ลบ', tone: 'danger' })) { try { await rpc('tk_news_delete', { p_id: x.id }); UI.toast('ลบแล้ว'); location.hash = '#/news/manage'; } catch (e) { UI.toast(e.message); } } });
    on('[data-nw-res]', () => results(x));
  }
  const render = () => T().render();

  function publishDialog(x, after) {
    UI.dialog({ title: 'เผยแพร่ประกาศ', submitLabel: 'เผยแพร่', body: `<p><b>${esc(x.title)}</b></p>
      <label class="nw-chk"><input type="checkbox" name="push" value="1" ${x.pushed ? '' : 'checked'}> ส่งแจ้งเตือนถึงครูและบุคลากรทุกคน (ส่งได้ครั้งเดียวต่อประกาศ)</label>`,
    onSubmit: async (v) => { const n = await rpc('tk_news_publish', { p_id: x.id, p_push: v.push === '1' }); setTimeout(() => UI.toast(n ? `เผยแพร่แล้ว · แจ้งเตือน ${n} คน` : 'เผยแพร่แล้ว'), 500); after(); } });
  }

  /* ---- survey: answer, then results ---- */
  function surveyBox(x) {
    const box = document.getElementById('nw-survey'); if (!box) return;
    const open = surveyOpen(x), mine = x.my_answers || {};
    const locked = !open || (x.answered && x.anonymous);
    const head = `<h3>${icon('list-checks')} แบบสำรวจ</h3><p class="muted small">${x.anonymous ? 'ไม่เก็บชื่อผู้ตอบ (ตอบได้ครั้งเดียว แก้คำตอบไม่ได้)' : 'เก็บชื่อผู้ตอบ · แก้คำตอบได้จนกว่าจะปิดรับ'}${x.closes_at ? ` · ปิดรับ ${esc(when(x.closes_at))}` : ''}</p>`;
    if (locked) {
      box.innerHTML = `<div class="nw-survey">${head}${x.answered ? `<div class="notice success">${icon('circle-check', 'i16')}<span>คุณตอบแบบสำรวจนี้แล้ว ขอบคุณครับ</span></div>` : `<div class="notice warn">${icon('circle-pause', 'i16')}<span>แบบสำรวจนี้ปิดรับคำตอบแล้ว</span></div>`}
        ${x.show_results && x.answered ? `<button type="button" class="btn green" id="nw-see">${icon('chart-column', 'i16')}ดูผลรวม</button>` : ''}</div>`;
    } else {
      box.innerHTML = `<form class="nw-survey" id="nw-sf" novalidate>${head}${(x.questions || []).map((q, i) => qField(q, i, mine[q.id])).join('')}
        <div class="actions"><button type="submit" class="btn primary">${icon('send', 'i16')}${x.answered ? 'บันทึกคำตอบใหม่' : 'ส่งคำตอบ'}</button>${x.show_results && x.answered ? `<button type="button" class="btn green" id="nw-see">${icon('chart-column', 'i16')}ดูผลรวม</button>` : ''}</div></form>`;
      document.getElementById('nw-sf').addEventListener('submit', async (e) => {
        e.preventDefault(); const f = e.target, a = {};
        for (const q of x.questions || []) {
          let v;
          if (q.type === 'multi') v = [...f.querySelectorAll(`[name="${q.id}"]:checked`)].map((c) => c.value);
          else if (q.type === 'single' || q.type === 'scale') { const c = f.querySelector(`[name="${q.id}"]:checked`); v = c ? (q.type === 'scale' ? Number(c.value) : c.value) : null; }
          else v = (f.querySelector(`[name="${q.id}"]`).value || '').trim();
          const empty = v == null || v === '' || (Array.isArray(v) && !v.length);
          if (q.required && empty) { UI.toast(`กรุณาตอบข้อ "${q.label}"`); return; }
          if (!empty) a[q.id] = v;
        }
        const b = f.querySelector('button[type=submit]'); b.disabled = true;
        try { await rpc('tk_survey_answer', { p_id: x.id, p_answers: a }); x.answered = true; x.my_answers = x.anonymous ? null : a; N.at = 0; UI.toast('ส่งคำตอบแล้ว ขอบคุณครับ'); surveyBox(x); }
        catch (er) { UI.toast(er.message); b.disabled = false; }
      });
    }
    UI.refreshIcons();
    const see = document.getElementById('nw-see'); if (see) see.addEventListener('click', () => results(x));
  }
  function qField(q, i, v) {
    const req = q.required ? ' <span class="nw-req" aria-label="ต้องตอบ">*</span>' : '';
    const lab = `<div class="nw-ql"><b>${i + 1}. ${esc(q.label)}</b>${req}</div>`;
    if (q.type === 'text') return `<div class="nw-q">${lab}<textarea class="input" name="${esc(q.id)}" maxlength="1000" rows="3">${esc(v || '')}</textarea></div>`;
    if (q.type === 'scale') return `<div class="nw-q">${lab}<div class="nw-scale">${[1, 2, 3, 4, 5].map((n) => `<label><input type="radio" name="${esc(q.id)}" value="${n}" ${Number(v) === n ? 'checked' : ''}><span>${n}</span></label>`).join('')}</div><small class="muted">1 = น้อยที่สุด · 5 = มากที่สุด</small></div>`;
    const multi = q.type === 'multi', sel = multi ? (Array.isArray(v) ? v : []) : [v];
    return `<div class="nw-q">${lab}<small class="muted">${QT[q.type]}</small><div class="nw-opts">${(q.options || []).map((o) => `<label><input type="${multi ? 'checkbox' : 'radio'}" name="${esc(q.id)}" value="${esc(o)}" ${sel.includes(o) ? 'checked' : ''}><span>${esc(o)}</span></label>`).join('')}</div></div>`;
  }

  async function results(x) {
    let r; try { r = await rpc('tk_survey_results', { p_id: x.id }); } catch (e) { return UI.toast(e.message); }
    const bar = (label, n, total) => { const p = total ? Math.round((n * 100) / total) : 0; return `<div class="nw-bar"><span class="nw-bl">${esc(label)}</span><span class="nw-bt"><i style="width:${p}%"></i></span><span class="nw-bn">${n} (${p}%)</span></div>`; };
    const qs = (r.questions || []).map((q, i) => `<div class="nw-rq"><b>${i + 1}. ${esc(q.label)}</b> <small class="muted">ตอบ ${q.answered} คน${q.avg != null ? ` · เฉลี่ย ${esc(q.avg)}` : ''}</small>
      ${q.counts ? Object.entries(q.counts).map(([k, n]) => bar(k, n, q.answered)).join('') : ''}
      ${q.texts ? (q.texts.length ? `<ul class="nw-texts">${q.texts.map((t) => `<li>${esc(t)}</li>`).join('')}</ul>` : '<p class="muted small">ยังไม่มีคำตอบ</p>') : (q.type === 'text' ? '<p class="muted small">คำตอบแบบข้อความเห็นเฉพาะผู้ลงประกาศ</p>' : '')}</div>`).join('');
    const own = r.own ? `<p class="muted">อ่านแล้ว ${r.reads} จาก ${r.people} คน</p>${r.unread && r.unread.length ? `<details><summary>ยังไม่อ่าน ${r.unread.length} คน</summary><p class="small">${r.unread.map(esc).join(', ')}</p></details>` : ''}` : '';
    UI.dialog({ title: x.kind === 'survey' ? 'ผลแบบสำรวจ' : 'ผู้อ่านประกาศ', size: 'lg', footer: `${r.own && x.kind === 'survey' && r.total ? `<button type="button" class="btn green" id="nw-csv">${icon('download', 'i16')}ดาวน์โหลด CSV</button>` : ''}<button type="button" class="btn ghost" data-close>ปิด</button>`,
      body: `<p><b>${esc(x.title)}</b></p>${own}${x.kind === 'survey' ? `<p>ตอบแล้ว <b>${r.total}</b> คน${r.anonymous ? ' · ไม่เก็บชื่อผู้ตอบ' : ''}</p>${qs}` : ''}` });
    const c = document.getElementById('nw-csv');
    if (c) c.addEventListener('click', () => {
      const Q = x.questions || [], cell = (v) => `"${String(Array.isArray(v) ? v.join(' / ') : v == null ? '' : v).replace(/"/g, '""')}"`;
      const head = [...(r.anonymous ? [] : ['ชื่อ']), 'วันที่', ...Q.map((q) => q.label)];
      const rows = (r.rows || []).map((w) => [...(r.anonymous ? [] : [w.name]), day(w.at), ...Q.map((q) => (w.answers || {})[q.id])]);
      UI.download(`แบบสำรวจ-${x.title.slice(0, 40).replace(/[\\/:*?"<>|]/g, '')}.csv`, [head, ...rows].map((a) => a.map(cell).join(',')).join('\r\n'));
    });
  }

  /* ---- editor (announcers) ---- */
  const isoDay = (iso) => (iso ? new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Bangkok' }).format(new Date(iso)) : '');
  const endOfDay = (d) => (d ? `${d}T23:59:00+07:00` : '');
  function editor(x, kind) {
    const isNew = !x, id = x ? x.id : crypto.randomUUID(), survey = kind === 'survey', answered = !!(x && Number(x.answer_count) > 0);
    let files = x ? [...(x.files || [])] : [];
    let qs = x ? (x.questions || []).map((q) => ({ ...q })) : survey ? [{ id: 'q1', type: 'single', label: '', options: ['', ''], required: true }] : [];
    const qRow = (q, i) => `<div class="nw-qe" data-i="${i}"><div class="nw-qe-h"><b>ข้อ ${i + 1}</b>${answered ? '' : `<button type="button" class="btn ghost sm" data-qdel="${i}" aria-label="ลบข้อนี้">${icon('trash-2', 'i16')}</button>`}</div>
      <input class="input" data-k="label" maxlength="300" placeholder="คำถาม" value="${esc(q.label)}" ${answered ? 'disabled' : ''}>
      <div class="nw-qe-r"><select class="select" data-k="type" ${answered ? 'disabled' : ''}>${Object.entries(QT).map(([k, l]) => `<option value="${k}" ${q.type === k ? 'selected' : ''}>${l}</option>`).join('')}</select>
        <label class="nw-chk"><input type="checkbox" data-k="required" ${q.required ? 'checked' : ''} ${answered ? 'disabled' : ''}> ต้องตอบ</label></div>
      <textarea class="input" data-k="options" rows="3" placeholder="ตัวเลือก บรรทัดละ 1 ข้อ (2–12 ข้อ)" ${['single', 'multi'].includes(q.type) ? '' : 'hidden'} ${answered ? 'disabled' : ''}>${esc((q.options || []).join('\n'))}</textarea></div>`;
    const fileList = () => files.map((f, i) => `<li>${icon(/\.pdf$/i.test(f.path) ? 'file-text' : 'image', 'i16')}<span class="grow">${esc(f.name)}</span><button type="button" class="btn ghost sm" data-fdel="${i}" aria-label="เอาไฟล์ออก">${icon('x', 'i16')}</button></li>`).join('');
    const d = UI.dialog({ title: isNew ? (survey ? 'สร้างแบบสำรวจ' : 'ลงประกาศ') : 'แก้ไข' + (survey ? 'แบบสำรวจ' : 'ประกาศ'), size: 'lg', submitLabel: 'บันทึก',
      body: `<div class="form-grid">
        <div class="field full"><label>หัวข้อ *</label><input class="input" name="title" required minlength="3" maxlength="200" value="${esc(x ? x.title : '')}"></div>
        <div class="field"><label>ประเภท</label><select class="select" name="category">${Object.entries(CAT).map(([k, [l]]) => `<option value="${k}" ${(x ? x.category : 'normal') === k ? 'selected' : ''}>${l}</option>`).join('')}</select></div>
        <div class="field"><label>แสดงถึงวันที่ (ว่าง = ไม่หมดอายุ)</label><input class="input" type="date" name="ends" value="${esc(isoDay(x && x.ends_at))}"></div>
        <div class="field full"><label>เนื้อหา</label><textarea class="input" name="body" rows="6" maxlength="10000">${esc(x ? x.body : '')}</textarea><small class="muted">ขึ้นบรรทัดใหม่ได้ · ลิงก์ที่ขึ้นต้น https:// กดได้</small></div>
        <div class="field full"><label class="nw-chk"><input type="checkbox" name="pinned" value="1" ${x && x.pinned ? 'checked' : ''}> ปักหมุดไว้บนสุด</label></div>
        <div class="field full"><label>ไฟล์แนบ (รูป หรือ PDF รวมไม่เกิน 8 ไฟล์ · ไฟล์ละไม่เกิน 10 MB)</label><input class="input" type="file" id="nw-files" multiple accept="image/jpeg,image/png,image/webp,application/pdf"><ul class="nw-flist" id="nw-flist">${fileList()}</ul></div>
        ${survey ? `<div class="field full"><h3>${icon('list-checks')} คำถาม</h3>${answered ? '<div class="notice warn"><span>มีคนตอบแล้ว แก้คำถามไม่ได้ (แก้หัวข้อ เนื้อหา และวันปิดรับได้)</span></div>' : ''}<div id="nw-qs">${qs.map(qRow).join('')}</div>
          ${answered ? '' : `<button type="button" class="btn secondary" id="nw-qadd">${icon('plus', 'i16')}เพิ่มคำถาม</button>`}</div>
          <div class="field"><label>ปิดรับคำตอบวันที่ (ว่าง = ไม่ปิด)</label><input class="input" type="date" name="closes" value="${esc(isoDay(x && x.closes_at))}"></div>
          <div class="field"><label class="nw-chk"><input type="checkbox" name="anonymous" value="1" ${x && x.anonymous ? 'checked' : ''} ${answered ? 'disabled' : ''}> ไม่เก็บชื่อผู้ตอบ</label>
            <label class="nw-chk"><input type="checkbox" name="show_results" value="1" ${!x || x.show_results ? 'checked' : ''}> ให้ผู้ตอบเห็นผลรวม</label></div>` : ''}
        ${!x || x.status !== 'published' ? `<div class="field full"><label>เมื่อกดบันทึก</label><select class="select" name="then"><option value="draft">เก็บเป็นร่าง (ยังไม่มีใครเห็น)</option><option value="push" selected>เผยแพร่และแจ้งเตือนครูทุกคน</option><option value="pub">เผยแพร่ ไม่แจ้งเตือน</option></select></div>` : ''}
      </div>`,
      onSubmit: async (v, f) => {
        const read = () => [...f.querySelectorAll('.nw-qe')].map((row, i) => ({ id: qs[i].id, label: row.querySelector('[data-k=label]').value.trim(), type: row.querySelector('[data-k=type]').value,
          required: row.querySelector('[data-k=required]').checked, options: ['single', 'multi'].includes(row.querySelector('[data-k=type]').value) ? row.querySelector('[data-k=options]').value.split('\n').map((s) => s.trim()).filter(Boolean) : undefined }));
        const questions = survey ? (answered ? x.questions : read()) : [];
        if (survey && !answered) {
          if (!questions.length) throw new Error('เพิ่มคำถามอย่างน้อย 1 ข้อ');
          const bad = questions.findIndex((q) => !q.label || (q.options && (q.options.length < 2 || q.options.length > 12 || new Set(q.options).size !== q.options.length)));
          if (bad >= 0) throw new Error(`ข้อ ${bad + 1}: ใส่คำถาม และตัวเลือก 2–12 ข้อไม่ซ้ำกัน`);
        }
        const id2 = await rpc('tk_news_save', { p: { id, kind, title: v.title.trim(), body: v.body || '', category: v.category, pinned: v.pinned === '1', ends_at: endOfDay(v.ends), files,
          questions, anonymous: answered ? x.anonymous : v.anonymous === '1', show_results: v.show_results === '1', closes_at: endOfDay(v.closes) } });
        N.at = 0; N.manage = null;
        if (v.then && v.then !== 'draft') { const n = await rpc('tk_news_publish', { p_id: id2, p_push: v.then === 'push' }); setTimeout(() => UI.toast(n ? `เผยแพร่แล้ว · แจ้งเตือน ${n} คน` : 'เผยแพร่แล้ว'), 500); }
        location.hash = '#/news?id=' + id2; render();
      } });
    const form = d.form;
    const drawQs = () => { const b = form.querySelector('#nw-qs'); if (!b) return; b.innerHTML = qs.map(qRow).join(''); UI.refreshIcons(); bindQs(); };
    const keep = () => { form.querySelectorAll('.nw-qe').forEach((row, i) => { qs[i].label = row.querySelector('[data-k=label]').value; qs[i].type = row.querySelector('[data-k=type]').value;
      qs[i].required = row.querySelector('[data-k=required]').checked; qs[i].options = row.querySelector('[data-k=options]').value.split('\n'); }); };
    function bindQs() {
      form.querySelectorAll('[data-qdel]').forEach((b) => b.addEventListener('click', () => { keep(); qs.splice(Number(b.dataset.qdel), 1); drawQs(); }));
      form.querySelectorAll('[data-k=type]').forEach((s) => s.addEventListener('change', () => { s.closest('.nw-qe').querySelector('[data-k=options]').hidden = !['single', 'multi'].includes(s.value); }));
    }
    bindQs();
    const add = form.querySelector('#nw-qadd');
    if (add) add.addEventListener('click', () => { keep(); if (qs.length >= 20) return UI.toast('ได้ไม่เกิน 20 ข้อ'); const n = Math.max(0, ...qs.map((q) => Number(q.id.slice(1)) || 0)) + 1; qs.push({ id: 'q' + n, type: 'single', label: '', options: ['', ''], required: false }); drawQs(); });
    const drawFiles = () => { form.querySelector('#nw-flist').innerHTML = fileList(); UI.refreshIcons(); form.querySelectorAll('[data-fdel]').forEach((b) => b.addEventListener('click', () => { files.splice(Number(b.dataset.fdel), 1); drawFiles(); })); };
    drawFiles();
    form.querySelector('#nw-files').addEventListener('change', async (e) => {
      const inp = e.target, picked = [...inp.files]; inp.value = '';
      for (const file of picked) {
        if (files.length >= 8) { UI.toast('ไฟล์แนบได้ไม่เกิน 8 ไฟล์'); break; }
        const pdf = file.type === 'application/pdf', img = /^image\/(jpeg|png|webp)$/.test(file.type);
        if (!pdf && !img) { UI.toast(`${file.name}: รับเฉพาะรูปหรือ PDF`); continue; }
        try {
          const blob = img ? await UI.shrinkImage(file, 1600, 0.85) : file;
          if (blob.size > 10 * 1024 * 1024) { UI.toast(`${file.name}: ใหญ่เกิน 10 MB`); continue; }
          const path = `${id}/${Date.now()}-${files.length}.${pdf ? 'pdf' : 'jpg'}`;
          const { error } = await sb().storage.from('tk-news').upload(path, blob, { contentType: pdf ? 'application/pdf' : 'image/jpeg', upsert: false });
          if (error) throw new Error(error.message);
          files.push({ path, name: file.name.slice(0, 200), type: pdf ? 'application/pdf' : 'image/jpeg' }); drawFiles();
        } catch (er) { UI.toast(`${file.name}: อัปโหลดไม่สำเร็จ · ${er.message}`); }
      }
    });
  }

  /* ---- manage (announcers) ---- */
  async function managePage() {
    const here = location.hash;
    if (!N.canPost()) return T().setPage('จัดการประกาศ', UI.empty('ลงประกาศได้เฉพาะผู้ดูแลระบบ รองผู้อำนวยการ หัวหน้างาน และผู้อนุมัติ', 'lock'));
    T().setPage('จัดการประกาศ', '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
    let L; try { L = N.manage = (await rpc('tk_news_list', { p_manage: true })) || []; } catch (e) { return T().setPage('จัดการประกาศ', `<div class="notice warn">${esc(e.message)}</div>`); }
    if (location.hash !== here) return;
    L = L.filter((x) => x.can_edit);
    T().setPage('จัดการประกาศ', `<div class="page-head acts-only"><div class="actions"><button type="button" class="btn primary" id="nw-new">${icon('plus')}ลงประกาศ</button><button type="button" class="btn green" id="nw-newq">${icon('list-checks')}สร้างแบบสำรวจ</button></div></div>
      <div class="card"><div class="card-head"><h3>ประกาศที่ฉันจัดการได้</h3></div><div class="card-body">${L.length ? `<div class="tbl-wrap nw-man"><table class="tbl"><thead><tr><th>หัวข้อ</th><th>สถานะ</th><th>เผยแพร่</th><th>อ่าน</th><th>ตอบ</th><th></th></tr></thead><tbody>
        ${L.map((x) => `<tr><td><b>${esc(x.title)}</b><div class="nw-bs">${badges({ ...x, status: null })}</div><div class="muted small">${esc(x.by_name || '')}</div></td><td><span class="badge ${ST[x.status][1]}">${ST[x.status][0]}</span></td>
          <td>${esc(when(x.published_at))}</td><td>${Number(x.reads || 0)}</td><td>${x.kind === 'survey' ? Number(x.answer_count || 0) : '-'}</td>
          <td><a class="btn secondary sm" href="#/news?id=${esc(x.id)}">${icon('arrow-right', 'i16')}เปิด</a></td></tr>`).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีประกาศ · กด "ลงประกาศ" เพื่อเริ่ม', 'megaphone')}</div></div>`);
    document.getElementById('nw-new').addEventListener('click', () => editor(null, 'news'));
    document.getElementById('nw-newq').addEventListener('click', () => editor(null, 'survey'));
  }

  /* ---- home card: the 3 newest (pinned first) ---- */
  N.homeCard = () => {
    if (!N.on()) return '';
    if (!N.list || Date.now() - N.at > 300000) load().then(() => { if (/^#\/?$/.test(location.hash) || location.hash === '') T().render(); }).catch(() => {});
    const L = (N.list || []).slice(0, 3);
    if (L.some((x) => imgsOf(x).length)) setTimeout(() => fillThumbs(document.querySelector('.nw-home')), 0);
    return `<div class="card nw-home"><div class="card-head"><h3>${icon('megaphone')} ประกาศล่าสุด${N.unread ? ` <span class="badge b-danger">${N.unread}</span>` : ''}</h3><a class="small" href="#/news">ทั้งหมด →</a></div><div class="card-body">
      ${!N.list ? '<p class="muted">กำลังโหลด…</p>' : L.length ? L.map((x) => `<a class="hm-row" href="#/news?id=${esc(x.id)}">${thumb(x, 'nw-hthumb')}<span class="grow"><b>${x.is_read ? '' : '<span class="nw-dot"></span>'}${esc(x.title)}</b><small>${esc(when(x.published_at))}</small></span>${x.category === 'urgent' ? '<span class="badge b-danger">ด่วน</span>' : x.kind === 'survey' ? '<span class="badge b-info">แบบสำรวจ</span>' : ''}</a>`).join('') : UI.empty('ยังไม่มีประกาศ', 'megaphone')}</div></div>`;
  };

  N.route = (sub, q) => (sub === 'manage' ? managePage() : sub === 'pr' && window.Pr ? Pr.page(q) : listPage(q));
})();
