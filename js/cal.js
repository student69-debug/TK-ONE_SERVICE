/* ปฏิทินโรงเรียน (Unified Calendar, owner, 29 Dec 2026: "ตกลงทั้งสองแบบ ใช้ทาง ก").
   One month grid with school events (red = กิจกรรมของโรงเรียน (was งานใหญ่), purple = กิจกรรมบริหารทั่วไป (was งานทั่วไป); renamed 30 Dec 2026), room bookings (blue), vehicle trips (green) and holidays (grey).
   Only the "ผู้จัดทำปฏิทินโรงเรียน" role (repair_roles 'calendar') and TK admins add / edit / delete / import events — the database decides (tk_event_*).
   A big event only WARNS in the room / vehicle booking forms (owner: "ให้แค่ระบบเตือน แต่ยังจองได้"): Cal.scan() after every page draw.
   Switch: tk_status().cal (undefined = not installed → nothing shows). Route: #/cal?m=YYYY-MM&d=YYYY-MM-DD */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s), icon = (n, c) => UI.icon(n, c);
  const sb = () => T().Store.sb;
  const rpc = async (fn, args) => { const { data, error } = await sb().rpc(fn, args || {}); if (error) throw new Error(error.message); return data; };
  const ymdBkk = (d) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Bangkok' }).format(d);
  const tm = (iso) => new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Bangkok', hour: '2-digit', minute: '2-digit', hour12: false }).format(new Date(iso));
  const addDays = (ymd, n) => { const d = new Date(ymd + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  const thDay = (ymd) => new Date(ymd + 'T00:00:00+07:00').toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  const C = window.Cal = { editor: false };
  // kinds of chips: [key, label, colour class]
  const KINDS = [['big', 'กิจกรรมของโรงเรียน', 'ck-big'], ['ev', 'กิจกรรมบริหารทั่วไป', 'ck-ev'], ['room', 'จองห้องประชุม', 'ck-room'], ['veh', 'ใช้รถโรงเรียน', 'ck-veh'], ['hol', 'วันหยุด', 'ck-hol']];

  C.on = () => { const s = T().Store.tk; return !!(s && s.cal !== undefined) && !T().hid('cal'); };
  const shown = () => { try { const v = JSON.parse(localStorage.getItem('tk-cal-show')); if (Array.isArray(v)) return new Set(v); } catch (e) { /* default */ } return new Set(KINDS.map((k) => k[0])); };
  const saveShown = (s) => { try { localStorage.setItem('tk-cal-show', JSON.stringify([...s])); } catch (e) { /* private mode */ } };

  // one month of everything: tk_cal_month = tk_cal (events + holidays + editor flag) + room + vehicle calendars in one call
  const cache = new Map(), tkCache = new Map();   // tkCache: tk_cal answers per month (shared with the home week card)
  // after a change the month, the week card and the booking-form warnings read again
  const dropAll = () => { cache.clear(); tkCache.clear(); C.week = null; C.bigCache.clear(); };
  async function month(ym, force) {
    const c = cache.get(ym);
    if (!force && c && Date.now() - c.at < 60000) return c;
    const [from, to] = T().monthRange(ym);
    const svcOn = window.Svc && Svc.loaded && !T().hid('svc'), vehOn = window.Veh && Veh.loaded && !T().hid('veh');
    const tc = tkCache.get(ym), reuse = tc && Date.now() - tc.at < 60000;
    // one call for events + rooms + vehicles (tk_cal_month, 30 Dec 2026: "ทำข้อปฏิทิน ห้อง รถ คำขอเดียวเลย"); each part keeps its own
    // database checks, a part the person may not use comes back null. Falls back to the three old calls if the function is missing.
    let cal, room = null, veh = null;
    const one = await sb().rpc('tk_cal_month', { p_from: from, p_to: to, p_rooms: !!svcOn, p_veh: !!vehOn });
    if (!one.error && one.data && one.data.cal) {
      cal = reuse ? tc.r : one.data.cal;
      if (svcOn) room = { data: one.data.rooms || [], error: one.data.rooms ? null : 'off' };
      if (vehOn) veh = { data: one.data.veh || [], error: one.data.veh ? null : 'off' };
    } else {
      if (one.error && !/tk_cal_month|function|schema cache/i.test(one.error.message || '')) throw new Error(one.error.message);
      [cal, room, veh] = await Promise.all([reuse ? tc.r : rpc('tk_cal', { p_from: from, p_to: to }),
        svcOn ? sb().rpc('svc_calendar', { p_from: from, p_to: to }) : null, vehOn ? sb().rpc('veh_calendar', { p_from: from, p_to: to }) : null]);
    }
    C.editor = !!cal.editor;
    if (!reuse) { tkCache.set(ym, { at: Date.now(), r: cal }); weekFrom(cal, from, to); }
    const ev = [];
    (cal.events || []).forEach((e) => ev.push({ k: e.big ? 'big' : 'ev', id: e.id, raw: e, title: e.title,
      starts_at: `${e.starts_on}T${e.start_time || '00:00'}:00+07:00`, ends_at: e.start_time ? `${e.ends_on}T${e.end_time}:00+07:00` : `${addDays(e.ends_on, 1)}T00:00:00+07:00` }));
    (cal.holidays || []).forEach((h) => ev.push({ k: 'hol', title: h.name, starts_at: `${h.day}T00:00:00+07:00`, ends_at: `${addDays(h.day, 1)}T00:00:00+07:00` }));
    if (room && !room.error) (room.data || []).filter((e) => !['rejected', 'cancelled', 'draft'].includes(e.status)).forEach((e) => {
      const r = (Svc.rooms || []).find((x) => x.id === e.room_id);
      ev.push({ k: 'room', id: e.id, title: `${e.title || ''}${r ? ' · ' + r.name : ''}`, starts_at: e.starts_at, ends_at: e.ends_at, href: `#/svc/r/${e.id}`, mine: e.mine });
    });
    if (veh && !veh.error) (veh.data || []).filter((e) => !e.share_of && !['rejected', 'cancelled', 'draft'].includes(e.status)).forEach((e) => {
      ev.push({ k: 'veh', id: e.id, title: `รถ · ${e.destination || ''}`, starts_at: e.starts_at, ends_at: e.ends_at, href: `#/veh/r/${e.id}`, mine: e.mine });
    });
    const out = { at: Date.now(), ev, roomsOk: !!svcOn, vehOk: !!vehOn };
    cache.set(ym, out);
    return out;
  }
  const clsOf = (k) => (KINDS.find((x) => x[0] === k) || ['', '', ''])[2];
  const timeText = (e) => {
    if (e.k === 'hol') return 'ทั้งวัน';
    if ((e.k === 'big' || e.k === 'ev') && !e.raw.start_time) return e.raw.ends_on !== e.raw.starts_on ? `${thShort(e.raw.starts_on)} – ${thShort(e.raw.ends_on)}` : 'ทั้งวัน';
    return `${tm(e.starts_at)}–${tm(e.ends_at)}`;
  };
  const thShort = (ymd) => new Date(ymd + 'T00:00:00+07:00').toLocaleDateString('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short' });

  async function page(q) {
    const td = ymdBkk(new Date());
    const ym = /^\d{4}-\d{2}$/.test(q.get('m') || '') ? q.get('m') : (q.get('d') || td).slice(0, 7);
    const day = /^\d{4}-\d{2}-\d{2}$/.test(q.get('d') || '') ? q.get('d') : '';
    const at = location.hash;
    let M;
    if (!cache.get(ym)) T().setPage('ปฏิทินโรงเรียน', `<div class="card"><div class="card-body"><span class="muted">กำลังโหลด…</span></div></div>`);
    try { M = await month(ym); } catch (e) { if (location.hash === at) T().setPage('ปฏิทินโรงเรียน', `<div class="notice warn">${esc(e.message)}</div>`); return; }
    if (location.hash !== at) return;
    const show = shown(), ev = M.ev.filter((e) => show.has(e.k));
    const hrefM = (m, d) => `#/cal?m=${m}${d ? '&d=' + d : ''}`;
    const chips = KINDS.filter(([k]) => (k !== 'room' || M.roomsOk) && (k !== 'veh' || M.vehOk))
      .map(([k, l, c]) => `<label class="chip ck-tog"><input type="checkbox" data-ck="${k}" ${show.has(k) ? 'checked' : ''}><i class="ck-dot ${c}"></i>${esc(l)}</label>`).join('');
    const grid = T().monthGrid(ym, ev, { link: (e) => e.href || hrefM(ym, ymdBkk(new Date(e.starts_at)) < `${ym}-01` ? `${ym}-01` : ymdBkk(new Date(e.starts_at))),
      text: (e) => `${e.k === 'room' || e.k === 'veh' ? tm(e.starts_at) + ' ' : ''}${e.title}`, cls: (e) => `${clsOf(e.k)}${e.mine ? ' mine' : ''}`, dayHref: (d) => hrefM(ym, d) });
    // the day chosen: every item of that day, with edit / delete for the calendar maker
    let dayHtml = '';
    if (day) {
      const s = new Date(day + 'T00:00:00+07:00'), z = new Date(s.getTime() + 864e5);
      const list = ev.filter((e) => new Date(e.starts_at) < z && new Date(e.ends_at) > s).sort((a, b) => KINDS.findIndex((x) => x[0] === a.k) - KINDS.findIndex((x) => x[0] === b.k) || a.starts_at.localeCompare(b.starts_at));
      dayHtml = `<div class="card" id="cal-day"><div class="card-head"><h3>${icon('calendar-days')} ${esc(thDay(day))}</h3><a class="small" href="${hrefM(ym)}">ปิด</a></div><div class="card-body">
        ${list.length ? list.map((e) => `<div class="cal-row"><i class="ck-bar ${clsOf(e.k)}"></i><div class="grow"><b>${e.href ? `<a href="${esc(e.href)}">${esc(e.title)}</a>` : esc(e.title)}</b>
          <div class="muted small">${esc(timeText(e))} · ${esc(KINDS.find((x) => x[0] === e.k)[1])}${e.raw && e.raw.place ? ' · ' + esc(e.raw.place) : ''}</div>${e.raw && e.raw.note ? `<div class="small">${esc(e.raw.note)}</div>` : ''}</div>
          ${C.editor && e.raw ? `<div class="cal-acts"><button type="button" class="btn secondary sm" data-cal-edit="${esc(e.id)}" aria-label="แก้ไข">${icon('pencil', 'i16')}</button><button type="button" class="btn danger sm" data-cal-del="${esc(e.id)}" aria-label="ลบ">${icon('trash-2', 'i16')}</button></div>` : ''}</div>`).join('')
        : UI.empty('ไม่มีรายการในวันนี้', 'calendar-days')}
        ${C.editor ? `<button type="button" class="btn primary" data-cal-add="${esc(day)}">${icon('plus')}เพิ่มงานวันนี้</button>` : ''}</div></div>`;
    }
    const big = M.ev.filter((e) => e.k === 'big' && e.raw.starts_on <= T().monthRange(ym)[1] && e.raw.ends_on >= ym + '-01').sort((a, b) => a.starts_at.localeCompare(b.starts_at));
    const head = `<div class="svc-dh"><div><h2>ปฏิทินโรงเรียน</h2><p class="muted">งานของโรงเรียน การจองห้องประชุม การใช้รถ และวันหยุดในที่เดียว · กิจกรรมของโรงเรียนจะขึ้นเตือนตอนจองห้อง / ขอใช้รถ (ยังจองได้)</p></div>
      ${C.editor ? `<div class="actions"><button type="button" class="btn primary" data-cal-add="${esc(day || (ym === td.slice(0, 7) ? td : ym + '-01'))}">${icon('plus')}เพิ่มงาน</button><button type="button" class="btn green" data-cal-import>${icon('file-spreadsheet')}นำเข้าจาก Excel</button></div>` : ''}</div>`;
    T().setPage('ปฏิทินโรงเรียน', `${head}
      <div class="card"><div class="card-body">
        <div class="svc-daynav cal-nav"><a class="btn secondary sm" href="${hrefM(T().addMonth(ym, -1))}" aria-label="เดือนก่อน">${icon('chevron-left', 'i16')}</a>
          <b class="svc-dayname">${esc(T().thMonth(ym))}</b><a class="btn secondary sm" href="${hrefM(T().addMonth(ym, 1))}" aria-label="เดือนถัดไป">${icon('chevron-right', 'i16')}</a>
          ${ym !== td.slice(0, 7) ? `<a class="btn ghost sm" href="${hrefM(td.slice(0, 7))}">เดือนนี้</a>` : ''}</div>
        <div class="chips ck-chips">${chips}</div>
        ${grid}
        <p class="muted small" style="margin-top:8px">กดวันที่เพื่อดูรายการทั้งหมดของวันนั้น</p></div></div>
      ${dayHtml}
      <div class="card"><div class="card-head"><h3>${icon('star')} กิจกรรมของโรงเรียนเดือนนี้</h3></div><div class="card-body">
        ${big.length ? big.map((e) => `<a class="hm-row" href="${hrefM(ym, e.raw.starts_on < ym + '-01' ? ym + '-01' : e.raw.starts_on)}"><span class="hm-time">${esc(thShort(e.raw.starts_on))}${e.raw.ends_on !== e.raw.starts_on ? '–' + esc(thShort(e.raw.ends_on)) : ''}</span><span class="grow"><b>${esc(e.title)}</b>${e.raw.place ? `<small>${esc(e.raw.place)}</small>` : ''}</span></a>`).join('')
          : UI.empty('ไม่มีกิจกรรมของโรงเรียนในเดือนนี้', 'star')}</div></div>`);
    const root = document.getElementById('content');
    root.querySelectorAll('[data-ck]').forEach((b) => b.addEventListener('change', () => { const s = shown(); if (b.checked) s.add(b.dataset.ck); else s.delete(b.dataset.ck); saveShown(s); page(q); }));
    root.querySelectorAll('[data-cal-add]').forEach((b) => b.addEventListener('click', () => editDialog(null, b.dataset.calAdd, ym)));
    root.querySelectorAll('[data-cal-edit]').forEach((b) => b.addEventListener('click', () => { const e = M.ev.find((x) => x.id === b.dataset.calEdit && x.raw); if (e) editDialog(e.raw, null, ym); }));
    root.querySelectorAll('[data-cal-del]').forEach((b) => b.addEventListener('click', async () => {
      const e = M.ev.find((x) => x.id === b.dataset.calDel && x.raw); if (!e) return;
      const ok = await UI.confirm(`ลบ "${e.title}" ออกจากปฏิทิน?`, { title: 'ลบงานในปฏิทิน', ok: 'ลบ', tone: 'danger',
        run: async () => { await rpc('tk_event_delete', { p_id: e.id }); } });
      if (ok) { UI.toast('ลบแล้ว', 'success'); dropAll(); page(q); }
    }));
    const imp = root.querySelector('[data-cal-import]'); if (imp) imp.addEventListener('click', () => importDialog(ym));
    if (day) { const d = document.getElementById('cal-day'); if (d && window.matchMedia('(max-width: 820px)').matches) d.scrollIntoView({ block: 'start' }); }
  }

  function editDialog(x, day, ym) {
    const v = x || { title: '', starts_on: day, ends_on: day, start_time: '', end_time: '', place: '', big: false, note: '' };
    const timed = !!v.start_time;
    const d = UI.dialog({ title: x ? 'แก้ไขงานในปฏิทิน' : 'เพิ่มงานในปฏิทิน', submitLabel: 'บันทึก', body: `<div class="form-grid">
        <div class="field full"><label>ชื่องาน <span class="req">*</span></label><input class="input" name="title" maxlength="200" required value="${esc(v.title)}"></div>
        <div class="field"><label>วันที่เริ่ม <span class="req">*</span></label><input class="input" type="date" name="starts_on" required value="${esc(v.starts_on || '')}"></div>
        <div class="field"><label>วันที่สิ้นสุด</label><input class="input" type="date" name="ends_on" value="${esc(v.ends_on || '')}"><span class="help">งานยาวไม่เกิน 60 วัน</span></div>
        <div class="field full"><label class="chip-check"><input type="checkbox" name="timed" ${timed ? 'checked' : ''}> กำหนดเวลา (ไม่ติ๊ก = ทั้งวัน)</label></div>
        <div class="field cal-t" ${timed ? '' : 'hidden'}><label>เวลาเริ่ม</label><input class="input" type="time" name="start_time" step="300" value="${esc(v.start_time || '')}"></div>
        <div class="field cal-t" ${timed ? '' : 'hidden'}><label>เวลาสิ้นสุด</label><input class="input" type="time" name="end_time" step="300" value="${esc(v.end_time || '')}"></div>
        <div class="field full"><label>สถานที่</label><input class="input" name="place" maxlength="200" value="${esc(v.place || '')}"></div>
        <div class="field full"><label class="chip-check"><input type="checkbox" name="big" ${v.big ? 'checked' : ''}> ${icon('star', 'i16')}กิจกรรมของโรงเรียน (เตือนเมื่อมีคนจองห้อง / ขอใช้รถวันเดียวกัน)</label></div>
        <div class="field full"><label>หมายเหตุ</label><textarea class="input" name="note" rows="2" maxlength="1000">${esc(v.note || '')}</textarea></div></div>`,
      onSubmit: async (data, form) => {
        const g = (n) => String(data[n] || '').trim(), timedOn = !!data.timed;
        if (timedOn && (!g('start_time') || !g('end_time'))) { UI.toast('ใส่เวลาเริ่มและเวลาสิ้นสุด หรือไม่ติ๊กกำหนดเวลา', 'error'); return false; }
        await rpc('tk_event_save', { p: { id: x ? x.id : '', title: g('title'), starts_on: g('starts_on'), ends_on: g('ends_on') || g('starts_on'),
          start_time: timedOn ? g('start_time') : '', end_time: timedOn ? g('end_time') : '', place: g('place'), big: !!data.big, note: g('note') } });
        dropAll(); setTimeout(() => T().render(), 0);
      } });
    const t = d.form.querySelector('[name=timed]');
    t.addEventListener('change', () => d.form.querySelectorAll('.cal-t').forEach((el) => { el.hidden = !t.checked; }));
  }

  /* Excel: one row per event. Header row = the first row that has "ชื่องาน"; dates as Excel dates, 2027-01-10 or 10/1/2570 (พ.ศ. ok) */
  const COLS = [['title', /ชื่องาน|งาน|กิจกรรม|title/i], ['starts_on', /วันเริ่ม|วันที่เริ่ม|วันที่|start/i], ['ends_on', /วันสิ้นสุด|ถึงวันที่|end/i],
    ['start_time', /เวลาเริ่ม/], ['end_time', /เวลาสิ้นสุด|ถึงเวลา/], ['place', /สถานที่|place/i], ['big', /กิจกรรมของโรงเรียน|งานใหญ่|big/i], ['note', /หมายเหตุ|note/i]];
  function toYmd(v) {
    const s = String(v == null ? '' : v).trim(); if (!s) return '';
    if (/^\d{5}(\.\d+)?$/.test(s)) { const d = new Date(Date.UTC(1899, 11, 30) + Math.floor(Number(s)) * 864e5); return d.toISOString().slice(0, 10); }
    let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/); if (m) { const y = +m[1] > 2400 ? +m[1] - 543 : +m[1]; return `${y}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`; }
    m = s.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})$/); if (m) { let y = +m[3]; if (y < 100) y += y > 50 ? 2500 : 2000; if (y > 2400) y -= 543; return `${y}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`; }
    return s;   // the database refuses it with the row number
  }
  function toTime(v) {
    const s = String(v == null ? '' : v).trim(); if (!s) return '';
    if (/^0?\.\d+$/.test(s)) { const mins = Math.round(Number(s) * 1440); return `${String(Math.floor(mins / 60)).padStart(2, '0')}:${String(mins % 60).padStart(2, '0')}`; }
    const m = s.match(/^(\d{1,2})[:.](\d{2})/); return m ? `${m[1].padStart(2, '0')}:${m[2]}` : s;
  }
  const yes = (v) => /^(1|true|ใช่|y|yes|✓|x|งานใหญ่|กิจกรรมของโรงเรียน)$/i.test(String(v == null ? '' : v).trim());
  C.parseRows = (rows) => {
    const hi = rows.findIndex((r) => r.some((c) => /ชื่องาน/.test(String(c)))); if (hi < 0) throw new Error('ไม่พบหัวตาราง "ชื่องาน" ใน 10 แถวแรก · ใช้ไฟล์แม่แบบ');
    const h = rows[hi].map((c) => String(c).trim()), idx = {};
    COLS.forEach(([k, re]) => { const i = h.findIndex((c, j) => re.test(c) && !Object.values(idx).includes(j)); if (i >= 0) idx[k] = i; });
    return rows.slice(hi + 1).filter((r) => r.some((c) => String(c).trim())).map((r) => {
      const g = (k) => (idx[k] === undefined ? '' : r[idx[k]]);
      return { title: String(g('title')).trim(), starts_on: toYmd(g('starts_on')), ends_on: toYmd(g('ends_on')), start_time: toTime(g('start_time')), end_time: toTime(g('end_time')),
        place: String(g('place')).trim(), big: yes(g('big')), note: String(g('note')).trim() };
    });
  };
  function importDialog(ym) {
    let rows = null;
    const d = UI.dialog({ title: 'นำเข้าปฏิทินจาก Excel', submitLabel: 'นำเข้า', body: `<p class="muted">หนึ่งแถว = หนึ่งงาน · คอลัมน์ ชื่องาน, วันเริ่ม, วันสิ้นสุด, เวลาเริ่ม, เวลาสิ้นสุด, สถานที่, กิจกรรมของโรงเรียน (ใส่ ใช่), หมายเหตุ ·
        ถ้ามีแถวผิดแม้แถวเดียว จะไม่บันทึกเลย · งานชื่อเดิมวันเริ่มเดิมที่มีอยู่แล้วจะข้าม (ไม่ซ้ำ)</p>
        <p><button type="button" class="btn secondary sm" id="cal-tpl">${icon('download', 'i16')}ดาวน์โหลดไฟล์แม่แบบ</button></p>
        <div class="field"><label>เลือกไฟล์ (.xlsx หรือ .csv)</label><input class="input" type="file" id="cal-file" accept=".xlsx,.xls,.csv"></div><div id="cal-prev"></div>`,
      onSubmit: async () => {
        if (!rows || !rows.length) { UI.toast('เลือกไฟล์ที่มีข้อมูลก่อน', 'error'); return false; }
        const r = await rpc('tk_event_import', { p: rows });
        UI.toast(`เพิ่ม ${r.added} งาน${r.skipped ? ` · ข้ามที่ซ้ำ ${r.skipped}` : ''}`, 'success'); dropAll(); setTimeout(() => T().render(), 0);
      } });
    const f0 = d.form;
    f0.querySelector('#cal-tpl').addEventListener('click', () => UI.download('แม่แบบปฏิทินโรงเรียน.csv', '\ufeffชื่องาน,วันเริ่ม,วันสิ้นสุด,เวลาเริ่ม,เวลาสิ้นสุด,สถานที่,กิจกรรมของโรงเรียน,หมายเหตุ\nตัวอย่าง: ประชุมผู้ปกครอง,2027-05-15,2027-05-15,08:30,12:00,หอประชุมอินทนิลฮอล,ใช่,\n'));
    f0.querySelector('#cal-file').addEventListener('change', async (ev) => {
      const file = ev.target.files[0], p = f0.querySelector('#cal-prev'); rows = null; if (!file) { p.innerHTML = ''; return; }
      try {
        rows = C.parseRows(await UI.readSheet(file, true)).filter((r) => !/^ตัวอย่าง/.test(r.title));
        const bigN = rows.filter((r) => r.big).length;
        p.innerHTML = rows.length ? `<div class="notice">${rows.length} งาน (กิจกรรมของโรงเรียน ${bigN}) · ตัวอย่าง: ${rows.slice(0, 3).map((r) => esc(`${r.starts_on} ${r.title}`)).join(' · ')}</div>` : '<div class="notice warn">ไม่พบแถวข้อมูล</div>';
        if (rows.length > 500) { p.innerHTML = '<div class="notice warn">นำเข้าได้ครั้งละไม่เกิน 500 งาน แบ่งไฟล์ก่อน</div>'; rows = null; }
      } catch (err) { p.innerHTML = `<div class="notice warn">${esc(err.message)}</div>`; }
    });
  }

  /* warning in the booking forms: big school events on the chosen days (one tk_cal call per range, kept 5 minutes) */
  C.bigCache = new Map();
  async function bigOn(from, to) {
    const k = from + '|' + to, c = C.bigCache.get(k);
    if (c && Date.now() - c.at < 300000) return c.list;
    const r = await rpc('tk_cal', { p_from: from, p_to: to });
    const list = (r.events || []).filter((e) => e.big);
    C.bigCache.set(k, { at: Date.now(), list });
    return list;
  }
  const FORM = /^#\/(svc|veh)\/(new|edit\/)/;
  C.scan = (root) => {
    if (!C.on() || !FORM.test(location.hash) || !root) return;
    const f = [...root.querySelectorAll('form')].find((x) => x.querySelector('input[type=date][name=date]'));
    if (!f || f.dataset.calWarn) return;
    f.dataset.calWarn = '1';
    const d0 = f.querySelector('input[name=date]');
    const box = document.createElement('div'); box.className = 'cal-warn'; box.hidden = true; box.setAttribute('role', 'status');
    (d0.closest('.field') || d0).insertAdjacentElement('afterend', box);
    let seq = 0;
    const check = async () => {
      const a = d0.value, ends = ['date_to', 'date_end', 'date2'].map((n) => f.querySelector(`input[name=${n}]`)).filter((x) => x && x.value && x.offsetParent !== null).map((x) => x.value);
      const b = ends.length ? ends.sort().pop() : a, my = ++seq;
      if (!a || b < a) { box.hidden = true; return; }
      try {
        const list = await bigOn(a, b > addDays(a, 60) ? addDays(a, 60) : b);
        if (my !== seq) return;
        box.hidden = !list.length;
        box.innerHTML = list.length ? `<div class="notice warn">${icon('triangle-alert', 'i16')}<span><b>วันนี้มีกิจกรรมของโรงเรียน:</b> ${list.map((e) => `${esc(e.title)} (${esc(thShort(e.starts_on))}${e.ends_on !== e.starts_on ? '–' + esc(thShort(e.ends_on)) : ''}${e.start_time ? ' ' + esc(e.start_time) + '–' + esc(e.end_time) : ''}${e.place ? ' · ' + esc(e.place) : ''})`).join(', ')}
          · ยังจองได้ แต่ควรตรวจสอบก่อน · <a href="#/cal?m=${esc(a.slice(0, 7))}&d=${esc(a)}">ดูปฏิทินโรงเรียน</a></span></div>` : '';
        UI.refreshIcons();
      } catch (e) { box.hidden = true; }   // the warning is a help, never a block
    };
    f.addEventListener('change', (e) => { if (e.target.matches('input[type=date]') || e.target.closest('.chips')) check(); });
    check();
  };

  /* home card "ปฏิทิน 7 วันข้างหน้า" (owner, 29 Dec 2026): school events + holidays of today … +6; one tk_cal call, kept 60 s,
     asked only when the card scrolls into view (repair.js lazyHome). Room bookings / vehicle trips have their own home cards. */
  C.week = null;
  // the week card from any tk_cal answer that covers today … +6
  function weekFrom(r, from, to) {
    const td = ymdBkk(new Date()), end = addDays(td, 6);
    if (from > td || to < end) return;
    C.week = { day: td, at: Date.now(), ev: (r.events || []).filter((e) => e.starts_on <= end && e.ends_on >= td), hol: (r.holidays || []).filter((h) => h.day >= td && h.day <= end) };
  }
  C.weekStale = (td) => !C.week || C.week.day !== td || Date.now() - C.week.at > 60000;
  // one call covers this month and the week ahead: the calendar page of this month then needs no tk_cal call of its own (≤ 60 s)
  C.loadWeek = async (td) => {
    const ym = td.slice(0, 7), [ms, me] = T().monthRange(ym), end = addDays(td, 6), to = end > me ? end : me;
    try { const r = await rpc('tk_cal', { p_from: ms, p_to: to }); C.editor = !!r.editor; tkCache.set(ym, { at: Date.now(), r }); weekFrom(r, ms, to); }
    catch (e) { C.week = { day: td, at: Date.now(), err: e.message, ev: [], hol: [] }; }
  };
  const WD = ['อา.', 'จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.'];
  C.homeCard = (td) => {
    if (!C.on()) return '';
    const W = C.week && C.week.day === td ? C.week : null;
    let body;
    if (!W) body = '<p class="muted">กำลังโหลด…</p>';
    else if (W.err) body = `<p class="muted">${esc(W.err)}</p>`;
    else {
      const days = [];
      for (let i = 0; i < 7; i++) {
        const d = addDays(td, i);
        const items = [...W.hol.filter((h) => h.day === d).map((h) => ({ k: 'hol', t: h.name, s: 'วันหยุด' })),
          ...W.ev.filter((e) => e.starts_on <= d && e.ends_on >= d).sort((a, b) => (b.big - a.big) || String(a.start_time || '').localeCompare(String(b.start_time || '')))
            .map((e) => ({ k: e.big ? 'big' : 'ev', t: e.title, s: [e.start_time ? `${e.start_time}–${e.end_time}` : (e.ends_on !== e.starts_on ? `${thShort(e.starts_on)} – ${thShort(e.ends_on)}` : 'ทั้งวัน'), e.place].filter(Boolean).join(' · ') }))];
        if (!items.length) continue;
        const wd = WD[new Date(d + 'T12:00:00+07:00').getUTCDay()];
        days.push(`<a class="cw-day" href="#/cal?m=${d.slice(0, 7)}&d=${d}"><span class="cw-date${i === 0 ? ' today' : ''}"><small>${i === 0 ? 'วันนี้' : i === 1 ? 'พรุ่งนี้' : wd}</small><b>${Number(d.slice(8))}</b></span>
          <span class="cw-list">${items.map((x) => `<span class="cw-it"><i class="ck-bar ${clsOf(x.k)}"></i><span><b>${esc(x.t)}</b>${x.k === 'big' ? ' <span class="badge b-danger">กิจกรรมของโรงเรียน</span>' : ''}<small>${esc(x.s)}</small></span></span>`).join('')}</span></a>`);
      }
      body = days.length ? days.join('') : UI.empty('ไม่มีงานของโรงเรียนใน 7 วันข้างหน้า', 'calendar-days');
    }
    return `<div class="card" id="hm-cal7"><div class="card-head"><h3>${icon('calendar-days')} ปฏิทิน 7 วันข้างหน้า</h3><a class="small" href="#/cal">เปิดปฏิทิน →</a></div><div class="card-body">${body}</div></div>`;
  };

  C.route = (sub, q) => page(q);
  C.menu = () => [['cal', 'calendar-days', 'ปฏิทินโรงเรียน']];
})();
