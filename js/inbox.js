/* กล่องงานของฉัน (Unified Inbox), owner 29 Dec 2026. Design: docs/specs/2026-12-29-unified-inbox-design.md.
   One page for my repair / room / vehicle requests (with a step line) and everything waiting on me, with bulk approval:
   one signature, sent request by request through each module's own existing action (the database checks every one).
   Uses only the lists already loaded at sign-in; no SQL of its own. */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s), icon = (n, c) => UI.icon(n, c);
  const I = window.Inbox = {};
  const thD = (iso) => (iso ? new Date(iso).toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit' }) : '');
  const REP_AT = { draft: 0, pending_approval: 1, approved: 2, assigned: 3, in_progress: 3, waiting_procurement: 3, completed: 5 };
  const BACK = ['needs_revision', 'info_requested', 'rejected'];

  // the modules this person uses; each knows its rows, steps, what waits on me and how to approve one request
  function mods() {
    const S = T().Store, R = T().rep, hid = T().hid, out = [];
    if (!hid('repair') && R) out.push({ k: 'repair', ic: 'wrench', name: 'แจ้งซ่อม', list: S.list || [], href: (x) => '#/r/' + x.id,
      title: (x) => x.item || '', sub: (x) => 'แจ้งเมื่อ ' + thD(x.created_at), badge: (x) => R.badge(x.status),
      steps: ['ส่งคำร้อง', 'อนุมัติ', 'มอบหมายช่าง', 'ซ่อม', 'เสร็จ'], at: (x) => REP_AT[x.status],
      waitList: () => (S.list || []).filter(R.waitsOnMe), canBulk: R.canApprove, sign: true,
      up: (x, blob) => S.upload(x.id, 'sign-ok', blob),
      run: (x, sign, sha, note) => S.act(x.id, 'approve', { note, sign, sha256: sha, assign_to: '' }) });
    if (window.Svc && Svc.loaded && Svc.inbox && !hid('svc')) out.push({ k: 'svc', ic: 'calendar-check', name: 'ห้องประชุม', list: Svc.list || [], href: (b) => '#/svc/r/' + b.id,
      title: (b) => b.title || '', sub: (b) => 'ใช้ห้อง ' + Svc.whenOf(b) + ' · ' + Svc.inbox.where(b), badge: (b) => Svc.badgeOf(b),
      steps: Svc.inbox.steps, at: Svc.inbox.at, waitList: () => Svc.waiting(), canBulk: Svc.inbox.canBulk, sign: false,
      run: (b) => Svc.inbox.approve(b) });
    if (window.Veh && Veh.loaded && Veh.inbox && !hid('veh')) out.push({ k: 'veh', ic: 'car-front', name: 'ขอใช้รถ', list: Veh.list || [], href: (x) => '#/veh/r/' + x.id,
      title: (x) => x.destination || '', sub: (x) => 'ใช้รถ ' + Veh.whenOf(x), badge: (x) => Veh.badgeOf(x),
      steps: Veh.inbox.steps, at: Veh.inbox.at, waitList: () => Veh.waiting(), canBulk: Veh.inbox.canBulk, sign: true,
      up: (x, blob) => Veh.inbox.upload(x, blob), run: (x, sign, sha, note) => Veh.inbox.act(x, sign, note) });
    return out;
  }
  I.waitCount = () => { try { return mods().reduce((n, m) => n + m.waitList().length, 0); } catch (e) { return 0; } };

  const stepLine = (m, x) => {
    const at = m.at(x), stop = at === undefined;
    return `<ol class="ib-steps${stop ? ' stop' : ''}" aria-label="ขั้นตอน">${m.steps.map((s, i) => `<li class="${stop ? '' : i < at ? 'done' : i === at ? 'now' : ''}">${esc(s)}</li>`).join('')}</ol>`;
  };
  const head = (m, x) => `<div class="ib-top"><span class="hm-mod">${icon(m.ic, 'i16')}${esc(m.name)}</span><b>${esc(x.doc_no || 'ร่าง')} · ${esc(m.title(x))}</b>${m.badge(x)}</div>
    <small class="muted">${esc(m.sub(x))}</small>`;
  const isOpen = (m, x) => { const a = m.at(x); return a !== undefined && a < m.steps.length; };

  const picked = new Set();
  I.page = (q) => {
    const tab = q.get('t') === 'wait' ? 'wait' : 'mine', s = q.get('s') || '', f = ['open', 'back', 'all'].includes(q.get('f')) ? q.get('f') : 'open';
    const M = mods(), me = T().me();
    const link = (p) => { const u = new URLSearchParams({ t: tab, s, f, ...p }); [...u.keys()].forEach((k) => { if (!u.get(k)) u.delete(k); }); return '#/inbox?' + u; };
    const mine = [], wait = [];
    M.forEach((m) => {
      m.list.filter((x) => x.requester_id === me).forEach((x) => mine.push({ m, x }));
      m.waitList().forEach((x) => wait.push({ m, x }));
    });
    const at = (r) => String(r.x.updated_at || r.x.created_at || '');
    mine.sort((a, b) => at(b).localeCompare(at(a)));
    wait.sort((a, b) => String(a.x.created_at || '').localeCompare(String(b.x.created_at || '')));   // oldest first: waited longest
    const keyOf = (r) => r.m.k + ':' + r.x.id;
    const bulk = wait.filter((r) => r.m.canBulk(r.x));
    [...picked].forEach((k) => { if (!bulk.some((r) => keyOf(r) === k)) picked.delete(k); });

    const tabs = `<div class="tabs"><button type="button" class="tab ${tab === 'mine' ? 'active' : ''}" data-href="#/inbox?t=mine">${icon('list-checks', 'i16')}คำขอของฉัน (${mine.filter((r) => isOpen(r.m, r.x)).length})</button>
      <button type="button" class="tab ${tab === 'wait' ? 'active' : ''}" data-href="#/inbox?t=wait">${icon('stamp', 'i16')}รอฉันอนุมัติ / ดำเนินการ (${wait.length})</button></div>`;
    const src = tab === 'mine' ? mine : wait;
    const modChips = M.length > 1 ? `<div class="chips ib-chips">${[['', 'ทุกเรื่อง'], ...M.map((m) => [m.k, m.name])].map(([k, l]) => `<a class="chip${s === k ? ' on' : ''}" href="${link({ s: k })}">${esc(l)} (${src.filter((r) => !k || r.m.k === k).length})</a>`).join('')}</div>` : '';
    let body;
    if (tab === 'mine') {
      const pass = (r) => (f === 'open' ? isOpen(r.m, r.x) : f === 'back' ? BACK.includes(r.x.status) : true);
      const L = mine.filter((r) => (!s || r.m.k === s)).filter(pass), MAX = 100;
      const fChips = `<div class="chips ib-chips">${[['open', 'ยังไม่เสร็จ'], ['back', 'ส่งกลับ / ไม่อนุมัติ'], ['all', 'ทั้งหมด']].map(([k, l]) => `<a class="chip${f === k ? ' on' : ''}" href="${link({ f: k })}">${esc(l)} (${mine.filter((r) => !s || r.m.k === s).filter((r) => (k === 'open' ? isOpen(r.m, r.x) : k === 'back' ? BACK.includes(r.x.status) : true)).length})</a>`).join('')}</div>`;
      body = `${modChips}${fChips}<div class="card"><div class="card-body ib-list">${L.length ? L.slice(0, MAX).map((r) => `<a class="ib-row" href="${esc(r.m.href(r.x))}">${head(r.m, r.x)}${stepLine(r.m, r.x)}</a>`).join('')
        + (L.length > MAX ? `<p class="muted small">แสดง ${MAX} รายการล่าสุดจาก ${L.length}</p>` : '') : UI.empty(f === 'open' ? 'ไม่มีคำขอที่ยังไม่เสร็จ' : 'ไม่มีรายการ', 'inbox')}
        <p class="muted small">คำขอห้องประชุมและรถแสดงเฉพาะช่วงล่าสุดและที่ยังไม่ปิดงาน</p></div></div>`;
    } else {
      const L = wait.filter((r) => !s || r.m.k === s), LB = L.filter((r) => r.m.canBulk(r.x));
      const bar = LB.length ? `<div class="ib-bar"><label class="ib-all"><input type="checkbox" id="ib-all" ${LB.every((r) => picked.has(keyOf(r))) ? 'checked' : ''}> เลือกทั้งหมดที่อนุมัติรวมได้ (${LB.length})</label>
        <button type="button" class="btn primary" id="ib-go" ${picked.size ? '' : 'disabled'}>${icon('stamp', 'i16')}อนุมัติที่เลือก (${picked.size})</button></div>` : '';
      body = `${modChips}<div class="card"><div class="card-body">${bar}<div class="ib-list">${L.length ? L.map((r) => { const b = r.m.canBulk(r.x), k = keyOf(r);
        return `<div class="ib-w"><span class="ib-ck">${b ? `<input type="checkbox" data-ib="${esc(k)}" ${picked.has(k) ? 'checked' : ''} aria-label="เลือก ${esc(r.x.doc_no || '')}">` : ''}</span>
          <a class="ib-wl" href="${esc(r.m.href(r.x))}">${head(r.m, r.x)}${stepLine(r.m, r.x)}</a></div>`; }).join('')
        : `<div class="hm-ok">${icon('circle-check')} ไม่มีงานที่รอคุณ</div>`}</div>
        ${L.length && LB.length < L.length ? '<p class="muted small">รายการที่ไม่มีช่องติ๊ก (เช่น มอบหมายช่าง จัดรถ ให้ความเห็นฝ่าย) กดเปิดเพื่อดำเนินการทีละรายการ</p>' : ''}</div></div>`;
    }
    T().setPage('กล่องงานของฉัน', tabs + body);
    if (tab !== 'wait') return;
    const c = document.getElementById('content');
    const sync = () => { const go = document.getElementById('ib-go'); if (go) { go.disabled = !picked.size; go.lastChild.textContent = `อนุมัติที่เลือก (${picked.size})`; } };
    c.querySelectorAll('[data-ib]').forEach((cb) => cb.addEventListener('change', () => { if (cb.checked) picked.add(cb.dataset.ib); else picked.delete(cb.dataset.ib); const all = document.getElementById('ib-all'); if (all) all.checked = [...c.querySelectorAll('[data-ib]')].every((x) => x.checked); sync(); }));
    const all = document.getElementById('ib-all');
    if (all) all.addEventListener('change', () => { c.querySelectorAll('[data-ib]').forEach((cb) => { cb.checked = all.checked; if (all.checked) picked.add(cb.dataset.ib); else picked.delete(cb.dataset.ib); }); sync(); });
    const go = document.getElementById('ib-go');
    if (go) go.addEventListener('click', () => bulkDialog(bulk.filter((r) => picked.has(keyOf(r)))));
  };

  async function reload() {
    const S = T().Store;
    await Promise.all([S.loadNew(), window.Svc && Svc.loaded ? Svc.loadList() : null, window.Veh && Veh.loaded ? (Veh.loadNew || Veh.loadList)() : null].map((p) => p && p.catch(() => null)));
  }

  function bulkDialog(chosen) {
    if (!chosen.length) return;
    const needSign = chosen.some((r) => r.m.sign);
    const d = UI.dialog({ title: `อนุมัติ ${chosen.length} รายการ`, size: 'lg', submitLabel: 'อนุมัติทั้งหมด',
      body: `<p class="muted">ตรวจรายการก่อนอนุมัติ · ระบบส่งทีละรายการ และตรวจสิทธิ์ของทุกรายการอีกครั้ง</p>
        <ol class="ib-sel">${chosen.map((r) => `<li><span class="hm-mod">${icon(r.m.ic, 'i16')}${esc(r.m.name)}</span> <b>${esc(r.x.doc_no || '')}</b> ${esc(r.m.title(r.x))}<br><small class="muted">${esc(r.m.sub(r.x))}</small></li>`).join('')}</ol>
        <div class="form-grid"><div class="field full"><label>ความเห็น (ไม่บังคับ ใช้กับทุกรายการ)</label><textarea class="input" name="note" rows="2" maxlength="1000"></textarea></div>
        ${needSign ? T().signField('ผู้อนุมัติ') + '<p class="field full muted small">ลายมือชื่อนี้แนบในเอกสารของทุกรายการที่ต้องลงนาม (แต่ละรายการเก็บสำเนาของตัวเอง)</p>' : ''}</div>
        <p class="ib-prog muted small" aria-live="polite"></p>`,
      onSubmit: async (v, form) => {
        if (pad && pad.empty()) throw new Error('ลงลายมือชื่อก่อนอนุมัติ');
        const blob = pad ? await pad.blob() : null, sha = blob ? await T().rep.sha256(blob) : '';
        const prog = form.querySelector('.ib-prog'), res = [], signs = new Map(), upFail = new Map();
        // 1) the signature files, 3 at a time (owner, 29 Dec 2026: speed-up approved); 2) the approvals one by one, so the result per request is clear
        const ups = chosen.filter((r) => r.m.up);
        let done = 0, next = 0;
        const worker = async () => { while (next < ups.length) { const r = ups[next++];
          try { signs.set(r, await r.m.up(r.x, blob)); } catch (e) { upFail.set(r, (e && e.message) || String(e)); }
          prog.textContent = `กำลังแนบลายมือชื่อ ${++done} / ${ups.length}`; } };
        await Promise.all([worker(), worker(), worker()]);
        for (let i = 0; i < chosen.length; i++) {
          const r = chosen[i];
          prog.textContent = `กำลังอนุมัติ ${i + 1} / ${chosen.length}`;
          if (upFail.has(r)) { res.push({ r, ok: false, msg: upFail.get(r) }); continue; }
          try { await r.m.run(r.x, signs.get(r), sha, v.note || ''); res.push({ r, ok: true }); } catch (e) { res.push({ r, ok: false, msg: (e && e.message) || String(e) }); }
        }
        prog.textContent = 'กำลังโหลดรายการใหม่…';
        await reload();
        res.filter((x) => x.ok).forEach((x) => picked.delete(x.r.m.k + ':' + x.r.x.id));
        d.close(); result(res); T().render();
        return false;   // the dialog is closed already; the result box tells what happened (no "done" toast for a partial run)
      } });
    const pad = needSign ? T().signPad(d.form) : null;
  }

  function result(res) {
    const ok = res.filter((x) => x.ok), bad = res.filter((x) => !x.ok);
    UI.toast(bad.length ? `อนุมัติแล้ว ${ok.length} รายการ · ไม่สำเร็จ ${bad.length} รายการ` : `อนุมัติแล้ว ${ok.length} รายการ`, bad.length ? 'error' : 'success');
    if (!bad.length) return;
    UI.dialog({ title: 'ผลการอนุมัติรวม', cancelLabel: 'ปิด',
      body: `<p>อนุมัติแล้ว ${ok.length} รายการ · ไม่สำเร็จ ${bad.length} รายการ</p><ul class="ib-sel">${bad.map((x) => `<li><b>${esc(x.r.x.doc_no || '')}</b> ${esc(x.r.m.title(x.r.x))}<br><small class="ib-bad">${esc(x.msg)}</small></li>`).join('')}</ul>
        <p class="muted small">รายการที่ไม่สำเร็จยังอยู่ในกล่องงาน เปิดดูทีละรายการได้</p>` });
  }
})();
