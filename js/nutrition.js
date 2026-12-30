/* งานโภชนาการและอนามัย (owner, 27 Dec 2026; spec docs/specs/2026-12-27-nutrition-design.md). Loaded by js/repair.js only when a #/nt page opens.
   Every right is decided in the database (nt_* functions); hiding a button here is only for looks. Everything from the database or a file goes through esc(). */
(function () {
  'use strict';
  const { Store, setPage } = window.TK;
  const sb = Store.sb, { esc, icon } = UI;
  const BUCKET = 'nt-files';
  const TITLE = 'งานโภชนาการและอนามัย';
  const PAGES = { '': 'ภาพรวมร้านอาหาร', check: 'ตรวจร้าน', shop: 'ประวัติร้าน', reports: 'เรื่องที่นักเรียนแจ้ง', report: 'รายงาน', settings: 'ตั้งค่างานโภชนาการ' };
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
  // ordinary teachers (owner 30 Dec 2026: "ครูทั่วไปสามารถดูภาพรวมได้") read nt_overview: no inspector name, no student reports, no photos
  const viewOnly = () => !(Store.ntMe && Store.ntMe.staff);
  async function board(week) {
    const ro = viewOnly(), k = (ro ? 'v:' : '') + (week || '');
    if (!boards.has(k)) boards.set(k, rpc(ro ? 'nt_overview' : 'nt_board', { p_week: week || null }).catch((e) => { boards.delete(k); throw e; }));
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
    const cur = (Store.ntMe && Store.ntMe.week) || b.week, isCur = b.week === cur, f = q.get('f') || '', z = q.get('z');
    // one link builder keeps the week, the status filter and the zone together
    const go = (o) => { const p = new URLSearchParams(); const v = { week, f, z, ...o }; ['week', 'f', 'z'].forEach((k) => { if (v[k]) p.set(k, v[k]); }); const t = p.toString(); return '#/nt' + (t ? '?' + t : ''); };
    const all = b.shops || [], zKey = (s) => (s.zone || '').trim() || '-', zName = (k) => (k === '-' ? 'ไม่ระบุที่ตั้ง' : k);
    const shops = z ? all.filter((s) => zKey(s) === z) : all, done = shops.filter((s) => s.last), bad = done.filter((s) => s.last.level === 'improve');
    const open = shops.reduce((n, s) => n + (Number(s.open_reports) || 0), 0);
    const wq = week ? `week=${week}&` : '', ro = viewOnly();
    const cards = `<div class="svc-sts">
      ${st('blue', 'clipboard-check', 'ตรวจแล้ว', `${done.length}/${shops.length}`, isCur ? 'ร้านในสัปดาห์นี้' : 'ร้านในสัปดาห์นั้น', esc(go({ f: 'done' })))}
      ${st('orange', 'store', 'ยังไม่ตรวจ', shops.length - done.length, 'ร้าน', esc(go({ f: 'todo' })))}
      ${st('purple', 'triangle-alert', 'ต้องปรับปรุง', bad.length, 'คะแนนต่ำกว่า 75%', esc(go({ f: 'improve' })))}
      ${ro ? '' : st('green', 'message-square-warning', 'เรื่องที่นักเรียนแจ้ง', open, 'ยังไม่ปิดเรื่อง', '#/nt/reports')}</div>`;
    const picker = `<div class="nt-week card"><a class="btn ghost" href="${esc(go({ week: addDays(b.week, -7) }))}" aria-label="สัปดาห์ก่อน">${icon('chevron-left')}</a>
      <b>สัปดาห์ ${esc(thDay(b.week))} – ${esc(thDay(addDays(b.week, 4)))}${isCur ? ' (สัปดาห์นี้)' : ''}</b>
      ${isCur ? '<span class="nt-week-sp"></span>' : `<a class="btn ghost" href="${esc(go({ week: addDays(b.week, 7) >= cur ? '' : addDays(b.week, 7) }))}" aria-label="สัปดาห์ถัดไป">${icon('chevron-right')}</a>`}
      ${f || z ? `<a class="btn ghost" href="${esc(go({ f: '', z: '' }))}">${icon('x')} ล้างตัวกรอง</a>` : ''}</div>`;
    const zones = [...new Set(all.map(zKey))];   // in the shops' own order (sort, name)
    const zoneBar = zones.length > 1 ? `<div class="chips nt-zones" role="group" aria-label="โซน"><a class="chip ${z ? '' : 'on'}" href="${esc(go({ z: '' }))}">ทุกโซน (${all.length})</a>${zones.map((k) => `<a class="chip ${z === k ? 'on' : ''}" href="${esc(go({ z: k }))}">${esc(zName(k))} (${all.filter((s) => zKey(s) === k).length})</a>`).join('')}</div>` : '';
    const list = shops.filter((s) => (f === 'done' ? s.last : f === 'todo' ? !s.last : f === 'improve' ? s.last && s.last.level === 'improve' : true));
    const cardsOf = (l) => `<div class="nt-shops">${l.map((s) => shopCard(s, isCur && !ro, ro)).join('')}</div>`;
    // several zones and no zone chosen: one heading per zone (zones with no shop left after the filter are skipped)
    const body = zones.length > 1 && !z ? zones.map((k) => { const l = list.filter((s) => zKey(s) === k); return l.length ? `<section class="nt-zone"><h3>${icon('building', 'i16')} ${esc(zName(k))} <span class="muted">${l.length} ร้าน</span></h3>${cardsOf(l)}</section>` : ''; }).join('') : cardsOf(list);
    const grid = list.length ? body : boxed(UI.empty(shops.length ? 'ไม่มีร้านตามตัวกรองนี้' : ro ? 'ยังไม่มีร้านในระบบ · ทีมงานโภชนาการกำลังเตรียมข้อมูล' : 'ยังไม่มีร้าน · หัวหน้างานเพิ่มร้านได้ที่ ตั้งค่างานโภชนาการ', 'store'));
    setPage(PAGES[''], (ro ? `<p class="notice info">${icon('eye', 'i16')} ดูได้อย่างเดียว · ผลการตรวจล่าสุดของแต่ละร้านในสัปดาห์ ตรวจโดยทีมงานโภชนาการและอนามัย</p>` : '') + cards + picker + zoneBar + grid);
  }
  function shopCard(s, isCur, ro) {
    const L = s.last, lv = L ? LV[L.level] || LV.good : null, fails = (L && L.fails) || [];
    return `<article class="nt-shop card ${L ? 'nt-' + esc(L.level) : 'nt-none'}">
      <div class="nt-shop-h"><span class="nt-shop-n">${ro ? `<b>${esc(s.name)}</b>` : `<a href="#/nt/shop/${encodeURIComponent(s.id)}"><b>${esc(s.name)}</b></a>`}<small class="muted">${esc(KIND[s.kind] || '')}${s.zone ? ' · ' + esc(s.zone) : ''}</small></span>
        ${L ? `<span class="nt-score"><strong>${esc(L.score)}%</strong><span class="badge ${lv[1]}">${lv[0]}</span></span>` : '<span class="badge b-warning">ยังไม่ตรวจสัปดาห์นี้</span>'}</div>
      ${L ? `<p class="muted small">ตรวจ ${esc(UI.fmtDate(L.at, true))}${L.by_name ? ' · ' + esc(L.by_name) : ''}</p>` : ''}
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

  /* ---- ประวัติร้าน ---- */
  async function shopPage(id) {
    setPage('ประวัติร้าน', boxed(`<p class="muted">กำลังโหลด…</p>`));
    let d, b; try { [d, b] = await Promise.all([rpc('nt_shop', { p_id: id }), board('').catch(() => null)]); } catch (e) { return setPage('ประวัติร้าน', boxed(`<p class="notice warn">${esc(e.message)}</p>`)); }
    const s = d.shop || {}, checks = d.checks || [], txt = new Map(((b && b.items) || []).map((i) => [i.id, i.text]));
    const fails = new Map(); checks.forEach((c) => (c.answers || []).forEach((a) => { if (!a.ok) fails.set(a.item, (fails.get(a.item) || 0) + 1); }));
    const top = [...fails].sort((x, y) => y[1] - x[1]).slice(0, 5);
    const bars = checks.slice(0, 12).reverse();
    const head = `<div class="card"><div class="card-body nt-sh"><div><h2>${esc(s.name)}</h2><p class="muted">${esc(KIND[s.kind] || '')}${s.zone ? ' · ' + esc(s.zone) : ''}${s.active === false ? ' · ปิดใช้งาน' : ''}</p></div>
      ${s.active !== false ? `<a class="btn primary" href="#/nt/check?shop=${encodeURIComponent(s.id)}">${icon('clipboard-check')} ตรวจร้าน</a>` : ''}</div></div>`;
    const chart = bars.length ? `<div class="card"><div class="card-body"><h3>คะแนน ${bars.length} ครั้งล่าสุด</h3><div class="nt-bars" role="img" aria-label="กราฟคะแนนการตรวจ">${bars.map((c) => `<span class="nt-bar-c nt-${esc(c.level)}" style="--h:${Math.max(4, Math.min(100, Number(c.score) || 0))}%" title="${esc(thDay(c.week))} · ${esc(c.score)}%"><i>${esc(c.score)}</i></span>`).join('')}</div></div></div>` : '';
    const oft = top.length ? `<div class="card"><div class="card-body"><h3>ข้อที่ไม่ผ่านบ่อย</h3><ol class="nt-oft">${top.map(([k, n]) => `<li>${esc(txt.get(k) || 'เกณฑ์ที่ปิดใช้แล้ว')} <span class="badge b-danger">${n} ครั้ง</span></li>`).join('')}</ol></div></div>` : '';
    const hist = checks.length ? `<div class="card"><div class="card-body"><h3>ประวัติผลตรวจ</h3><div class="tbl-wrap"><table class="tbl nt-hist"><thead><tr><th>วันที่ตรวจ</th><th>คะแนน</th><th>ไม่ผ่าน</th><th>ผู้ตรวจ</th><th></th></tr></thead><tbody>
      ${checks.map((c, i) => `<tr><td>${esc(UI.fmtDate(c.at, true))}</td><td><b>${esc(c.score)}%</b> <span class="badge ${(LV[c.level] || LV.good)[1]}">${(LV[c.level] || LV.good)[0]}</span></td><td>${(c.answers || []).filter((a) => !a.ok).length} ข้อ</td><td>${esc(c.by_name || '')}</td><td><button type="button" class="btn ghost" data-nt-chk="${i}">${icon('eye')} ดู</button></td></tr>`).join('')}</tbody></table></div></div></div>` : boxed(UI.empty('ยังไม่มีผลตรวจของร้านนี้', 'clipboard-check'));
    const reps = (d.reports || []).length ? `<div class="card"><div class="card-body"><h3>เรื่องที่นักเรียนแจ้ง</h3>${(d.reports || []).map(repCard).join('')}</div></div>` : '';
    setPage(s.name || 'ประวัติร้าน', head + chart + oft + hist + reps);
    $$('[data-nt-chk]').forEach((btn) => btn.addEventListener('click', () => {
      const c = checks[Number(btn.dataset.ntChk)], bad = (c.answers || []).filter((a) => !a.ok);
      const dl = UI.dialog({ title: `ผลตรวจ ${UI.fmtDate(c.at, true)} · ${c.score}%`, footer: '<button type="button" class="btn ghost" data-close>ปิด</button>',
        body: `${bad.length ? `<ol class="nt-bad">${bad.map((a) => `<li><b>${esc(txt.get(a.item) || 'เกณฑ์ที่ปิดใช้แล้ว')}</b>${a.note ? `<p>${esc(a.note)}</p>` : ''}${a.photo ? UI.picImg(BUCKET, a.photo, 'alt="รูปจุดที่ไม่ผ่าน" class="nt-bad-img" loading="lazy"') : ''}</li>`).join('')}</ol>` : '<p>ผ่านทุกข้อ</p>'}
          ${c.note ? `<p class="muted">หมายเหตุ: ${esc(c.note)}</p>` : ''}<p class="muted small">ผู้ตรวจ ${esc(c.by_name || '')}</p>` });
      UI.hydratePhotos(dl.form);
    }));
    bindRep(() => shopPage(id));
  }

  /* ---- เรื่องที่นักเรียนแจ้ง ---- */
  const RK = { foreign: 'สิ่งแปลกปลอมในอาหาร', dish: 'ภาชนะไม่สะอาด', dress: 'ผู้ขายแต่งกายไม่ถูกสุขลักษณะ', spoiled: 'อาหารเสียหรือมีกลิ่น', dirty: 'ร้านหรือพื้นที่สกปรก', other: 'อื่น ๆ' };
  const RS = { new: ['ใหม่', 'b-danger'], checking: ['กำลังตรวจสอบ', 'b-warning'], done: ['เสร็จแล้ว', 'b-success'] };
  let reps = null;   // one nt_reports_list per visit; an answer updates the row in place
  const repById = new Map();
  function repCard(r) {
    repById.set(r.id, r);
    const who = r.reporter ? `${esc(r.reporter.name)} · ม.${esc(r.reporter.grade)}/${esc(r.reporter.room)}` : 'ไม่ระบุชื่อ';
    return `<article class="nt-rep card"><div class="nt-rep-h"><span><b>${esc(r.shop || '')}</b> · ${esc(RK[r.kind] || r.kind)}</span><span class="badge ${(RS[r.status] || RS.new)[1]}">${(RS[r.status] || RS.new)[0]}</span></div>
      <p class="muted small">${icon('user', 'i16')} ${who} · ${esc(UI.fmtDate(r.created_at, true))}</p>
      ${r.detail ? `<p class="nt-rep-d">${esc(r.detail)}</p>` : ''}${r.photo ? `<button type="button" class="nt-rep-pic" data-nt-pic="${esc(r.photo)}" aria-label="ดูรูปที่นักเรียนส่ง">${UI.picImg(BUCKET, r.photo, 'alt="" loading="lazy"')}</button>` : ''}
      ${r.answer ? `<div class="nt-rep-a">${icon('message-circle', 'i16')} <span>${esc(r.answer)}<small class="muted"> — ${esc(r.answer_name || '')}${r.answer_at ? ' · ' + esc(UI.fmtDate(r.answer_at, true)) : ''}</small></span></div>` : ''}
      ${r.status !== 'done' ? `<div class="nt-rep-f"><button type="button" class="btn primary" data-nt-ans="${esc(r.id)}">${icon('reply')} ตอบ / เปลี่ยนสถานะ</button></div>` : ''}</article>`;
  }
  function bindRep(after) {
    $$('[data-nt-pic]').forEach((b2) => b2.addEventListener('click', () => { const d = UI.dialog({ title: 'รูปที่นักเรียนส่ง', footer: '<button type="button" class="btn ghost" data-close>ปิด</button>', body: `<div class="nt-big">${UI.picImg(BUCKET, b2.dataset.ntPic, 'alt="รูปที่นักเรียนส่ง"')}</div>` }); UI.hydratePhotos(d.form); }));
    $$('[data-nt-ans]').forEach((b2) => b2.addEventListener('click', () => {
      const r = repById.get(b2.dataset.ntAns); if (!r) return;
      UI.dialog({ title: 'ตอบเรื่องที่นักเรียนแจ้ง', submitLabel: 'บันทึก',
        body: `<p><b>${esc(r.shop || '')}</b> · ${esc(RK[r.kind] || r.kind)}</p>${r.detail ? `<p class="muted">${esc(r.detail)}</p>` : ''}
          <fieldset class="nt-rad"><legend class="label">สถานะ</legend>${[['checking', 'กำลังตรวจสอบ'], ['done', 'เสร็จแล้ว (ปิดเรื่อง)']].map(([k, l]) => `<label><input type="radio" name="status" value="${k}" ${(r.status === 'checking' ? 'done' : 'checking') === k ? 'checked' : ''} required> ${l}</label>`).join('')}</fieldset>
          <label class="field"><span class="label">ข้อความถึงนักเรียน (ไม่บังคับ)</span><textarea class="textarea" name="answer" maxlength="1000" rows="3">${esc(r.answer || '')}</textarea></label>
          <p class="muted small">นักเรียนผู้แจ้งจะได้รับแจ้งเตือน</p>`,
        onSubmit: async (v) => {
          const row = await rpc('nt_report_answer', { p_id: r.id, p_status: v.status, p_answer: (v.answer || '').trim() });
          if (reps) reps = reps.map((x) => (x.id === r.id ? row : x));
          Store.loadNtMe().then(() => window.TK.nav && window.TK.nav(), () => null);
          after();
        } });
    }));
  }
  async function reports(q) {
    const tab = RS[q.get('tab')] ? q.get('tab') : 'new';
    if (!reps) { setPage(PAGES.reports, boxed(`<p class="muted">กำลังโหลด…</p>`)); try { reps = await rpc('nt_reports_list', { p_status: null }) || []; } catch (e) { return setPage(PAGES.reports, boxed(`<p class="notice warn">${esc(e.message)}</p>`)); } }
    const list = reps.filter((r) => r.status === tab);
    const tabs = `<div class="tabs">${Object.keys(RS).map((k) => `<button type="button" class="tab ${k === tab ? 'active' : ''}" data-href="#/nt/reports${k === 'new' ? '' : '?tab=' + k}">${RS[k][0]} (${reps.filter((r) => r.status === k).length})</button>`).join('')}</div>`;
    setPage(PAGES.reports, tabs + (list.length ? `<div class="nt-reps">${list.map(repCard).join('')}</div>` : boxed(UI.empty('ไม่มีเรื่องในสถานะนี้', 'inbox'))) + (reps.length >= 300 ? '<p class="muted small">แสดง 300 เรื่องล่าสุด</p>' : ''));
    bindRep(() => reports(q));
  }

  /* ---- รายงาน (summary only when the form is sent: a range can be 400 days) ---- */
  const today = () => new Date(Date.now() + 7 * 3600e3).toISOString().slice(0, 10);
  async function report(q) {
    const t = today(), from = isDay(q.get('from')) ? q.get('from') : t.slice(0, 8) + '01', to = isDay(q.get('to')) ? q.get('to') : t, run = isDay(q.get('from'));
    const wk = (Store.ntMe && Store.ntMe.week) || t;
    const form = `<form class="card nt-rf" id="nt-rf"><div class="card-body"><label class="field"><span class="label">ตั้งแต่</span><input class="input" type="date" name="from" value="${esc(from)}" required></label>
      <label class="field"><span class="label">ถึง</span><input class="input" type="date" name="to" value="${esc(to)}" required></label>
      <div class="nt-rf-q"><button type="button" class="btn ghost" data-nt-rng="${esc(wk)}|${esc(t)}">สัปดาห์นี้</button><button type="button" class="btn ghost" data-nt-rng="${esc(t.slice(0, 8))}01|${esc(t)}">เดือนนี้</button></div>
      <button type="submit" class="btn primary">${icon('file-text')} ดูรายงาน</button></div></form>`;
    const draw = (html) => {
      setPage(PAGES.report, form + html);
      $('#nt-rf').addEventListener('submit', (e) => { e.preventDefault(); const v = Object.fromEntries(new FormData(e.target)); location.hash = `#/nt/report?from=${encodeURIComponent(v.from)}&to=${encodeURIComponent(v.to)}`; if (run && v.from === from && v.to === to) report(q); });
      $$('[data-nt-rng]').forEach((b2) => b2.addEventListener('click', () => { const [a, z] = b2.dataset.ntRng.split('|'); $('#nt-rf [name=from]').value = a; $('#nt-rf [name=to]').value = z; }));
    };
    if (!run) return draw(boxed(`<p class="muted">${icon('info', 'i16')} เลือกช่วงวันที่ แล้วกด ดูรายงาน</p>`));
    if (to < from) return draw(boxed('<p class="notice warn">วันที่สิ้นสุดต้องไม่ก่อนวันเริ่ม</p>'));
    draw(boxed('<p class="muted">กำลังโหลด…</p>'));
    let d; try { d = await rpc('nt_summary', { p_from: from, p_to: to }); } catch (e) { return draw(boxed(`<p class="notice warn">${esc(e.message)}</p>`)); }
    const label = `${thDay(from)} – ${thDay(to)}`, body = summaryHtml(d);
    draw(`<div class="card"><div class="card-body"><div class="nt-sh"><h3>ผลการตรวจ ${esc(label)}</h3><button type="button" class="btn primary" id="nt-print">${icon('printer')} พิมพ์ / PDF</button></div>${body}</div></div>`);
    $('#nt-print').addEventListener('click', () => doPrint(`<div class="nt-print"><h1>รายงานผลการตรวจสุขาภิบาลร้านอาหาร</h1><p class="nt-p-sub">งานโภชนาการและอนามัย · ${esc(label)}</p>${body}
      <div class="nt-sign"><div>ลงชื่อ ............................................<br>หัวหน้างานโภชนาการและอนามัย</div><div>ลงชื่อ ............................................<br>รองผู้อำนวยการ</div></div></div>`, 'รายงานโภชนาการ ' + from + '_' + to));
  }
  function summaryHtml(d) {
    const shops = d.shops || [], items = (d.items || []).slice(0, 10), rp = d.reports || {}, byK = rp.by_kind || {}, byS = rp.by_status || {};
    const tot = Object.values(byK).reduce((a, n) => a + Number(n), 0);
    return `<h4>ตารางที่ 1 ผลตรวจรายร้าน</h4><div class="tbl-wrap"><table class="tbl nt-rtab" data-no-page><thead><tr><th>ร้าน</th><th>ประเภท</th><th>ครั้งที่ตรวจ (สัปดาห์)</th><th>คะแนนเฉลี่ย</th><th>ต้องปรับปรุง</th><th>นักเรียนแจ้ง</th></tr></thead><tbody>
      ${shops.map((s) => `<tr><td>${esc(s.name)}</td><td>${esc(KIND[s.kind] || '')}</td><td>${esc(s.checks)}</td><td>${s.avg == null ? '–' : esc(s.avg)}</td><td>${esc(s.improve)}</td><td>${esc(s.reports)}</td></tr>`).join('')}</tbody></table></div>
      <h4>ตารางที่ 2 ข้อที่ไม่ผ่านบ่อย</h4>${items.length ? `<div class="tbl-wrap"><table class="tbl" data-no-page><thead><tr><th>เกณฑ์</th><th>หมวด</th><th>ไม่ผ่าน (ครั้ง)</th></tr></thead><tbody>${items.map((i) => `<tr><td>${esc(i.text)}</td><td>${esc(GRP[i.grp] || i.grp)}</td><td>${esc(i.fails)}</td></tr>`).join('')}</tbody></table></div>` : '<p class="muted">ไม่มีข้อที่ไม่ผ่านในช่วงนี้</p>'}
      <h4>ตารางที่ 3 เรื่องที่นักเรียนแจ้ง (${tot} เรื่อง)</h4>${tot ? `<div class="tbl-wrap"><table class="tbl" data-no-page><thead><tr><th>ประเภท</th><th>จำนวน</th></tr></thead><tbody>${Object.keys(RK).filter((k) => byK[k]).map((k) => `<tr><td>${esc(RK[k])}</td><td>${esc(byK[k])}</td></tr>`).join('')}</tbody></table></div>
        <p class="muted small">สถานะ: ${Object.keys(RS).map((k) => `${RS[k][0]} ${esc(byS[k] || 0)}`).join(' · ')}</p>` : '<p class="muted">ไม่มีเรื่องที่นักเรียนแจ้งในช่วงนี้</p>'}`;
  }
  async function doPrint(html, name) {   // same print path as 5ส. (#print-sheet + body.printing-sheet)
    const sheet = $('#print-sheet'), title = document.title; sheet.innerHTML = html;
    document.title = name; document.body.classList.add('printing-sheet');
    const done = () => { document.body.classList.remove('printing-sheet'); sheet.innerHTML = ''; document.title = title; window.removeEventListener('afterprint', done); };
    window.addEventListener('afterprint', done); window.print();
  }

  /* ---- ตั้งค่า (หัวหน้างาน / ผู้ดูแล; the database checks nt_head) ---- */
  let qrP = null;
  function loadQr() {   // same file + SRI as js/sec.js (already allowed by the CSP)
    if (window.qrcode) return Promise.resolve();
    return qrP || (qrP = new Promise((ok, no) => { const s = document.createElement('script'); s.src = 'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.min.js'; s.integrity = 'sha384-lQXOAyZwHXE55JFyrOMB7nY2Wv+m5ZWNtJcHrd1rceRQXAYNLak8ukN5TjBTcIwz'; s.crossOrigin = 'anonymous'; s.onload = ok; s.onerror = () => { qrP = null; no(new Error('โหลดตัวสร้าง QR ไม่สำเร็จ')); }; document.head.appendChild(s); }));
  }
  async function settings(q) {
    const me = Store.ntMe || {};
    if (!me.head) return setPage(PAGES.settings, boxed(UI.empty('เฉพาะหัวหน้างานโภชนาการและอนามัย', 'lock')));
    const tab = ['items', 'team'].includes(q.get('tab')) ? q.get('tab') : 'shops';
    setPage(PAGES.settings, boxed('<p class="muted">กำลังโหลด…</p>'));
    let d; try { d = await rpc('nt_settings'); } catch (e) { return setPage(PAGES.settings, boxed(`<p class="notice warn">${esc(e.message)}</p>`)); }
    const again = () => { boards.clear(); settings(q); };
    const tabs = `<div class="tabs">${[['shops', 'ร้าน'], ['items', 'เกณฑ์ตรวจ'], ['team', 'ทีมงาน']].map(([k, l]) => `<button type="button" class="tab ${k === tab ? 'active' : ''}" data-href="#/nt/settings${k === 'shops' ? '' : '?tab=' + k}">${l}</button>`).join('')}</div>`;
    const onOff = (x) => `<span class="badge ${x.active ? 'b-success' : 'b-neutral'}">${x.active ? 'ใช้งาน' : 'ปิดใช้'}</span>`;
    let html = '';
    if (tab === 'shops') {
      html = `<div class="card"><div class="card-body"><div class="nt-sh"><span class="muted">${(d.shops || []).filter((s) => s.active).length} ร้านที่ใช้งาน</span><span class="nt-acts"><button type="button" class="btn ghost" id="nt-qr">${icon('qr-code')} พิมพ์ QR ติดร้าน</button><button type="button" class="btn primary" data-nt-shop="">${icon('plus')} เพิ่มร้าน</button></span></div>
        <div class="tbl-wrap"><table class="tbl"><thead><tr><th>ลำดับ</th><th>ร้าน</th><th>ประเภท</th><th>ที่ตั้ง</th><th>สถานะ</th><th></th></tr></thead><tbody>
        ${(d.shops || []).map((s) => `<tr><td>${esc(s.sort)}</td><td><a href="#/nt/shop/${encodeURIComponent(s.id)}">${esc(s.name)}</a></td><td>${esc(KIND[s.kind] || '')}</td><td>${esc(s.zone || '')}</td><td>${onOff(s)}</td><td><span class="row-acts"><button type="button" class="icon-btn" data-nt-shop="${esc(s.id)}" aria-label="แก้ไข ${esc(s.name)}">${icon('pencil')}</button><button type="button" class="icon-btn" data-nt-shop-on="${esc(s.id)}" aria-label="${s.active ? 'ปิดใช้' : 'เปิดใช้'} ${esc(s.name)}">${icon(s.active ? 'eye-off' : 'eye')}</button></span></td></tr>`).join('')}</tbody></table></div></div></div>`;
    } else if (tab === 'items') {
      html = `<div class="card"><div class="card-body"><div class="nt-sh"><span class="muted">${(d.items || []).filter((i) => i.active).length} ข้อที่ใช้งาน · คะแนน = ข้อที่ผ่าน ÷ ข้อทั้งหมด</span><button type="button" class="btn primary" data-nt-item-e="">${icon('plus')} เพิ่มเกณฑ์</button></div>
        <div class="tbl-wrap"><table class="tbl"><thead><tr><th>หมวด</th><th>ลำดับ</th><th>เกณฑ์</th><th>สถานะ</th><th></th></tr></thead><tbody>
        ${(d.items || []).map((i) => `<tr><td>${esc(GRP[i.grp] || i.grp)}</td><td>${esc(i.sort)}</td><td>${esc(i.text)}</td><td>${onOff(i)}</td><td><span class="row-acts"><button type="button" class="icon-btn" data-nt-item-e="${esc(i.id)}" aria-label="แก้ไขเกณฑ์">${icon('pencil')}</button><button type="button" class="icon-btn" data-nt-item-on="${esc(i.id)}" aria-label="${i.active ? 'ปิดใช้' : 'เปิดใช้'}เกณฑ์">${icon(i.active ? 'eye-off' : 'eye')}</button></span></td></tr>`).join('')}</tbody></table></div></div></div>`;
    } else {
      html = `<div class="card"><div class="card-body"><div class="nt-sh"><span class="muted">หัวหน้างานเพิ่มผู้ตรวจได้ · ตั้งหัวหน้างานได้เฉพาะผู้ดูแลระบบ</span><button type="button" class="btn primary" id="nt-team-add">${icon('user-plus')} เพิ่มทีมงาน</button></div>
        ${(d.team || []).length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>ชื่อ</th><th>บทบาท</th><th></th></tr></thead><tbody>${(d.team || []).map((t) => `<tr><td>${esc(t.name)}</td><td>${t.role === 'head' ? 'หัวหน้างาน' : 'ผู้ตรวจ'}</td><td>${t.role !== 'head' || me.admin ? `<button type="button" class="icon-btn" data-nt-team-del="${esc(t.user_id)}" aria-label="นำ ${esc(t.name)} ออกจากทีม">${icon('user-minus')}</button>` : ''}</td></tr>`).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีทีมงาน · ตอนนี้ผู้ดูแลระบบทำหน้าที่แทน', 'users')}</div></div>`;
    }
    const C = d.config, SW = [['students_report', 'เปิดให้นักเรียนแจ้งปัญหาร้านอาหาร', 'ปิดแล้วนักเรียนไม่เห็นปุ่ม "แจ้งปัญหาร้านอาหาร" (เรื่องที่แจ้งไว้แล้วยังอยู่)', 'message-square-warning'], ['teachers_view', 'ให้ครูทั่วไปดูภาพรวมร้านอาหาร', 'ครูทุกคนเห็นคะแนน ระดับ และข้อที่ไม่ผ่านของแต่ละร้าน (ไม่เห็นชื่อผู้ตรวจ เรื่องที่นักเรียนแจ้ง และรูป)', 'eye']];
    const sws = C ? `<div class="card"><div class="card-body tk-sws">${SW.map(([k, l, h, ic]) => `<div class="tk-sw"><span class="tk-sw-ic">${icon(ic)}</span><div class="grow"><b>${l}</b><small>${h}</small></div><label class="switch"><input type="checkbox" data-nt-sw="${k}" ${C[k] ? 'checked' : ''} aria-label="${l}"><span></span></label></div>`).join('')}
      <p class="muted small">ทีมงาน (หัวหน้างาน / ผู้ตรวจ) ตรวจร้าน ดูเรื่องที่นักเรียนแจ้ง และรายงานได้ตามเดิม · เปิด / ปิดงานโภชนาการทั้งระบบอยู่ที่หน้า "จัดการระบบ"${C.by_name ? ` · แก้ล่าสุดโดย ${esc(C.by_name)}` : ''}</p></div></div>` : '';
    setPage(PAGES.settings, sws + tabs + html);
    $$('[data-nt-sw]').forEach((c) => c.addEventListener('change', async () => { c.disabled = true; try { await rpc('nt_config_save', { p: { [c.dataset.ntSw]: c.checked } }); UI.toast('บันทึกแล้ว', 'success'); Store.loadNtMe().catch(() => null); } catch (e) { UI.toast(e.message, 'error'); } again(); }));
    const shopOf = (id) => (d.shops || []).find((s) => s.id === id), itemOf = (id) => (d.items || []).find((i) => i.id === id);
    $$('[data-nt-shop]').forEach((b2) => b2.addEventListener('click', () => {
      const s = shopOf(b2.dataset.ntShop) || { kind: 'food', sort: (d.shops || []).length + 1 };
      UI.dialog({ title: s.id ? 'แก้ไขร้าน' : 'เพิ่มร้าน', body: `<label class="field"><span class="label">ชื่อร้าน <span class="req">*</span></span><input class="input" name="name" maxlength="80" required value="${esc(s.name || '')}"></label>
        <label class="field"><span class="label">ประเภท</span><select class="select" name="kind">${Object.keys(KIND).map((k) => `<option value="${k}" ${s.kind === k ? 'selected' : ''}>${KIND[k]}</option>`).join('')}</select></label>
        <label class="field"><span class="label">ที่ตั้ง (ไม่บังคับ)</span><input class="input" name="zone" maxlength="80" value="${esc(s.zone || '')}" placeholder="เช่น โรงอาหาร 1"></label>
        <label class="field"><span class="label">ลำดับการแสดง</span><input class="input" type="number" name="sort" min="0" max="999" value="${esc(s.sort ?? 0)}"></label>`,
        onSubmit: async (v) => { await rpc('nt_shop_save', { p: { id: s.id || null, name: v.name.trim(), kind: v.kind, zone: v.zone.trim(), sort: Number(v.sort) || 0 } }); again(); } });
    }));
    $$('[data-nt-shop-on]').forEach((b2) => b2.addEventListener('click', async () => {
      const s = shopOf(b2.dataset.ntShopOn);
      if (!(await UI.confirm(s.active ? `ปิดใช้ร้าน "${s.name}"? ร้านจะไม่ขึ้นในหน้าตรวจและหน้านักเรียน ประวัติยังอยู่` : `เปิดใช้ร้าน "${s.name}" อีกครั้ง?`, { title: s.active ? 'ปิดใช้ร้าน' : 'เปิดใช้ร้าน', tone: s.active ? 'warn' : 'info' }))) return;
      try { await rpc('nt_shop_save', { p: { id: s.id, name: s.name, kind: s.kind, zone: s.zone || '', sort: s.sort, active: !s.active } }); UI.toast('บันทึกแล้ว', 'success'); again(); } catch (e) { UI.toast(e.message, 'error'); }
    }));
    $$('[data-nt-item-e]').forEach((b2) => b2.addEventListener('click', () => {
      const i = itemOf(b2.dataset.ntItemE) || { grp: 1, sort: 99 };
      UI.dialog({ title: i.id ? 'แก้ไขเกณฑ์' : 'เพิ่มเกณฑ์', body: `<label class="field"><span class="label">หมวด</span><select class="select" name="grp">${Object.keys(GRP).map((k) => `<option value="${k}" ${String(i.grp) === k ? 'selected' : ''}>${GRP[k]}</option>`).join('')}</select></label>
        <label class="field"><span class="label">เกณฑ์ <span class="req">*</span></span><textarea class="textarea" name="text" maxlength="200" rows="2" required>${esc(i.text || '')}</textarea></label>
        <label class="field"><span class="label">ลำดับในหมวด</span><input class="input" type="number" name="sort" min="0" max="999" value="${esc(i.sort)}"></label>
        ${i.id ? '<p class="muted small">แก้ข้อความแล้ว ผลตรวจเก่าจะแสดงข้อความใหม่</p>' : ''}`,
        onSubmit: async (v) => { await rpc('nt_item_save', { p: { id: i.id || null, grp: Number(v.grp), text: v.text.trim(), sort: Number(v.sort) || 0 } }); again(); } });
    }));
    $$('[data-nt-item-on]').forEach((b2) => b2.addEventListener('click', async () => {
      const i = itemOf(b2.dataset.ntItemOn);
      if (!(await UI.confirm(i.active ? 'ปิดใช้เกณฑ์นี้? การตรวจครั้งต่อไปจะไม่มีข้อนี้' : 'เปิดใช้เกณฑ์นี้อีกครั้ง?', { title: 'เกณฑ์ตรวจ', tone: i.active ? 'warn' : 'info' }))) return;
      try { await rpc('nt_item_save', { p: { id: i.id, grp: i.grp, text: i.text, sort: i.sort, active: !i.active } }); UI.toast('บันทึกแล้ว', 'success'); again(); } catch (e) { UI.toast(e.message, 'error'); }
    }));
    $$('[data-nt-team-del]').forEach((b2) => b2.addEventListener('click', async () => {
      const t = (d.team || []).find((x) => x.user_id === b2.dataset.ntTeamDel);
      if (!(await UI.confirm(`นำ "${t.name}" ออกจากทีมงานโภชนาการ?`, { title: 'ทีมงาน', tone: 'warn' }))) return;
      try { await rpc('nt_team_set', { p_user: t.user_id, p_role: null }); UI.toast('บันทึกแล้ว', 'success'); again(); } catch (e) { UI.toast(e.message, 'error'); }
    }));
    const add = $('#nt-team-add');
    if (add) add.addEventListener('click', async () => {
      let people; try { people = await rpc('repair_staff_list') || []; } catch (e) { return UI.toast(e.message, 'error'); }
      const inTeam = new Set((d.team || []).map((t) => t.user_id));
      const dl = UI.dialog({ title: 'เพิ่มทีมงาน', body: `<label class="field"><span class="label">ค้นหาชื่อ</span><input class="input" id="nt-tq" placeholder="พิมพ์ชื่อครู"></label>
        <label class="field"><span class="label">ครู / บุคลากร <span class="req">*</span></span><select class="select" name="user" required size="6">${people.filter((p) => !inTeam.has(p.id)).map((p) => `<option value="${esc(p.id)}">${esc(p.name || p.email)}</option>`).join('')}</select></label>
        <label class="field"><span class="label">บทบาท</span><select class="select" name="role"><option value="inspector">ผู้ตรวจร้าน</option>${me.admin ? '<option value="head">หัวหน้างาน</option>' : ''}</select></label>`,
        onSubmit: async (v) => { await rpc('nt_team_set', { p_user: v.user, p_role: v.role }); again(); } });
      $('#nt-tq', dl.form).addEventListener('input', (e) => { const k = e.target.value.trim(); $$('[name=user] option', dl.form).forEach((o) => { o.hidden = !!k && !o.textContent.includes(k); }); });
    });
    const qr = $('#nt-qr');
    if (qr) qr.addEventListener('click', async () => {
      const act = (d.shops || []).filter((s) => s.active); if (!act.length) return UI.toast('ยังไม่มีร้านที่ใช้งาน', 'error');
      qr.disabled = true;
      try {
        await loadQr();
        const base = location.href.split('#')[0];
        const cards = act.map((s) => { const url = `${base}#/nt/send?shop=${encodeURIComponent(s.id)}`, g = window.qrcode(0, 'M'); g.addData(url); g.make();
          return `<div class="nt-qr-c"><h2>${esc(s.name)}</h2><p>พบปัญหาความสะอาดของร้านนี้? สแกนเพื่อแจ้งงานโภชนาการและอนามัย</p>${g.createSvgTag({ cellSize: 5, margin: 2, scalable: true })}<small>${esc(url)}</small><p class="nt-qr-n">นักเรียนเข้าระบบด้วยรหัสนักเรียน · เลือก "ไม่ระบุชื่อ" ได้</p></div>`; }).join('');
        doPrint(`<div class="nt-qr-sheet">${cards}</div>`, 'QR ร้านอาหาร');
      } catch (e) { UI.toast(e.message, 'error'); }
      qr.disabled = false;
    });
  }

  /* ---- นักเรียน: แจ้งปัญหาร้านอาหาร (QR at each shop → #/nt/send?shop=<id>); students never see check results ---- */
  async function student(q) {
    const T = 'แจ้งปัญหาร้านอาหาร';
    setPage(T, boxed('<p class="muted">กำลังโหลด…</p>'));
    let shops, mine;   // one round: the shop names and my own reports together
    try { [shops, mine] = await Promise.all([rpc('nt_shops_public'), rpc('nt_my_reports')]); } catch (e) { return setPage(T, boxed(`<p class="notice warn">${esc(e.message)}</p>`)); }
    shops = shops || []; mine = mine || [];
    const pre = shops.some((s) => s.id === q.get('shop')) ? q.get('shop') : '';
    const form = `<form class="card nt-send" id="nt-send" novalidate><div class="card-body">
      <p class="muted small">${icon('shield-check', 'i16')} เรื่องที่แจ้งถึงครูงานโภชนาการและอนามัยเท่านั้น · ติ๊ก "ไม่ระบุชื่อ" แล้วครูจะไม่เห็นชื่อของคุณ</p>
      <label class="field"><span class="label">ร้าน <span class="req">*</span></span><select class="select" name="shop" required><option value="">— เลือกร้าน —</option>${shops.map((s) => `<option value="${esc(s.id)}" ${s.id === pre ? 'selected' : ''}>${esc(s.name)}</option>`).join('')}</select></label>
      <label class="field"><span class="label">ปัญหาที่พบ <span class="req">*</span></span><select class="select" name="kind" required><option value="">— เลือก —</option>${Object.keys(RK).map((k) => `<option value="${k}">${RK[k]}</option>`).join('')}</select></label>
      <label class="field"><span class="label">รายละเอียด <span class="muted" id="nt-dreq">(ไม่บังคับ)</span></span><textarea class="textarea" name="detail" maxlength="1000" rows="3" placeholder="เช่น เวลาที่ซื้อ เมนู สิ่งที่พบ"></textarea></label>
      <label class="nt-ph nt-ph-s"><span class="nt-ph-v">${icon('camera')}</span><span><b>แนบรูป (ไม่บังคับ)</b><small class="muted">ถ่ายเฉพาะอาหารหรือจุดที่พบ ไม่ให้ติดหน้าคน</small></span><input type="file" accept="image/*" capture="environment"></label>
      <label class="nt-anon"><input type="checkbox" name="anonymous"> <span><b>ไม่ระบุชื่อ</b><small class="muted">ครูจะไม่เห็นชื่อและชั้นของคุณ</small></span></label>
      <button type="submit" class="btn primary nt-send-b">${icon('send')} ส่งเรื่อง</button></div></form>`;
    const list = `<div class="card"><div class="card-body"><h3>เรื่องที่ฉันแจ้ง</h3>${mine.length ? mine.map((r) => `<article class="nt-mine"><div class="nt-rep-h"><span><b>${esc(r.shop || '')}</b> · ${esc(RK[r.kind] || r.kind)}</span><span class="badge ${(RS[r.status] || RS.new)[1]}">${r.status === 'new' ? 'ส่งแล้ว' : (RS[r.status] || RS.new)[0]}</span></div>
        <p class="muted small">${esc(UI.fmtDate(r.created_at, true))}${r.anonymous ? ' · ไม่ระบุชื่อ' : ''}</p>${r.detail ? `<p class="nt-rep-d">${esc(r.detail)}</p>` : ''}
        ${r.answer ? `<div class="nt-rep-a">${icon('message-circle', 'i16')} <span>${esc(r.answer)}</span></div>` : ''}</article>`).join('') : '<p class="muted">ยังไม่เคยแจ้ง</p>'}</div></div>`;
    setPage(T, (shops.length ? form : boxed(UI.empty('ยังไม่มีร้านในระบบ', 'store'))) + list);
    const f = $('#nt-send'); if (!f) return;
    let blob = null;
    f.kind.addEventListener('change', () => { $('#nt-dreq').textContent = f.kind.value === 'other' ? '*' : '(ไม่บังคับ)'; });
    const inp = $('input[type=file]', f);
    inp.addEventListener('change', async () => {
      const file = inp.files[0]; if (!file) return;
      try { blob = await UI.shrinkImage(file, 1280, 0.8); const im = new Image(); im.alt = 'รูปที่แนบ'; im.onload = () => URL.revokeObjectURL(im.src); im.src = URL.createObjectURL(blob); $('.nt-ph-v', f).replaceChildren(im); }
      catch (e) { UI.toast('เปิดรูปนี้ไม่ได้ กรุณาถ่ายใหม่', 'error'); }
      inp.value = '';
    });
    const id = crypto.randomUUID();   // one id per form: a retry after a failed send reuses the uploaded photo
    let photo = null;
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      if (!f.shop.value || !f.kind.value) return UI.toast('เลือกร้านและปัญหาที่พบก่อน', 'error');
      if (f.kind.value === 'other' && !f.detail.value.trim()) return UI.toast('เลือก "อื่น ๆ" ต้องเขียนรายละเอียด', 'error');
      const b = $('button[type=submit]', f); b.disabled = true;
      try {
        if (blob && !photo) {
          const path = `${id}/p-${Date.now()}.jpg`;
          const { error } = await sb.storage.from(BUCKET).upload(path, blob, { contentType: 'image/jpeg', upsert: false });
          if (error) throw new Error('อัปโหลดรูปไม่สำเร็จ กรุณาลองใหม่');
          photo = path;
        }
        await rpc('nt_report_send', { p: { id, shop_id: f.shop.value, kind: f.kind.value, detail: f.detail.value.trim(), photo, anonymous: f.anonymous.checked } });
        UI.toast('ส่งเรื่องแล้ว ขอบคุณที่ช่วยดูแลความสะอาด', 'success');
        student(new URLSearchParams(f.shop.value ? 'shop=' + encodeURIComponent(f.shop.value) : ''));
      } catch (err) { UI.toast(err.message, 'error'); b.disabled = false; }
    });
  }

  let lastPage = '';
  function route(sub, q) {
    const page = String(sub || '').replace(/^\//, '').split(/[/?]/)[0];
    const me = Store.ntMe;
    q = q instanceof URLSearchParams ? q : new URLSearchParams(q || '');
    if (!me || !(me.staff || me.viewer)) return setPage(TITLE, boxed(UI.empty('เฉพาะทีมงานโภชนาการและอนามัย', 'lock')));
    if (!(page in PAGES)) { location.replace('#/nt'); return; }
    if (!me.staff && page !== '') { location.replace('#/nt'); return; }   // viewers: overview only (the database refuses the rest anyway)
    if (page === 'reports' && lastPage !== 'reports') reps = null;   // a fresh list each time the page is entered
    lastPage = page;
    if (page === '') return overview(q);
    if (page === 'check') return check(q);
    if (page === 'shop') return shopPage(decodeURIComponent(String(sub).replace(/^\//, '').split('/')[1] || ''));
    if (page === 'reports') return reports(q);
    if (page === 'report') return report(q);
    if (page === 'settings') return settings(q);
    setPage(PAGES[page] || TITLE, boxed(`<p class="muted">${icon('construction', 'i16')} ${esc(PAGES[page])} · กำลังสร้าง</p>`));
  }
  // an nt-* notice: the board may have changed; redraw only the overview (never a check form being filled)
  function refresh() { boards.clear(); reps = null; if (/^#\/nt(\?|$)/.test(location.hash)) window.TK.render(); }

  window.Nutrition = { route, refresh, student };
})();
