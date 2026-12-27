/* งานโภชนาการและอนามัย (owner, 27 Dec 2026; spec docs/specs/2026-12-27-nutrition-design.md). Loaded by js/repair.js only when a #/nt page opens.
   Every right is decided in the database (nt_* functions); hiding a button here is only for looks. Everything from the database or a file goes through esc(). */
(function () {
  'use strict';
  const { Store, setPage } = window.TK;
  const sb = Store.sb, { esc, icon } = UI;
  const BUCKET = 'nt-files';
  const TITLE = 'งานโภชนาการและอนามัย';
  const PAGES = { '': 'ภาพรวมร้านอาหาร', check: 'ตรวจร้าน', reports: 'เรื่องที่นักเรียนแจ้ง', report: 'รายงาน', settings: 'ตั้งค่างานโภชนาการ' };
  const GRP = { 1: 'ผู้สัมผัสอาหาร', 2: 'อาหารและการเก็บ', 3: 'ภาชนะและอุปกรณ์', 4: 'น้ำและน้ำแข็ง', 5: 'สถานที่และขยะ' };
  const LV = { excellent: ['ดีมาก', 'b-success'], good: ['ดี', 'b-info'], improve: ['ต้องปรับปรุง', 'b-danger'] };
  const KIND = { food: 'ร้านอาหาร', welfare: 'ร้านค้าสวัสดิการ', cafe: 'ร้านกาแฟ / คาเฟ่' };
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const boxed = (html) => `<div class="card"><div class="card-body">${html}</div></div>`;
  const isDay = (v) => /^\d{4}-\d{2}-\d{2}$/.test(v || '');

  async function rpc(name, args) {
    const { data, error } = await sb.rpc(name, args);
    if (error) throw new Error(/Failed to fetch|NetworkError/i.test(error.message || '') ? 'อินเทอร์เน็ตขาดหาย กรุณาลองใหม่' : error.message || 'ทำรายการไม่สำเร็จ');
    return data;
  }
  // one nt_board call per week shown; dropped after a save or an nt-* notice
  const boards = new Map();
  async function board(week) {
    const k = week || '';
    if (!boards.has(k)) boards.set(k, rpc('nt_board', { p_week: week || null }).catch((e) => { boards.delete(k); throw e; }));
    return boards.get(k);
  }

  const addDays = (iso, n) => { const d = new Date(iso + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  const thDay = (iso) => new Date(iso + 'T00:00:00Z').toLocaleDateString('th-TH', { day: 'numeric', month: 'short', year: '2-digit', timeZone: 'UTC' });
  const st = (cls, ic, label, n, sub, href) => `<a class="svc-st ${cls}" href="${href}"><span class="svc-st-ic">${icon(ic)}</span><span><b>${esc(label)}</b><strong>${esc(n)}</strong><small>${esc(sub)}</small></span></a>`;

  /* ---- ภาพรวม ---- */
  async function overview(q) {
    setPage(PAGES[''], boxed(`<p class="muted">กำลังโหลด…</p>`));
    const week = isDay(q.get('week')) ? q.get('week') : '';
    let b; try { b = await board(week); } catch (e) { return setPage(PAGES[''], boxed(`<p class="notice warn">${esc(e.message)}</p>`)); }
    const cur = (Store.ntMe && Store.ntMe.week) || b.week, isCur = b.week === cur, f = q.get('f') || '';
    const shops = b.shops || [], done = shops.filter((s) => s.last), bad = done.filter((s) => s.last.level === 'improve');
    const open = shops.reduce((n, s) => n + (Number(s.open_reports) || 0), 0);
    const wq = week ? `week=${week}&` : '';
    const cards = `<div class="svc-sts">
      ${st('blue', 'clipboard-check', 'ตรวจแล้ว', `${done.length}/${shops.length}`, isCur ? 'ร้านในสัปดาห์นี้' : 'ร้านในสัปดาห์นั้น', `#/nt?${wq}f=done`)}
      ${st('orange', 'store', 'ยังไม่ตรวจ', shops.length - done.length, 'ร้าน', `#/nt?${wq}f=todo`)}
      ${st('purple', 'triangle-alert', 'ต้องปรับปรุง', bad.length, 'คะแนนต่ำกว่า 75%', `#/nt?${wq}f=improve`)}
      ${st('green', 'message-square-warning', 'เรื่องที่นักเรียนแจ้ง', open, 'ยังไม่ปิดเรื่อง', '#/nt/reports')}</div>`;
    const picker = `<div class="nt-week card"><a class="btn ghost" href="#/nt?week=${addDays(b.week, -7)}${f ? '&f=' + encodeURIComponent(f) : ''}" aria-label="สัปดาห์ก่อน">${icon('chevron-left')}</a>
      <b>สัปดาห์ ${esc(thDay(b.week))} – ${esc(thDay(addDays(b.week, 4)))}${isCur ? ' (สัปดาห์นี้)' : ''}</b>
      ${isCur ? '<span class="nt-week-sp"></span>' : `<a class="btn ghost" href="#/nt?week=${addDays(b.week, 7) >= cur ? '' : addDays(b.week, 7)}${f ? '&f=' + encodeURIComponent(f) : ''}" aria-label="สัปดาห์ถัดไป">${icon('chevron-right')}</a>`}
      ${f ? `<a class="btn ghost" href="#/nt${week ? '?week=' + week : ''}">${icon('x')} ล้างตัวกรอง</a>` : ''}</div>`;
    const list = shops.filter((s) => (f === 'done' ? s.last : f === 'todo' ? !s.last : f === 'improve' ? s.last && s.last.level === 'improve' : true));
    const grid = list.length ? `<div class="nt-shops">${list.map((s) => shopCard(s, isCur)).join('')}</div>` : boxed(UI.empty(shops.length ? 'ไม่มีร้านตามตัวกรองนี้' : 'ยังไม่มีร้าน · หัวหน้างานเพิ่มร้านได้ที่ ตั้งค่างานโภชนาการ', 'store'));
    setPage(PAGES[''], cards + picker + grid);
  }
  function shopCard(s, isCur) {
    const L = s.last, lv = L ? LV[L.level] || LV.good : null, fails = (L && L.fails) || [];
    return `<article class="nt-shop card ${L ? 'nt-' + esc(L.level) : 'nt-none'}">
      <div class="nt-shop-h"><span class="nt-shop-n"><b>${esc(s.name)}</b><small class="muted">${esc(KIND[s.kind] || '')}${s.zone ? ' · ' + esc(s.zone) : ''}</small></span>
        ${L ? `<span class="nt-score"><strong>${esc(L.score)}%</strong><span class="badge ${lv[1]}">${lv[0]}</span></span>` : '<span class="badge b-warning">ยังไม่ตรวจสัปดาห์นี้</span>'}</div>
      ${L ? `<p class="muted small">ตรวจ ${esc(UI.fmtDate(L.at, true))} · ${esc(L.by_name || '')}</p>` : ''}
      ${fails.length ? `<div class="nt-fails"><span class="small">ต้องแก้ ${fails.length} ข้อ</span><ul>${fails.slice(0, 3).map((t) => `<li>${esc(t)}</li>`).join('')}${fails.length > 3 ? `<li class="muted">อีก ${fails.length - 3} ข้อ</li>` : ''}</ul></div>` : ''}
      <div class="nt-shop-f">${Number(s.open_reports) ? `<span class="badge b-danger">${icon('message-square-warning', 'i16')} นักเรียนแจ้ง ${esc(s.open_reports)} เรื่อง</span>` : '<span></span>'}
        ${isCur ? `<a class="btn ${L ? 'ghost' : 'primary'}" href="#/nt/check?shop=${encodeURIComponent(s.id)}">${icon('clipboard-check')} ${L ? 'ตรวจอีกครั้ง' : 'ตรวจร้าน'}</a>` : ''}</div>
    </article>`;
  }

  /* ---- ตรวจร้าน ---- */
  async function check(q) {
    setPage(PAGES.check, boxed(`<p class="muted">กำลังโหลด…</p>`));
    let b; try { b = await board(''); } catch (e) { return setPage(PAGES.check, boxed(`<p class="notice warn">${esc(e.message)}</p>`)); }
    const shops = b.shops || [], shop = shops.find((s) => s.id === q.get('shop'));
    const pick = `<label class="field nt-pick"><span class="label">เลือกร้าน</span><select class="select" id="nt-shop"><option value="">— เลือกร้าน —</option>${shops.map((s) => `<option value="${esc(s.id)}" ${shop && s.id === shop.id ? 'selected' : ''}>${esc(s.name)}${s.last ? ' · ตรวจแล้ว ' + esc(s.last.score) + '%' : ''}</option>`).join('')}</select></label>`;
    const bindPick = () => $('#nt-shop').addEventListener('change', (e) => { location.hash = e.target.value ? '#/nt/check?shop=' + encodeURIComponent(e.target.value) : '#/nt/check'; });
    if (!shop) { setPage(PAGES.check, boxed(pick + (q.get('shop') ? '<p class="notice warn">ไม่พบร้านนี้ หรือร้านถูกปิดใช้งาน</p>' : ''))); return bindPick(); }
    const items = b.items || [];
    if (!items.length) { setPage(PAGES.check, boxed(pick + UI.empty('ยังไม่มีเกณฑ์ตรวจ · หัวหน้างานเพิ่มได้ที่ ตั้งค่างานโภชนาการ', 'list'))); return bindPick(); }
    const id = crypto.randomUUID(), A = new Map();   // item id → { ok, note, blob, photo }
    const groups = [...new Set(items.map((i) => i.grp))];
    const row = (it, n) => `<li class="nt-item" data-nt-item="${esc(it.id)}"><div class="nt-item-t"><span class="nt-no">${n}</span><span>${esc(it.text)}</span></div>
      <div class="nt-ok" role="group" aria-label="ผลการตรวจ"><button type="button" class="nt-b nt-pass" data-nt-ok="1" aria-pressed="false">${icon('check')} ผ่าน</button><button type="button" class="nt-b nt-fail" data-nt-ok="0" aria-pressed="false">${icon('x')} ไม่ผ่าน</button></div>
      <div class="nt-more" hidden><label class="nt-ph"><span class="nt-ph-v">${icon('camera')}</span><span><b>ถ่ายรูปจุดที่ไม่ผ่าน <span class="req">*</span></b><small class="muted">ถ่ายเฉพาะจุดที่พบ ไม่ให้ติดหน้าคน</small></span><input type="file" accept="image/*" capture="environment"></label>
        <input class="input" maxlength="300" placeholder="หมายเหตุ (ไม่บังคับ)" aria-label="หมายเหตุของข้อนี้"></div></li>`;
    let n = 0;
    const form = `<div class="card nt-head"><div class="card-body">${pick}<p class="muted small">${esc(KIND[shop.kind] || '')}${shop.zone ? ' · ' + esc(shop.zone) : ''} · สัปดาห์ ${esc(thDay(b.week))}${shop.last ? ` · ครั้งก่อน ${esc(shop.last.score)}%` : ''}</p></div></div>
      ${groups.map((g) => `<section class="card nt-grp"><div class="card-body"><h3>${esc(GRP[g] || 'หมวด ' + g)}</h3><ol class="nt-items">${items.filter((i) => i.grp === g).map((it) => row(it, ++n)).join('')}</ol></div></section>`).join('')}
      <div class="card"><div class="card-body"><label class="field"><span class="label">หมายเหตุรวม (ไม่บังคับ)</span><textarea class="textarea" id="nt-note" maxlength="500" rows="2"></textarea></label></div></div>
      <div class="nt-bar"><span class="nt-sum"><span id="nt-count">ตรวจแล้ว 0/${items.length}</span><strong id="nt-score">–</strong></span>
        <button type="button" class="btn ghost" id="nt-all">${icon('check-check')} ผ่านทั้งหมด</button><button type="button" class="btn primary" id="nt-save">${icon('save')} บันทึกผลตรวจ</button></div>`;
    setPage(PAGES.check, form);
    bindPick();
    const total = items.length;
    const sum = () => {
      const done = [...A.values()].filter((a) => a.ok !== undefined), pass = done.filter((a) => a.ok).length;
      $('#nt-count').textContent = `ตรวจแล้ว ${done.length}/${total}`;
      $('#nt-score').textContent = done.length === total ? Math.round((100 * pass) / total) + '%' : '–';
    };
    const set = (li, ok) => {
      const a = A.get(li.dataset.ntItem) || {}; a.ok = ok; A.set(li.dataset.ntItem, a);
      $$('[data-nt-ok]', li).forEach((b2) => b2.setAttribute('aria-pressed', String(b2.dataset.ntOk === (ok ? '1' : '0'))));
      li.classList.toggle('is-fail', !ok); li.classList.toggle('is-pass', ok); $('.nt-more', li).hidden = ok; sum();
    };
    $$('[data-nt-item]').forEach((li) => {
      $$('[data-nt-ok]', li).forEach((b2) => b2.addEventListener('click', () => set(li, b2.dataset.ntOk === '1')));
      $('.nt-more .input', li).addEventListener('input', (e) => { const a = A.get(li.dataset.ntItem) || {}; a.note = e.target.value; A.set(li.dataset.ntItem, a); });
      const inp = $('input[type=file]', li);
      inp.addEventListener('change', async () => {
        const f = inp.files[0]; if (!f) return;
        try {
          const blob = await UI.shrinkImage(f, 1280, 0.8), a = A.get(li.dataset.ntItem) || {};
          a.blob = blob; a.photo = null; A.set(li.dataset.ntItem, a);
          const im = new Image(); im.alt = 'รูปจุดที่ไม่ผ่าน'; im.onload = () => URL.revokeObjectURL(im.src); im.src = URL.createObjectURL(blob);
          $('.nt-ph-v', li).replaceChildren(im);
        } catch (e) { UI.toast('เปิดรูปนี้ไม่ได้ กรุณาถ่ายใหม่', 'error'); }
        inp.value = '';
      });
    });
    $('#nt-all').addEventListener('click', () => $$('[data-nt-item]').forEach((li) => { const a = A.get(li.dataset.ntItem); if (!a || a.ok === undefined) set(li, true); }));
    const btn = $('#nt-save');
    btn.addEventListener('click', async () => {
      const lis = $$('[data-nt-item]'), miss = lis.filter((li) => { const a = A.get(li.dataset.ntItem); return !a || a.ok === undefined; });
      if (miss.length) { UI.toast(`ยังไม่ได้ตรวจอีก ${miss.length} ข้อ`, 'error'); miss[0].scrollIntoView({ block: 'center' }); return; }
      const noPic = lis.filter((li) => { const a = A.get(li.dataset.ntItem); return !a.ok && !a.blob && !a.photo; });
      if (noPic.length) { UI.toast(`ข้อที่ไม่ผ่านต้องถ่ายรูป (ยังขาด ${noPic.length} ข้อ)`, 'error'); noPic[0].scrollIntoView({ block: 'center' }); return; }
      btn.disabled = true; btn.classList.add('busy');
      try {
        let k = 0;
        for (const li of lis) {   // one at a time: a failed upload stops before the save, a retry skips what is already up
          const a = A.get(li.dataset.ntItem); k++;
          if (a.ok || !a.blob || a.photo) continue;
          const path = `${id}/i${k}-${Date.now()}.jpg`;
          const { error } = await sb.storage.from(BUCKET).upload(path, a.blob, { contentType: 'image/jpeg', upsert: false });
          if (error) throw new Error('อัปโหลดรูปไม่สำเร็จ กรุณาลองใหม่');
          a.photo = path;
        }
        const answers = lis.map((li) => { const a = A.get(li.dataset.ntItem); return { item: li.dataset.ntItem, ok: !!a.ok, note: a.ok ? '' : (a.note || '').trim(), photo: a.ok ? null : a.photo }; });
        const r = await rpc('nt_check_save', { p: { id, shop_id: shop.id, answers, note: $('#nt-note').value.trim() } });
        boards.clear();
        UI.toast(`บันทึกผลตรวจ ${shop.name} แล้ว · ${r && r.score != null ? r.score : ''}%`, 'success');
        Store.loadNtMe().catch(() => null);
        location.hash = '#/nt';
      } catch (e) { UI.toast(e.message, 'error'); btn.disabled = false; btn.classList.remove('busy'); }
    });
  }

  function route(sub, q) {
    const page = String(sub || '').replace(/^\//, '').split(/[/?]/)[0];
    const me = Store.ntMe;
    q = q instanceof URLSearchParams ? q : new URLSearchParams(q || '');
    if (!me || !me.staff) return setPage(TITLE, boxed(UI.empty('เฉพาะทีมงานโภชนาการและอนามัย', 'lock')));
    if (!(page in PAGES)) { location.replace('#/nt'); return; }
    if (page === '') return overview(q);
    if (page === 'check') return check(q);
    setPage(PAGES[page] || TITLE, boxed(`<p class="muted">${icon('construction', 'i16')} ${esc(PAGES[page])} · กำลังสร้าง</p>`));
  }
  // an nt-* notice: the board may have changed; redraw only the overview (never a check form being filled)
  function refresh() { boards.clear(); if (/^#\/nt(\?|$)/.test(location.hash)) window.TK.render(); }

  window.Nutrition = { route, refresh };
})();
