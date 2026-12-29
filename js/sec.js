/* งานรักษาความปลอดภัย (16 Dec 2026). Design: docs/specs/2026-12-16-security-gate-emergency-design.md.
   ① Vehicles: staff register their cars (head approves → sticker number), the gate PC asks api_gate_check, move-car requests, online pass while a gate is closed.
   ③ Emergency: report → declare (head / admin / executive) → red banner on every open TK ONE page (Realtime + 60 s fallback) → teachers check in → command board → end.
   The page only reads (RLS) and calls sec_* functions; every rule is checked in the database. Guard tablets are paired like the Student Life gate TV. */
(function () {
  const T = () => window.TK;
  const esc = (s) => UI.esc(s), icon = (n, c) => UI.icon(n, c);
  const S = window.Sec = { loaded: false, myRoles: [], allRoles: [], settings: {}, gates: [], vehicles: [], moves: [], incidents: [], active: null };
  const sb = () => T().Store.sb;
  const me = () => T().me();
  const rpc = async (fn, args) => { const { data, error } = await sb().rpc(fn, args); if (error) throw error; return data; };
  const has = (r) => S.myRoles.includes(r);
  const admin = () => T().Store.isAdmin() || has('admin');
  const head = () => admin() || has('head');
  const guard = () => head() || has('guard');
  const exec = () => !!(T().Store.profile && T().Store.profile.role === 'executive');
  const commander = () => head() || exec();
  const readsAll = () => guard() || exec();
  S.isGuardDevice = () => has('guard') && !!T().Store.profile && T().Store.profile.role === 'security';
  S.commander = commander; S.canAll = readsAll; S.canGuard = guard; S.canHead = head;
  const PROVINCES = ['กรุงเทพมหานคร', 'กระบี่', 'กาญจนบุรี', 'กาฬสินธุ์', 'กำแพงเพชร', 'ขอนแก่น', 'จันทบุรี', 'ฉะเชิงเทรา', 'ชลบุรี', 'ชัยนาท', 'ชัยภูมิ', 'ชุมพร',
    'เชียงราย', 'เชียงใหม่', 'ตรัง', 'ตราด', 'ตาก', 'นครนายก', 'นครปฐม', 'นครพนม', 'นครราชสีมา', 'นครศรีธรรมราช', 'นครสวรรค์', 'นนทบุรี', 'นราธิวาส', 'น่าน',
    'บึงกาฬ', 'บุรีรัมย์', 'ปทุมธานี', 'ประจวบคีรีขันธ์', 'ปราจีนบุรี', 'ปัตตานี', 'พระนครศรีอยุธยา', 'พะเยา', 'พังงา', 'พัทลุง', 'พิจิตร', 'พิษณุโลก', 'เพชรบุรี',
    'เพชรบูรณ์', 'แพร่', 'ภูเก็ต', 'มหาสารคาม', 'มุกดาหาร', 'แม่ฮ่องสอน', 'ยโสธร', 'ยะลา', 'ร้อยเอ็ด', 'ระนอง', 'ระยอง', 'ราชบุรี', 'ลพบุรี', 'ลำปาง', 'ลำพูน',
    'เลย', 'ศรีสะเกษ', 'สกลนคร', 'สงขลา', 'สตูล', 'สมุทรปราการ', 'สมุทรสงคราม', 'สมุทรสาคร', 'สระแก้ว', 'สระบุรี', 'สิงห์บุรี', 'สุโขทัย', 'สุพรรณบุรี',
    'สุราษฎร์ธานี', 'สุรินทร์', 'หนองคาย', 'หนองบัวลำภู', 'อ่างทอง', 'อำนาจเจริญ', 'อุดรธานี', 'อุตรดิตถ์', 'อุทัยธานี', 'อุบลราชธานี'];
  S.PROVINCES = PROVINCES;
  const KIND = { car: 'รถยนต์', moto: 'รถจักรยานยนต์' };
  // phone of the car's user (owner, 22 Dec 2026): first 10-digit number from 0; a 9-digit one gets its 0 back (Excel drops it) — same rule as private.sec_phone
  const phoneOf = (s) => { for (const m of String(s || '').match(/[0-9][0-9 .-]{7,13}[0-9]/g) || []) { let v = m.replace(/\D/g, ''); if (/^[1-9]\d{8}$/.test(v)) v = '0' + v; if (/^0\d{9}$/.test(v)) return v; } return ''; };
  const telHtml = (p) => (/^0\d{9}$/.test(p || '') ? `<div class="small"><a href="tel:${esc(p)}">${icon('phone', 'i16')} ${esc(p.replace(/^(\d{3})(\d{3})(\d{4})$/, '$1-$2-$3'))}</a></div>` : '');
  const VST = { pending: ['รออนุมัติ', 'b-warning'], active: ['อนุญาต', 'b-success'], suspended: ['ระงับสิทธิ์', 'b-danger'], rejected: ['ไม่อนุมัติ', 'b-neutral'], retired: ['ยกเลิกแล้ว', 'b-neutral'] };
  const MST = { open: ['รอเจ้าของรถ', 'b-warning'], coming: ['เจ้าของกำลังไป', 'b-info'], done: ['ย้ายแล้ว', 'b-success'], cancelled: ['ยกเลิก', 'b-neutral'] };
  const INC = { fire: ['เหตุไฟไหม้', 'flame'], intruder: ['บุคคลอันตราย', 'shield-alert'], other: ['เหตุฉุกเฉินอื่น', 'siren'] };
  const IST = { reported: ['รอประกาศ', 'b-warning'], declared: ['ประกาศเหตุอยู่', 'b-danger'], ended: ['ยุติแล้ว', 'b-success'], dismissed: ['ไม่ประกาศ', 'b-neutral'] };
  const STATE = { safe: ['ปลอดภัย', 'b-success', 'shield-check'], evacuated: ['อพยพถึงจุดรวมพลแล้ว', 'b-info', 'footprints'], help: ['ต้องการความช่วยเหลือ', 'b-danger', 'life-buoy'] };
  const REASON = { OK: ['อนุญาต', 'ok'], NOT_FOUND: ['ไม่พบในระบบ', 'no'], SUSPENDED: ['ถูกระงับสิทธิ์', 'no'], PENDING: ['ยังไม่อนุมัติ', 'wait'], BAD_PLATE: ['ป้ายไม่ถูกต้อง', 'no'], NO_CLOSURE: ['ไม่มีประตูปิดอยู่ · บัตรใช้ไม่ได้', 'wait'] };
  S.INC = INC;
  const badge = (m, k) => `<span class="badge ${(m[k] || ['', 'b-neutral'])[1]}">${esc((m[k] || [k])[0])}</span>`;
  // the same rule as private.sec_plate_norm: Thai digits → 0-9, keep 0-9 and ก-ฮ
  const norm = (p) => String(p || '').replace(/[๐-๙]/g, (d) => String(d.charCodeAt(0) - 0x0E50)).replace(/[^0-9ก-ฮ]/g, '');
  const plateOk = (n) => /^[0-9]{0,2}[ก-ฮ]{0,3}[0-9]{1,4}$/.test(n) && n.length >= 3;
  S.norm = norm; S.plateOk = plateOk;
  const fmt = (d) => UI.fmtDate(d, true);
  const bkkTime = (d) => new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Bangkok', hour: '2-digit', minute: '2-digit', hour12: false }).format(new Date(d));
  const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Bangkok' }).format(new Date());
  const provSel = (name, val, req) => `<select class="input" name="${name}" ${req ? 'required' : ''}><option value="">${req ? 'เลือกจังหวัด' : 'ไม่ทราบจังหวัด'}</option>${PROVINCES.map((p) => `<option ${p === val ? 'selected' : ''}>${esc(p)}</option>`).join('')}</select>`;
  const plateHint = '<div class="muted small">เช่น 1กข 1234, กข 1234, 70-1234 · เว้นวรรค / ขีด / เลขไทย ได้ ระบบจัดรูปให้เอง</div>';
  const page = (title, html) => T().setPage(title, html);
  const head2 = (h, sub, acts = '') => `<div class="svc-dh"><div><h2>${esc(h)}</h2>${sub ? `<p class="muted">${esc(sub)}</p>` : ''}</div>${acts ? `<div class="actions">${acts}</div>` : ''}</div>`;
  const st = (cls, ic, label, n, sub, href) => `<a class="svc-st ${cls}" href="${href}"><span class="svc-st-ic">${icon(ic)}</span><span><b>${esc(label)}</b><strong>${n}</strong><small>${esc(sub)}</small></span></a>`;
  const vehOff = () => T().hid('sec');
  // a closure counts from a day before it starts (like private.sec_closure_live)
  const closures = () => S.gates.filter((g) => g.active && g.closed_to && new Date(g.closed_to) > new Date() && new Date(g.closed_from) <= new Date(Date.now() + 864e5));
  const gateName = (c) => (S.gates.find((g) => g.code === c) || {}).name || c || '';

  /* ---- data ---- */
  S.init = async () => {
    const [st1, gt, rl] = await Promise.all([sb().from('sec_settings').select('key,value'), sb().from('sec_gates').select('*').order('sort'),
      sb().from('sec_roles').select('user_id,role')]);
    if (st1.error) throw st1.error;
    S.settings = {}; (st1.data || []).forEach((r) => { S.settings[r.key] = r.value; });
    S.gates = gt.data || [];
    S.allRoles = rl.data || [];
    S.myRoles = S.allRoles.filter((r) => r.user_id === me()).map((r) => r.role);
    S.loaded = true;
  };
  // speed (owner, 27 Dec 2026): outside the security pages (home, bell, the minute refresh) only the columns the counts need;
  // security staff / admins read every car, so the full list (≈370 KB for 460 cars) loads only on #/sec pages
  const LIGHT = 'id,owner_user,claim_user,status,kind,plate_text,plate_norm';
  const FULL = 'id,owner_user,owner_name,dept,phone,claim_phone,kind,plate_text,plate_norm,province,sticker_no,status,note,photo,source,claim_user,claim_name,decide_note,updated_at,created_at';
  S.light = false; S.vsig = null;
  /* the vehicle list is read again only when it changed (owner, 27 Dec 2026): one tiny request first = number of cars I may read + newest updated_at
     (tk_touch stamps every update, a new car is newer, a deleted one changes the count); same answer and the columns I have are enough → keep the list */
  const vehRows = async (light) => {
    if (vehOff() && !T().Store.isAdmin()) return { data: [] };
    const c = await sb().from('sec_vehicles').select('updated_at', { count: 'exact' }).order('updated_at', { ascending: false }).limit(1);
    const sig = c.error ? null : (c.count || 0) + '|' + ((c.data && c.data[0] && c.data[0].updated_at) || '');
    if (sig && sig === S.vsig && S.vehicles && (light || !S.light)) return { data: S.vehicles, keep: true };
    const v = await sb().from('sec_vehicles').select(light ? LIGHT : FULL).order('created_at', { ascending: false }).limit(3000);
    S.vsig = v.error ? null : sig;
    return v;
  };
  /* move-car requests and incidents the same way (owner, 27 Dec 2026): count + newest updated_at inside the same date window (tk_touch on both tables;
     a row leaving the window changes the count); unchanged → keep what is held. A failed check reads the list as before. */
  const sigs = {};
  const changedOr = async (key, q, read) => {
    const c = await q(sb().from(key).select('updated_at', { count: 'exact' })).order('updated_at', { ascending: false }).limit(1);
    const sig = c.error ? null : (c.count || 0) + '|' + ((c.data && c.data[0] && c.data[0].updated_at) || '');
    if (sig && sig === sigs[key]) return { keep: true };
    const r = await read(); sigs[key] = r.error ? null : sig; return r;
  };
  S.loadList = async (light) => {
    const since = new Date(Date.now() - 14 * 864e5).toISOString(), since2 = new Date(Date.now() - 180 * 864e5).toISOString();
    const [v, m, i] = await Promise.all([
      vehRows(light),
      vehOff() && !T().Store.isAdmin() ? { data: [] } : changedOr('sec_move_requests', (q) => q.gte('at', since),
        () => sb().from('sec_move_requests').select('*').gte('at', since).order('at', { ascending: false }).limit(300)),
      changedOr('sec_incidents', (q) => q.gte('reported_at', since2), () => sb().from('sec_incidents').select('id,kind,drill,status,place,note,reported_by,reported_name,reported_at,declared_name,declared_at,ended_name,ended_at,end_note').gte('reported_at', since2)
        .order('reported_at', { ascending: false }).limit(200))]);
    if (!v.keep) { S.vehicles = v.data || []; S.light = !!light; }
    if (!m.keep) S.moves = m.data || [];
    if (!i.keep) S.incidents = i.data || [];
  };
  const myCars = () => S.vehicles.filter((x) => x.owner_user === me() || x.claim_user === me());
  const myCarIds = () => new Set(S.vehicles.filter((x) => x.owner_user === me()).map((x) => x.id));
  // what waits on me (bell, home)
  // for the TK ONE home page (owner, 20 Dec 2026): move-car requests I sent or that are about my cars, newest first
  S.MST = MST;
  S.myCarCount = () => myCars().filter((x) => x.status !== 'retired' && x.status !== 'rejected').length;
  S.myMoves = () => { const mine = myCarIds(); return (S.moves || []).filter((m) => m.by_user === me() || mine.has(m.vehicle_id)); };
  S.waiting = () => {
    if (!S.loaded) return [];
    const out = [], mine = myCarIds();
    if (!vehOff()) {
      S.moves.filter((m) => m.status === 'open' && (mine.has(m.vehicle_id) || (m.to_guard && guard())))
        .forEach((m) => out.push({ href: '#/sec/move/' + m.id, ic: 'car', mod: 'แจ้งย้ายรถ', text: `${m.plate_text || m.plate_norm} · ${m.place || ''}`, st: mine.has(m.vehicle_id) ? 'มีผู้ขอให้ย้ายรถ' : 'ช่วยตามเจ้าของรถ' }));
      if (head()) {
        const p = S.vehicles.filter((x) => x.status === 'pending').length, c = S.vehicles.filter((x) => x.claim_user).length;
        if (p) out.push({ href: '#/sec/all?st=pending', ic: 'car-front', mod: 'รถลงทะเบียน', text: `${p} คัน`, st: 'รออนุมัติ' });
        if (c) out.push({ href: '#/sec/all?st=claim', ic: 'user-check', mod: 'ยืนยันเจ้าของรถ', text: `${c} คัน`, st: 'รอตรวจสอบ' });
      }
    }
    if (commander()) S.incidents.filter((x) => x.status === 'reported').forEach((x) => out.push({ href: '#/sec/i/' + x.id, ic: 'siren', mod: 'แจ้งเหตุ', text: `${INC[x.kind][0]} · ${x.place}`, st: 'รอประกาศ' }));
    return out;
  };

  /* ---- emergency banner: every TK ONE page while an incident is declared ---- */
  let channel = null;
  S.checkActive = async () => {
    try { S.active = await rpc('sec_active'); } catch (e) { return; }
    drawBanner();
  };
  S.startAlert = async () => {
    await S.checkActive();
    try {
      const { data: { session } } = await sb().auth.getSession();
      if (session && sb().realtime && sb().realtime.setAuth) sb().realtime.setAuth(session.access_token);
      // exception to the "no realtime" rule (design 4.5): an emergency must reach every open page at once
      // perf (18 Dec 2026): private Broadcast topic 'sec-alert' (a DB trigger sends a ping per incident change) instead of
      // postgres_changes, which made the database read every change for every open page
      channel = sb().channel('sec-alert', { config: { private: true } }).on('broadcast', { event: 'change' }, () => {
        S.checkActive().then(() => { if (/^#\/sec/.test(location.hash) && !document.querySelector('#dialog-root').innerHTML) T().render(); });
        S.loadList().catch(() => {});
      }).subscribe();
    } catch (e) { /* the 60 s refresh still reads sec_active */ }
  };
  const bannerKey = () => 'sec-min:' + (S.active && S.active.id);
  function drawBanner() {
    let el = document.getElementById('sec-banner');
    const a = S.active && S.active.id ? S.active : null;
    document.body.classList.toggle('sec-alert', !!a);
    if (!a) { if (el) el.remove(); return; }
    if (!el) { el = document.createElement('div'); el.id = 'sec-banner'; el.setAttribute('role', 'alert'); document.body.prepend(el); }
    const min = sessionStorage.getItem(bannerKey()) === '1';
    const k = INC[a.kind] || INC.other, mine = a.mine || [];
    el.className = `sec-banner${a.kind === 'intruder' ? ' dark' : ''}${min ? ' min' : ''}`;
    el.innerHTML = `<div class="sb-top">${icon(k[1])}<b>${a.drill ? 'ซ้อม: ' : ''}${esc(k[0])}</b><span class="sb-place">${esc(a.place)} · ${esc(bkkTime(a.declared_at))} น.</span>
      <button type="button" class="sb-min" data-secmin aria-label="${min ? 'ขยาย' : 'ย่อ'}">${icon(min ? 'chevron-down' : 'chevron-up', 'i16')}</button></div>
      ${min ? '' : `<p class="sb-ins">${esc(a.instructions || '')}</p>${a.assembly && a.kind !== 'intruder' ? `<p class="sb-ins">จุดรวมพล: <b>${esc(a.assembly)}</b></p>` : ''}`}
      <div class="sb-acts"><a class="btn" href="#/sec/i/${esc(a.id)}">${icon('clipboard-check', 'i16')}${mine.length ? 'แก้ไขสถานะห้องของฉัน' : 'รายงานสถานะห้องของฉัน'}</a>
        ${mine.length ? `<span class="sb-done">${icon('circle-check', 'i16')} รายงานแล้ว ${mine.length} ห้อง</span>` : ''}</div>`;
    el.querySelector('[data-secmin]').onclick = () => { sessionStorage.setItem(bannerKey(), min ? '0' : '1'); drawBanner(); };
    UI.refreshIcons();
    // the banner is fixed at the top: push the page (and the sticky top bar / sidebar) down by its height
    document.body.style.setProperty('--sbh', el.offsetHeight + 'px');
  }

  /* ---- routes ---- */
  S.route = async (sub, q) => {
    if (!S.loaded) page('งานรักษาความปลอดภัย', '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
    try { if (!S.loaded) { await S.init(); await S.loadList(); } else if (S.light) { page('งานรักษาความปลอดภัย', '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>'); await S.loadList(); } } catch (e) { return page('งานรักษาความปลอดภัย', `<div class="notice warn">${esc('โหลดข้อมูลไม่สำเร็จ: ' + (e.message || e))}</div>`); }
    if (sub === 'sos') return sosPage();
    if (sub.startsWith('i/')) return incidentPage(sub.slice(2));
    if (sub === 'incidents') return incidentsPage();
    if (sub === 'gate') return guard() ? gatePage(q) : findPage(q);
    if (sub.startsWith('pass/')) return passPage(sub.slice(5));
    if (sub === 'visitors') return visitorsPage(q);
    if (sub === 'admin') return head() ? adminPage(q) : overview();
    if (sub === 'device') return page('แท็บเล็ตค้นหาป้ายทะเบียน', `<div class="card"><div class="card-body">${UI.empty('เปิดหน้านี้บนแท็บเล็ตค้นหาป้ายทะเบียนที่ยังไม่ได้เข้าสู่ระบบ เพื่อขอรหัสจับคู่', 'tablet')}</div></div>`);
    if (S.isGuardDevice() && !/^(move\/|$)/.test(sub)) return gatePage(q);
    if (sub === 'my') return myPage(q);
    if (sub === 'all') return readsAll() ? allPage(q) : myPage();
    if (sub === 'move') return movePage(q);
    if (sub.startsWith('move/')) return moveDetail(sub.slice(5));
    return S.isGuardDevice() ? gatePage(q) : overview();
  };
  S.vehicleRoute = (sub) => /^(my|all|move|move\/.*|pass\/.*|visitors)$/.test(sub);

  /* ภาพรวม */
  function overview() {
    const V = S.vehicles, act = V.filter((x) => x.status === 'active');
    const cl = closures(), live = S.incidents.find((x) => x.status === 'declared'), rep = S.incidents.filter((x) => x.status === 'reported');
    const openMoves = S.moves.filter((m) => ['open', 'coming'].includes(m.status));
    const cards = vehOff() ? '' : (readsAll()
      ? st('blue', 'car-front', 'รถยนต์', act.filter((x) => x.kind === 'car').length, 'อนุญาตเข้าออก', '#/sec/all?st=active')
        + st('purple', 'bike', 'รถจักรยานยนต์', act.filter((x) => x.kind === 'moto').length, 'อนุญาตเข้าออก', '#/sec/all?st=active')
        + st('orange', 'hourglass', 'รออนุมัติ', V.filter((x) => x.status === 'pending').length, 'ลงทะเบียนใหม่', '#/sec/all?st=pending')
        + st('teal', 'car', 'แจ้งย้ายรถ', openMoves.length, 'ยังไม่ปิด 14 วัน', '#/sec/move')
      : st('blue', 'car-front', 'รถของฉัน', myCars().filter((x) => x.status !== 'retired').length, 'คัน', '#/sec/my')
        + st('teal', 'car', 'แจ้งย้ายรถ', openMoves.length, 'ที่เกี่ยวกับฉัน', '#/sec/move'));
    page('งานรักษาความปลอดภัย', head2('งานรักษาความปลอดภัย', 'รถเข้าออก · แจ้งย้ายรถ · แผนเผชิญเหตุ',
      `${vehOff() ? '' : `<a class="btn secondary" href="#/sec/my">${icon('car-front', 'i16')}รถของฉัน</a><a class="btn secondary" href="#/sec/move">${icon('car', 'i16')}แจ้งย้ายรถ</a>${S.canVisitors() ? `<a class="btn secondary" href="#/sec/visitors">${icon('user-round-check', 'i16')}ผู้มาติดต่อ</a>` : ''}`}${guard() || !vehOff() ? `<a class="btn ${guard() ? 'blue' : 'secondary'}" href="#/sec/gate">${icon('scan-line', 'i16')}ค้นหาป้ายทะเบียน</a>` : ''}`)
      + `<a class="sos-big" href="#/sec/sos">${icon('siren')}<span><b>แจ้งเหตุฉุกเฉิน</b><small>ไฟไหม้ · บุคคลอันตราย · เหตุอื่น</small></span></a>`
      + (live ? `<a class="notice danger" href="#/sec/i/${esc(live.id)}">${icon('siren', 'i16')}<span>${live.drill ? 'ซ้อม: ' : ''}${esc(INC[live.kind][0])} · ${esc(live.place)} — กดเพื่อรายงาน / ดูศูนย์สั่งการ</span></a>` : '')
      + (commander() && rep.length ? `<div class="notice warn">${icon('bell-ring', 'i16')}<span>มีการแจ้งเหตุรอประกาศ ${rep.length} เรื่อง: ${rep.map((x) => `<a href="#/sec/i/${esc(x.id)}">${esc(INC[x.kind][0])} · ${esc(x.place)}</a>`).join(' · ')}</span></div>` : '')
      + (cards ? `<div class="svc-sts">${cards}</div>` : '')
      + (cl.length && !vehOff() ? `<div class="card"><div class="card-head"><h3>${icon('construction')} ประตูปิดปรับปรุง</h3></div><div class="card-body">${cl.map((g) => `<p><b>${esc(g.name)}</b> · ${esc(fmt(g.closed_from))} – ${esc(fmt(g.closed_to))}${g.alt_gate ? ` · ใช้${esc(gateName(g.alt_gate))}แทน` : ''}${g.closed_note ? ` · ${esc(g.closed_note)}` : ''}</p>`).join('')}
          <a class="btn primary" href="#/sec/my">${icon('qr-code', 'i16')}เปิดบัตรผ่านออนไลน์ของฉัน</a></div></div>` : '')
      + `<div class="card"><div class="card-head"><h3>${icon('history')} เหตุและการซ้อมล่าสุด</h3><a class="btn ghost sm" href="#/sec/incidents">ทั้งหมด</a></div><div class="card-body">${incTable(S.incidents.slice(0, 5))}</div></div>`);
  }

  /* รถของฉัน */
  async function myPage(q) {
    if (vehOff()) return T().render();
    const L = myCars(), cl = closures();
    let passes = [];
    if (cl.length) { try { passes = await rpc('sec_my_passes'); } catch (e) { passes = []; } }
    page('รถของฉัน', head2('รถของฉัน', 'ลงทะเบียนรถเพื่อเข้าออกประตูโรงเรียน ไม้กั้นเปิดอัตโนมัติเมื่อหัวหน้างานอนุมัติ',
      `<button type="button" class="btn primary" data-sv="add">${icon('plus', 'i16')}ลงทะเบียนรถ</button><button type="button" class="btn secondary" data-sv="claim">${icon('user-check', 'i16')}นี่คือรถของฉัน</button>`)
      + (passes.length ? `<div class="card"><div class="card-head"><h3>${icon('qr-code')} บัตรผ่านออนไลน์</h3></div><div class="card-body">
          <p class="muted">${cl.map((g) => `${esc(g.name)} ปิด ${esc(fmt(g.closed_from))} – ${esc(fmt(g.closed_to))}${g.alt_gate ? ` · ใช้${esc(gateName(g.alt_gate))}` : ''}`).join(' · ')} · ให้ รปภ. สแกน QR</p>
          <div class="pass-grid">${passes.map((p) => `<div class="pass-card"><div class="pass-run" aria-hidden="true"></div><div class="pass-head">${icon(p.kind === 'moto' ? 'bike' : 'car-front')}<b>บัตรผ่านชั่วคราว</b><span>${esc(today())}</span></div>
            <div class="pass-qr" data-qr="${esc(p.pass_code)}"></div><div class="pass-plate">${esc(p.plate_text)}</div><div class="muted">${esc(p.province)}${p.sticker_no ? ` · สติกเกอร์ ${esc(KIND[p.kind])} เลขที่ ${esc(p.sticker_no)}` : ''}</div>
            <div class="pass-name">${esc(p.owner_name || '')}${p.dept ? ` · ${esc(p.dept)}` : ''}</div></div>`).join('')}</div></div></div>` : '')
      + `<div class="card"><div class="card-body">${L.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>ทะเบียน</th><th>ประเภท</th><th>สติกเกอร์</th><th>สถานะ</th><th></th></tr></thead><tbody>
          ${L.map((x) => `<tr><td><b>${esc(x.plate_text)}</b><div class="muted small">${esc(x.province)}</div>${x.owner_name ? `<div class="muted small">ครู: ${esc(x.owner_name)}</div>` : ''}</td><td>${esc(KIND[x.kind])}</td><td>${esc(x.sticker_no || '-')}</td>
            <td>${x.owner_user === me() ? badge(VST, x.status) : '<span class="badge b-warning">รอยืนยันเจ้าของ</span>'}${x.decide_note && x.owner_user === me() ? `<div class="muted small">${esc(x.decide_note)}</div>` : ''}</td>
            <td><div class="row-acts">${x.owner_user === me() && x.status === 'pending' ? `<button type="button" class="btn secondary sm" data-sv="edit" data-id="${esc(x.id)}">${icon('pencil', 'i16')}แก้ไข</button>` : ''}
              ${x.owner_user === me() && ['pending', 'active'].includes(x.status) ? `<button type="button" class="btn ghost sm" data-sv="drop" data-id="${esc(x.id)}">${icon('x', 'i16')}เลิกใช้</button>` : ''}</div></td></tr>`).join('')}
        </tbody></table></div>` : UI.empty('ยังไม่มีรถที่ลงทะเบียน · ถ้าเคยขอสติกเกอร์แล้ว กด "นี่คือรถของฉัน"', 'car-front')}</div></div>`);
    bindMy();
    // home tile "ลงทะเบียนรถ" opens the form at once (owner, 22 Dec 2026); the address drops ?add=1 so a redraw does not open it again
    if (q && q.get && q.get('add') === '1') { history.replaceState(null, '', '#/sec/my'); const b = document.querySelector('[data-sv="add"]'); if (b) b.click(); }
    if (passes.length) drawQrs();
  }
  async function drawQrs() {
    const els = [...document.querySelectorAll('[data-qr]')];
    if (!els.length) return;
    try { await loadQr(); } catch (e) { els.forEach((el) => { el.textContent = 'สร้าง QR ไม่สำเร็จ'; }); return; }
    const base = location.href.split('#')[0];
    els.forEach((el) => { const q = window.qrcode(0, 'M'); q.addData(base + '#/sec/pass/' + el.dataset.qr); q.make(); el.innerHTML = q.createSvgTag({ cellSize: 5, margin: 2, scalable: true }); });
  }
  let qrP = null;
  const loadQr = () => qrP || (qrP = new Promise((ok, no) => {
    if (window.qrcode) return ok();
    const s = document.createElement('script'); s.src = 'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.min.js'; s.integrity = 'sha384-lQXOAyZwHXE55JFyrOMB7nY2Wv+m5ZWNtJcHrd1rceRQXAYNLak8ukN5TjBTcIwz'; s.crossOrigin = 'anonymous'; s.onload = ok; s.onerror = () => { qrP = null; no(); };
    document.head.appendChild(s);
  }));
  function carForm(x) {
    return `<div class="form-grid"><div class="field"><label>ประเภทรถ <span class="req">*</span></label><div class="chips">${Object.entries(KIND).map(([k, l]) => `<label class="chip"><input type="radio" name="kind" value="${k}" required ${(x ? x.kind : 'car') === k ? 'checked' : ''}> ${esc(l)}</label>`).join('')}</div></div>
      <div class="field"><label>ทะเบียนรถ <span class="req">*</span></label><input class="input" name="plate" required maxlength="20" value="${esc(x ? x.plate_text : '')}" placeholder="1กข 1234">${plateHint}</div>
      <div class="field"><label>จังหวัด <span class="req">*</span></label>${provSel('province', x ? x.province : 'ปทุมธานี', true)}</div>
      ${(() => { const free = !!(x && !x.owner_user), nm = x ? x.owner_name || '' : ((window.Store && Store.profile && (Store.profile.name || Store.profile.email)) || '');
        return `<div class="field"><label>ชื่อครู (ผู้ใช้รถ)${free ? ' <span class="req">*</span>' : ''}</label><input class="input${free ? '' : ' locked'}" name="owner_name" ${free ? 'required minlength="2"' : 'readonly'} maxlength="100" value="${esc(nm)}" placeholder="ชื่อ - นามสกุล ครู"><div class="muted small">${free ? 'ใส่ชื่อครูให้ตรงกับชื่อในระบบ เพื่อผูกรถกับครู ไม่ต้องเป็นชื่อเจ้าของตามทะเบียนรถ' : 'ใช้ชื่อครูตามบัญชีในระบบ (ผูกรถกับครู) ไม่ต้องเป็นชื่อเจ้าของตามทะเบียนรถ'}</div></div>`; })()}
      ${(() => { const D = T().DEPTS || [], cur = x ? x.dept || '' : ''; // same list as แจ้งซ่อม (owner, 20 Dec 2026); an old typed value stays selectable
        return `<div class="field"><label>ฝ่าย / กลุ่มสาระ</label><select class="select" name="dept"><option value="">— เลือก —</option>${(cur && !D.includes(cur) ? [cur, ...D] : D).map((o) => `<option value="${esc(o)}" ${o === cur ? 'selected' : ''}>${esc(o)}</option>`).join('')}</select></div>`; })()}
      <div class="field"><label>เบอร์โทร <span class="req">*</span></label><input class="input" name="phone" required ${UI.numAttrs ? UI.numAttrs('phone') : 'inputmode="numeric" maxlength="10"'} value="${esc(x ? x.phone || '' : '')}" placeholder="08xxxxxxxx"><div class="muted small">ให้ รปภ. โทรแจ้งย้ายรถได้ เห็นเฉพาะคุณและเจ้าหน้าที่รักษาความปลอดภัย</div></div>
      <div class="field full"><label>หมายเหตุ (สี / ยี่ห้อ)</label><input class="input" name="note" maxlength="300" value="${esc(x ? x.note || '' : '')}"></div></div>`;
  }
  const saveCar = async (v, x) => {
    if (!plateOk(norm(v.plate))) throw new Error('ทะเบียนรถไม่ถูกต้อง เช่น 1กข 1234');
    if (!phoneOf(v.phone)) throw new Error('เบอร์โทรต้องเป็นตัวเลข 10 หลัก ขึ้นต้นด้วย 0');
    await rpc('sec_vehicle_save', { p: { id: x ? x.id : null, kind: v.kind, plate: v.plate.trim(), province: v.province, owner_name: (v.owner_name || '').trim(), dept: v.dept, note: v.note, phone: phoneOf(v.phone) } });
    await S.loadList();
    T().render();
  };
  function bindMy() {
    document.querySelectorAll('[data-sv]').forEach((b) => b.addEventListener('click', () => {
      const a = b.dataset.sv, x = S.vehicles.find((r) => r.id === b.dataset.id);
      if (a === 'add' || a === 'edit') return UI.dialog({ title: a === 'add' ? 'ลงทะเบียนรถ' : 'แก้ไขรถ ' + x.plate_text, submitLabel: a === 'add' ? 'ส่งขออนุมัติ' : 'บันทึก', body: carForm(x), onSubmit: (v) => saveCar(v, x) });
      if (a === 'drop') return UI.confirm(`เลิกใช้รถ ${x.plate_text}? ไม้กั้นจะไม่เปิดให้รถคันนี้อีก`, { title: 'เลิกใช้รถ', ok: 'เลิกใช้', tone: 'danger', run: async () => { await rpc('sec_vehicle_drop', { p_id: x.id }); await S.loadList(); T().render(); } });
      if (a === 'claim') return UI.dialog({ title: 'นี่คือรถของฉัน', submitLabel: 'ขอยืนยัน',
        body: `<p class="muted">รถที่ขอสติกเกอร์ไว้ก่อนมีระบบอยู่ในฐานข้อมูลแล้ว ใส่ทะเบียน หัวหน้างานจะตรวจแล้วยืนยันให้เป็นรถของคุณ</p><div class="form-grid">
          <div class="field"><label>ทะเบียนรถ <span class="req">*</span></label><input class="input" name="plate" required maxlength="20">${plateHint}</div><div class="field"><label>จังหวัด <span class="req">*</span></label>${provSel('province', 'ปทุมธานี', true)}</div>
          <div class="field"><label>เบอร์โทร <span class="req">*</span></label><input class="input" name="phone" required ${UI.numAttrs ? UI.numAttrs('phone') : 'inputmode="numeric" maxlength="10"'} placeholder="08xxxxxxxx"><div class="muted small">ให้ รปภ. โทรแจ้งย้ายรถได้ เห็นเฉพาะคุณและเจ้าหน้าที่รักษาความปลอดภัย</div></div></div>`,
        onSubmit: async (v) => {
          if (!phoneOf(v.phone)) throw new Error('เบอร์โทรต้องเป็นตัวเลข 10 หลัก ขึ้นต้นด้วย 0');
          const r = await rpc('sec_vehicle_claim', { p_plate: v.plate, p_province: v.province, p_phone: phoneOf(v.phone) });
          const msg = { ok: 'ส่งให้หัวหน้างานยืนยันแล้ว', mine: 'รถคันนี้เป็นของคุณอยู่แล้ว · บันทึกเบอร์โทรแล้ว', owned: 'รถคันนี้มีเจ้าของในระบบแล้ว ติดต่อหัวหน้างานรักษาความปลอดภัย', claimed: 'มีผู้ขอยืนยันรถคันนี้อยู่แล้ว', not_found: 'ไม่พบทะเบียนนี้ ใช้ "ลงทะเบียนรถ" แทน' }[r] || r;
          UI.toast(msg); await S.loadList(); T().render(); return r === "ok" ? undefined : false;
        } });
    }));
  }

  /* รถทั้งหมด (head+ / executive read) */
  function allPage(q) {
    const f = q.get('st') || 'pending', s = (q.get('q') || '').trim(), n = norm(s);
    let L = S.vehicles;
    if (f === 'claim') L = L.filter((x) => x.claim_user); else if (f !== 'all') L = L.filter((x) => x.status === f);
    if (s) L = L.filter((x) => (n && x.plate_norm.includes(n)) || [x.owner_name, x.dept, x.province, x.phone, String(x.sticker_no || '')].some((v) => String(v || '').includes(s)));
    const cnt = (k) => (k === 'claim' ? S.vehicles.filter((x) => x.claim_user).length : k === 'all' ? S.vehicles.length : S.vehicles.filter((x) => x.status === k).length);
    const tabs = [['pending', 'รออนุมัติ'], ['claim', 'ขอยืนยันเจ้าของ'], ['active', 'อนุญาต'], ['suspended', 'ระงับ'], ['all', 'ทั้งหมด']];
    page('รถทั้งหมด', head2('รถทั้งหมด', 'ฐานข้อมูลรถ ป้ายทะเบียน และสติกเกอร์ของบุคลากร', (admin() ? `<a class="btn green" href="#/sec/admin?tab=import">${icon('file-up', 'i16')}นำเข้า</a>` : '')
      + (head() ? `<button type="button" class="btn blue" id="sa-phone">${icon('download', 'i16')}ตรวจเบอร์โทร</button>` : ''))
      + `<div class="tabs">${tabs.map(([k, l]) => `<button type="button" class="${f === k ? 'active' : ''}" data-href="#/sec/all?st=${k}">${esc(l)} (${cnt(k)})</button>`).join('')}</div>
      <form class="toolbar" id="sa-f"><input class="input" name="q" value="${esc(s)}" placeholder="ค้นหาทะเบียน ชื่อ ฝ่าย เลขสติกเกอร์"><button class="btn secondary">${icon('search', 'i16')}ค้นหา</button></form>
      <div class="card"><div class="card-body">${L.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>ทะเบียน</th><th>ประเภท</th><th>สติกเกอร์</th><th>ครู</th><th>สถานะ</th><th></th></tr></thead><tbody>
        ${L.slice(0, 1000).map((x) => `<tr><td><b>${esc(x.plate_text)}</b><div class="muted small">${esc(x.province)}</div></td><td>${esc(KIND[x.kind])}</td><td>${esc(x.sticker_no || '-')}</td>
          <td>${esc(x.owner_name || '-')}${x.dept ? `<div class="muted small">${esc(x.dept)}</div>` : ''}${telHtml(x.phone)}${x.claim_user ? `<div class="small"><span class="badge b-warning">ขอยืนยัน: ${esc(x.claim_name || '')}</span></div>${telHtml(x.claim_phone)}` : ''}${!x.owner_user && !x.claim_user ? '<div class="muted small">ยังไม่ผูกบัญชี</div>' : ''}</td>
          <td>${badge(VST, x.status)}${x.decide_note ? `<div class="muted small">${esc(x.decide_note)}</div>` : ''}</td>
          <td><div class="row-acts">${head() ? acts(x) : ''}</div></td></tr>`).join('')}</tbody></table></div>` : UI.empty('ไม่มีรายการ', 'car')}</div></div>`);
    document.querySelector('#sa-f').addEventListener('submit', (e) => { e.preventDefault(); location.hash = `#/sec/all?st=${f}&q=${encodeURIComponent(e.target.q.value.trim())}`; });
    document.querySelectorAll('[data-dc]').forEach((b) => b.addEventListener('click', () => decide(S.vehicles.find((r) => r.id === b.dataset.id), b.dataset.dc)));
    const pb = document.querySelector('#sa-phone'); if (pb) pb.addEventListener('click', phoneCheck);
  }
  /* phone check for the head / admin (owner, 23 Dec 2026): CSV of live cars without a phone, and of numbers used by more than one car (same data the page already shows) */
  S.phoneSets = (list) => {
    const live = list.filter((x) => !['retired', 'rejected'].includes(x.status));
    const none = live.filter((x) => !x.phone);
    const by = new Map(); live.filter((x) => x.phone).forEach((x) => by.set(x.phone, [...(by.get(x.phone) || []), x]));
    const shared = [...by.values()].filter((g) => g.length > 1);
    const names = (g) => new Set(g.map((x) => String(x.owner_name || '').replace(/\s+/g, ''))).size;
    return { live: live.length, none, shared, diff: shared.filter((g) => names(g) > 1).length, names };
  };
  function phoneCheck() {
    const r = S.phoneSets(S.vehicles);
    const csv = (name, head, L) => UI.download(name, '\ufeff' + head + '\n' + L.map((row) => row.map((v) => `"${String(v == null ? '' : v).replace(/"/g, '""')}"`).join(',')).join('\n'));
    const st = (x) => (VST[x.status] || [x.status])[0];
    const sharedN = r.shared.reduce((a, g) => a + g.length, 0);
    UI.dialog({ title: 'ตรวจเบอร์โทรรถ', footer: '<button type="button" class="btn ghost" data-close>ปิด</button>',
      body: `<p class="muted">นับเฉพาะรถที่ยังใช้งาน (ไม่รวมเลิกใช้ / ไม่อนุมัติ) ${esc(r.live)} คัน · ไฟล์มีชื่อและเบอร์ของบุคลากร ใช้ภายในงานเท่านั้น</p>
        <div class="tbl-wrap"><table class="tbl" data-no-page><tbody>
          <tr><td>ยังไม่มีเบอร์โทร</td><td><b>${esc(r.none.length)}</b> คัน</td><td><button type="button" class="btn blue" data-pc="none"${r.none.length ? '' : ' disabled'}>${icon('download', 'i16')}CSV</button></td></tr>
          <tr><td>เบอร์เดียวใช้หลายคัน${r.diff ? `<div class="muted small">ชื่อเจ้าของไม่ตรงกัน ${esc(r.diff)} เบอร์</div>` : ''}</td><td><b>${esc(r.shared.length)}</b> เบอร์ (${esc(sharedN)} คัน)</td><td><button type="button" class="btn blue" data-pc="shared"${r.shared.length ? '' : ' disabled'}>${icon('download', 'i16')}CSV</button></td></tr>
        </tbody></table></div>` });
    document.querySelectorAll('[data-pc]').forEach((b) => b.addEventListener('click', () => {
      if (b.dataset.pc === 'none') csv('รถที่ยังไม่มีเบอร์โทร.csv', 'ทะเบียน,จังหวัด,ประเภท,สติกเกอร์,ครู,ฝ่าย,สถานะ,ผูกบัญชีแล้ว',
        r.none.map((x) => [x.plate_text, x.province, KIND[x.kind], x.sticker_no || '', x.owner_name || '', x.dept || '', st(x), x.owner_user ? 'ใช่' : 'ไม่']));
      else csv('เบอร์ที่ใช้หลายคัน.csv', 'เบอร์โทร,ชื่อเจ้าของไม่ตรงกัน,ทะเบียน,จังหวัด,ครู,ฝ่าย,สถานะ',
        r.shared.flatMap((g) => g.map((x) => [x.phone, r.names(g) > 1 ? 'ใช่' : '', x.plate_text, x.province, x.owner_name || '', x.dept || '', st(x)])));
    }));
  }
  const acts = (x) => {
    const b = (a, l, cls, ic) => `<button type="button" class="btn ${cls} sm" data-dc="${a}" data-id="${esc(x.id)}">${icon(ic, 'i16')}${esc(l)}</button>`;
    return (x.status === 'pending' ? b('approve', 'อนุมัติ', 'green', 'check') + b('reject', 'ไม่อนุมัติ', 'ghost', 'x') : '')
      + (x.status === 'active' ? b('suspend', 'ระงับ', 'ghost', 'ban') : '') + (x.status === 'suspended' ? b('restore', 'คืนสิทธิ์', 'secondary', 'rotate-ccw') : '')
      + (x.claim_user ? b('claim_ok', 'ยืนยันเจ้าของ', 'blue', 'user-check') + b('claim_no', 'ไม่ใช่', 'ghost', 'user-x') : '');
  };
  function decide(x, a) {
    const need = ['reject', 'suspend'].includes(a);
    const L = { approve: 'อนุมัติรถ', reject: 'ไม่อนุมัติ', suspend: 'ระงับสิทธิ์', restore: 'คืนสิทธิ์', claim_ok: 'ยืนยันเจ้าของรถ', claim_no: 'ไม่ยืนยันเจ้าของ' }[a];
    UI.dialog({ title: `${L} ${x.plate_text}`, submitLabel: L, submitClass: need ? 'accent' : 'primary',
      body: `<p class="muted">${esc(x.plate_text)} ${esc(x.province)} · ${esc(KIND[x.kind])} · ${esc(a.startsWith('claim') ? x.claim_name || '' : x.owner_name || '')}</p>
        <div class="field full"><label>${need ? 'เหตุผล <span class="req">*</span>' : 'หมายเหตุ (ไม่บังคับ)'}</label><textarea class="input" name="note" rows="2" maxlength="300" ${need ? 'required minlength="3"' : ''}></textarea></div>`,
      onSubmit: async (v) => { await rpc('sec_vehicle_decide', { p_id: x.id, p_action: a, p_note: v.note }); await S.loadList(); T().render(); } });
  }

  /* แจ้งย้ายรถ */
  function movePage(q) {
    if (vehOff()) return T().render();
    const mine = myCarIds();
    const L = S.moves;
    const row = (m) => `<tr><td><b>${esc(m.plate_text || m.plate_norm)}</b><div class="muted small">${esc(fmt(m.at))}</div></td><td>${esc(m.place || '')}${m.note ? `<div class="muted small">${esc(m.note)}</div>` : ''}</td>
      <td>${badge(MST, m.status)}${m.to_guard ? '<div class="muted small">ส่งถึง รปภ.</div>' : ''}</td><td>${mine.has(m.vehicle_id) ? 'รถของฉัน' : m.by_user === me() ? 'ฉันแจ้ง' : esc(m.by_name || '')}</td>
      <td><a class="btn secondary sm" href="#/sec/move/${esc(m.id)}">${icon('arrow-right', 'i16')}เปิด</a></td></tr>`;
    page('แจ้งย้ายรถ', head2('แจ้งย้ายรถ', 'รถจอดขวาง? ใส่ทะเบียน ระบบแจ้งเจ้าของรถให้ (ผู้แจ้งไม่เห็นชื่อ / เบอร์เจ้าของ) · ไม่เกิน 5 ครั้งต่อชั่วโมง')
      + `<form class="card" id="mv-f"><div class="card-body form-grid">
        <div class="field"><label>ทะเบียนรถ <span class="req">*</span></label><input class="input" name="plate" required maxlength="20" value="${esc(q.get('p') || '')}">${plateHint}</div>
        <div class="field"><label>จังหวัด</label>${provSel('province', '', false)}</div>
        <div class="field"><label>บริเวณที่จอด <span class="req">*</span></label><input class="input" name="place" required maxlength="100" placeholder="หน้าอาคาร 3 ข้างโรงอาหาร"></div>
        <div class="field"><label>หมายเหตุ</label><input class="input" name="note" maxlength="200" placeholder="จอดขวางทางออก"></div>
        <div class="field full"><label>รูปรถ / บริเวณที่จอดขวาง <span class="req">*</span></label><input class="input" type="file" name="photo" accept="image/*" capture="environment" required>
          <img id="mv-pv" alt="" hidden style="display:block;max-width:100%;max-height:240px;margin-top:8px;border-radius:12px">
          <div class="muted small">รูปส่งถึงเจ้าของรถและหัวหน้างานรักษาความปลอดภัย</div></div>
        <div class="field full"><button class="btn primary" type="submit">${icon('send', 'i16')}แจ้งเจ้าของรถ</button></div></div></form>
      <div class="card"><div class="card-head"><h3>${icon('list')} คำขอย้ายรถ 14 วันล่าสุด</h3></div><div class="card-body">${L.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>ทะเบียน</th><th>บริเวณ</th><th>สถานะ</th><th>เกี่ยวกับ</th><th></th></tr></thead><tbody>${L.map(row).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีคำขอ', 'car')}</div></div>`);
    const f = document.querySelector('#mv-f');
    f.photo.addEventListener('change', () => { const pv = document.querySelector('#mv-pv'), fl = f.photo.files[0]; if (pv.src) URL.revokeObjectURL(pv.src); pv.hidden = !fl; if (fl) pv.src = URL.createObjectURL(fl); });
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      if (!f.checkValidity()) return f.reportValidity();
      if (!plateOk(norm(f.plate.value))) return UI.toast('ทะเบียนรถไม่ถูกต้อง');
      const file = f.photo.files[0];
      if (!file) return UI.toast('ถ่ายรูปรถหรือบริเวณที่จอดขวางก่อนส่ง');
      const b = f.querySelector('button[type=submit]'); b.disabled = true;
      try {
        // photo first (sec-files/<new id>/move-*.jpg), then the request with the same id — the database checks the file is ours
        const id = crypto.randomUUID(), path = `${id}/move-${Date.now()}.jpg`;
        const blob = await UI.shrinkImage(file, 1280, 0.82);
        const up = await sb().storage.from('sec-files').upload(path, blob, { contentType: 'image/jpeg' });
        if (up.error) throw up.error;
        const r = await rpc('sec_move_request', { p: { id, photo: path, plate: f.plate.value, province: f.province.value, place: f.place.value, note: f.note.value } });
        UI.toast(r === 'found' ? 'ส่งแจ้งเตือนถึงเจ้าของรถแล้ว' : 'ไม่พบทะเบียนนี้ในระบบ ส่งให้ รปภ. ช่วยตามแล้ว', 'success');
        await S.loadList(); T().render();
      } catch (err) { UI.toast(err.message); b.disabled = false; }
    });
  }
  function moveDetail(id) {
    const m = S.moves.find((r) => r.id === id);
    if (!m) return page('แจ้งย้ายรถ', `<div class="card"><div class="card-body">${UI.empty('ไม่พบคำขอนี้ หรือคุณไม่มีสิทธิ์ดู', 'search-x')}</div></div>`);
    const owner = myCarIds().has(m.vehicle_id), open = ['open', 'coming'].includes(m.status);
    const btns = [];
    if (open && (owner || guard()) && m.status === 'open') btns.push(`<button type="button" class="btn blue" data-mv="coming">${icon('footprints', 'i16')}กำลังไป</button>`);
    if (open && (owner || guard())) btns.push(`<button type="button" class="btn green" data-mv="done">${icon('check', 'i16')}ย้ายแล้ว</button>`);
    if (open && (m.by_user === me() || head())) btns.push(`<button type="button" class="btn ghost" data-mv="cancel">${icon('x', 'i16')}ยกเลิกคำขอ</button>`);
    page('แจ้งย้ายรถ', `<div class="card"><div class="card-body move-card">${icon('car')}<div><h2>${esc(m.plate_text || m.plate_norm)}</h2><p>${esc(m.place || '')}</p>${m.note ? `<p class="muted">${esc(m.note)}</p>` : ''}
      <p>${badge(MST, m.status)} <span class="muted small">แจ้งเมื่อ ${esc(fmt(m.at))}${m.ack_at ? ` · ตอบรับ ${esc(bkkTime(m.ack_at))}` : ''}${m.done_at ? ` · ปิด ${esc(bkkTime(m.done_at))}` : ''}</span></p>
      ${m.photo ? `<p>${UI.picImg('sec-files', m.photo, 'alt="รูปรถ / บริเวณที่จอด" class="mv-pic"')}</p>` : ''}
      ${m.to_guard ? '<p class="muted small">ไม่พบเจ้าของในระบบ ส่งให้ รปภ. / หัวหน้างานช่วยตาม</p>' : ''}</div></div>
      ${btns.length ? `<div class="card-body actions" style="flex-wrap:wrap">${btns.join('')}</div>` : ''}</div>`);
    document.querySelectorAll('[data-mv]').forEach((b) => b.addEventListener('click', async () => {
      b.disabled = true;
      try { await rpc('sec_move_action', { p_id: id, p_action: b.dataset.mv }); UI.toast('บันทึกแล้ว ผู้แจ้งได้รับแจ้งเตือน', 'success'); await S.loadList(); T().render(); }
      catch (e) { UI.toast(e.message); b.disabled = false; }
    }));
  }

  /* ป้อมยาม for every teacher (owner, 20 Dec 2026: "แสดงเมนูป้อมยามให้ครูใช้งานทั่วไปเห็นด้วย เพื่อค้นหารถครูในโรงเรียนได้"):
     search only, through sec_find (approved cars: plate, teacher, dept, sticker — no photo, no gate log); a hit can be sent to แจ้งย้ายรถ */
  let lastFind = null;
  function findPage(q) {
    const res = lastFind;
    const rows = res ? res.rows || [] : [];
    page('ค้นหาป้ายทะเบียน', head2('ค้นหาป้ายทะเบียน', 'พิมพ์ทะเบียนอย่างน้อย 3 ตัว เพื่อดูว่าเป็นรถของครูท่านใด · แสดงเฉพาะรถที่อนุมัติแล้ว')
      + `<form class="card gate-f" id="fd-f"><div class="card-body"><div class="gate-row">
        <input class="input gate-in" name="plate" maxlength="20" placeholder="ป้ายทะเบียน เช่น 1กข1234" autocomplete="off" value="${esc(res ? res.q : q.get('p') || '')}"><button class="btn primary" type="submit">${icon('search', 'i16')}ค้นหา</button></div>${plateHint}</div></form>
      ${res ? `<div class="card"><div class="card-head"><h3>${icon('car-front')} ผลการค้นหา "${esc(res.q)}"</h3></div><div class="card-body">${rows.length
        ? rows.map((r) => `<div class="hm-row"><span class="grow"><b>${esc(r.plate_text)}</b> ${esc(r.province || '')} · ${esc(KIND[r.kind] || '')}${r.sticker_no ? ` · สติกเกอร์ ${esc(r.sticker_no)}` : ''}<small>ครู: ${esc(r.owner_name || '-')}${r.dept ? ` · ${esc(r.dept)}` : ''}</small></span>${vehOff() ? '' : `<a class="btn secondary sm" href="#/sec/move?p=${encodeURIComponent(r.plate_text || '')}">${icon('car', 'i16')}แจ้งย้ายรถ</a>`}</div>`).join('')
        : UI.empty('ไม่พบรถที่ลงทะเบียนไว้', 'search-x')}</div></div>` : ''}`);
    const f = document.querySelector('#fd-f');
    if (!res) f.plate.focus();
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const p = f.plate.value.trim();
      if (norm(p).length < 3) return UI.toast('พิมพ์ทะเบียนอย่างน้อย 3 ตัว');
      const b = f.querySelector('button[type=submit]'); b.disabled = true;
      try { lastFind = { q: p, rows: await rpc('sec_find', { p_plate: p }) }; } catch (err) { b.disabled = false; return UI.toast(err.message); }
      findPage(q);
    });
  }

  /* ป้อมยาม (tablet) */
  let lastLook = null;
  function gatePage(q) {
    const gate = q.get('g') || localStorage.getItem('sec-gate') || (S.gates[0] && S.gates[0].code) || '';
    const toGuard = S.moves.filter((m) => m.to_guard && ['open', 'coming'].includes(m.status));
    const res = lastLook;
    page('ค้นหาป้ายทะเบียน', head2('ค้นหาป้ายทะเบียน', 'ค้นป้ายทะเบียน · บันทึกเข้าออกเมื่อกล้องอ่านไม่ได้ · สแกน QR บัตรผ่านด้วยกล้องแท็บเล็ต')
      + `<form class="card gate-f" id="gt-f"><div class="card-body"><div class="gate-row"><select class="input" name="gate" aria-label="ประตู">${S.gates.filter((g) => g.active).map((g) => `<option value="${esc(g.code)}" ${g.code === gate ? 'selected' : ''}>${esc(g.name)}</option>`).join('')}</select>
        <input class="input gate-in" name="plate" maxlength="20" placeholder="ป้ายทะเบียน เช่น 1กข1234" autocomplete="off" value="${esc(res ? res.q : '')}"><button class="btn primary" type="submit">${icon('search', 'i16')}ค้นหา</button></div></div></form>
      ${res ? lookHtml(res) : ''}
      ${gateTools(gate)}
      ${toGuard.length ? `<div class="card"><div class="card-head"><h3>${icon('car')} คำขอให้ช่วยตามเจ้าของรถ</h3></div><div class="card-body">${toGuard.map((m) => `<a class="hm-row" href="#/sec/move/${esc(m.id)}"><span class="grow"><b>${esc(m.plate_text || m.plate_norm)}</b> · ${esc(m.place || '')}</span>${badge(MST, m.status)}</a>`).join('')}</div></div>` : ''}`);
    const f = document.querySelector('#gt-f');
    f.gate.addEventListener('change', () => localStorage.setItem('sec-gate', f.gate.value));
    if (!res) f.plate.focus();
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const p = f.plate.value.trim();
      if (norm(p).length < 2) return UI.toast('พิมพ์ป้ายอย่างน้อย 2 ตัว');
      try { lastLook = { q: p, rows: await rpc('sec_lookup', { p_plate: p, p_province: null }) }; } catch (err) { return UI.toast(err.message); }
      gatePage(q);
    });
    document.querySelectorAll('[data-log]').forEach((b) => b.addEventListener('click', async () => {
      b.disabled = true;
      try {
        const r = await rpc('sec_gate_log', { p_vehicle: b.dataset.id || null, p_plate: res ? res.q : '', p_province: null, p_gate: f.gate.value, p_dir: b.dataset.log });
        UI.toast(`บันทึก${b.dataset.log === 'in' ? 'เข้า' : 'ออก'}แล้ว · ${r === 'allow' ? 'อนุญาต' : 'ไม่อนุญาต'}`, r === 'allow' ? 'success' : 'error');
        lastLook = null; gatePage(q);
      } catch (err) { UI.toast(err.message); b.disabled = false; }
    }));
    bindGateTools(f);
  }
  const tone = (s) => (s === 'active' ? 'ok' : s === 'pending' ? 'wait' : 'no');
  function lookHtml(res) {
    const rows = res.rows || [];
    // in / out buttons only on guard accounts (owner, 20 Dec 2026); the database refuses everyone else (sec_gate_log → sec_has('guard'))
    const logBtns = (id) => !S.isGuardDevice() ? '<p class="muted small">ดูข้อมูลอย่างเดียว · บันทึกเข้า-ออกได้เฉพาะบัญชี รปภ. ที่ได้รับสิทธิ์</p>' : `<div class="gate-log"><button type="button" class="btn blue" data-log="in" data-id="${esc(id || '')}">${icon('log-in', 'i16')}บันทึกเข้า</button><button type="button" class="btn secondary" data-log="out" data-id="${esc(id || '')}">${icon('log-out', 'i16')}บันทึกออก</button></div>`;
    if (!rows.length) return `<div class="gate-res no"><div class="gr-big">${icon('octagon-x')} ไม่พบในระบบ</div><p>${esc(res.q)} · ไม่อนุญาตเข้าอัตโนมัติ ตรวจบัตร / ติดต่อผู้ที่มาพบ</p>${logBtns('')}${guard() ? `<button type="button" class="btn amber" data-visit="${esc(res.q)}">${icon('user-round-plus', 'i16')}บันทึกเป็นผู้มาติดต่อ</button>` : ''}</div>`;
    return rows.map((x) => `<div class="gate-res ${tone(x.status)}"><div class="gr-pic">${x.photo ? UI.picImg('sec-files', x.photo, 'alt=""') : icon(x.kind === 'moto' ? 'bike' : 'car-front')}</div>
      <div class="grow"><div class="gr-big">${esc(x.plate_text)} <small>${esc(x.province)}</small></div><p>${badge(VST, x.status)} ${esc(KIND[x.kind])}${x.sticker_no ? ` · สติกเกอร์ ${esc(x.sticker_no)}` : ''}</p>
      <p><b>${esc(x.owner_name || '-')}</b>${x.dept ? ` · ${esc(x.dept)}` : ''}</p>${telHtml(x.phone)}${logBtns(x.id)}</div></div>`).join('');
  }


  /* ผู้มาติดต่อ + ไม้กั้นชำรุด + ช่องรับเครื่องยิง QR (owner, 21 Dec 2026: "รถที่ไม่ได้ลงทะเบียน มาติดต่อราชการ … บันทึกเข้าออกได้" ·
     "สติกเกอร์ออนไลน์ หรือโค้ด ใช้เมื่อไม้กั้นชำรุด" · คอมพิวเตอร์ที่ป้อมแทนแท็บเล็ต). Rules live in sec_visitor_save / sec_visitor_out /
     sec_gate_broken / sec_gate_open (guards + heads); visitors are read only here (RLS: security, executives, the teacher being met). */
  const VCOLS = 'id,plate_text,province,kind,visitor_name,phone,meet_name,meet_user,purpose,photo,gate,in_at,valid_from,valid_until,out_at,out_by_name,by_user,by_name,booked,arrived_at,cancelled_at';
  const dayStart = (d) => new Date(`${d}T00:00:00+07:00`).toISOString();
  const gateLive = (g) => !!(g && g.closed_to && new Date(g.closed_to) > new Date() && new Date(g.closed_from) <= new Date());
  // a booking (owner, 23 Dec 2026: "แจ้งเลขทะเบียนมาล่วงหน้า" · เผื่อก่อน 30 หลัง 60 นาที) is stored with valid_from = start − 30 min, valid_until = end + 60 min
  const BOOK_BEFORE = 30, BOOK_AFTER = 60;
  const bookStart = (v) => new Date(new Date(v.valid_from).getTime() + BOOK_BEFORE * 6e4), bookEnd = (v) => new Date(new Date(v.valid_until).getTime() - BOOK_AFTER * 6e4);
  const bkkDate = (d) => new Intl.DateTimeFormat('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short' }).format(new Date(d));
  const visitState = (v) => {
    const now = new Date();
    if (v.cancelled_at) return ['ยกเลิกนัด', 'b-neutral'];
    if (v.out_at) return ['ออกแล้ว ' + bkkTime(v.out_at), 'b-neutral'];
    if (v.booked && !v.arrived_at) return now < new Date(v.valid_from) ? ['นัดไว้', 'b-info'] : now <= new Date(v.valid_until) ? ['รอมาถึง', 'b-warning'] : ['ไม่ได้มาตามนัด', 'b-neutral'];
    return new Date(v.valid_until) < now ? ['เกินเวลาที่อนุญาต', 'b-danger'] : ['อยู่ในโรงเรียน', 'b-success'];
  };
  const canCancel = (v) => v.booked && !v.arrived_at && !v.out_at && (v.by_user === me() || head());
  const visitRow = (v, canOut) => {
    const st = visitState(v);
    const when = v.booked
      ? `${esc(bkkDate(bookStart(v)))} ${esc(bkkTime(bookStart(v)))} – ${esc(bkkTime(bookEnd(v)))}<div class="muted small">ไม้กั้นเปิด ${esc(bkkTime(v.valid_from))} – ${esc(bkkTime(v.valid_until))}</div>`
      : `${esc(bkkTime(v.in_at))} – ${esc(bkkTime(v.valid_until))}`;
    return `<tr><td><b>${esc(v.plate_text)}</b><div class="muted small">${esc(v.province || '')} · ${esc(KIND[v.kind] || '')}</div>${v.booked ? '<div><span class="badge b-navy">นัดล่วงหน้า</span></div>' : ''}</td>
      <td>${esc(v.visitor_name)}${v.phone ? `<div class="muted small">${esc(v.phone)}</div>` : ''}</td>
      <td>${esc(v.purpose)}${v.meet_name ? `<div class="muted small">${v.booked ? 'นัดโดย' : 'พบ'}: ${esc(v.meet_name)}</div>` : ''}</td>
      <td>${when}<div><span class="badge ${st[1]}">${esc(st[0])}</span></div></td>
      <td>${v.photo ? UI.picImg('sec-files', v.photo, 'alt="รูปผู้มาติดต่อ" class="vis-pic"') : ''}${canOut && !v.out_at && (!v.booked || v.arrived_at) ? `<button type="button" class="btn secondary" data-vout="${esc(v.id)}">${icon('log-out', 'i16')}บันทึกออก</button>` : ''}${canCancel(v) ? `<button type="button" class="btn ghost" data-vcancel="${esc(v.id)}">${icon('x', 'i16')}ยกเลิกนัด</button>` : ''}</td></tr>`;
  };
  const visitTable = (L, canOut, empty) => (L.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>ทะเบียน</th><th>ผู้มาติดต่อ</th><th>เรื่อง / มาพบ</th><th>เวลา</th><th></th></tr></thead><tbody>${L.map((v) => visitRow(v, canOut)).join('')}</tbody></table></div>`
    : UI.empty(empty || 'ยังไม่มีผู้มาติดต่อ', 'user-round-check'));
  async function loadVisitors(from, to, openToo) {
    let qy = sb().from('sec_visitors').select(VCOLS).order('in_at', { ascending: false }).limit(500);
    // openToo (gate page): today's rows + anyone still inside, but not bookings for later days
    qy = openToo ? qy.lt('in_at', new Date(new Date(from).getTime() + 864e5).toISOString()).or(`in_at.gte.${from},out_at.is.null`) : qy.gte('in_at', from).lt('in_at', to);
    const { data, error } = await qy;
    if (error) throw error;
    return data || [];
  }
  function visitDialog(plate, gate) {
    const d = today(), now = new Date();
    const def = new Date(`${d}T17:00:00+07:00`) > new Date(now.getTime() + 30 * 6e4) ? '17:00' : bkkTime(now.getTime() + 2 * 36e5);
    const meetIds = new Map();
    const dlg = UI.dialog({ title: 'บันทึกผู้มาติดต่อ (รถไม่ได้ลงทะเบียน)', submitLabel: 'บันทึกและอนุญาตเข้า', size: 'lg',
      body: `<p class="muted small">ไม้กั้นจะเปิดให้ทะเบียนนี้ได้ถึงเวลาที่ตั้ง เมื่อกล้องอ่านป้ายตอนออก ระบบบันทึกเวลาออกให้เอง</p><div class="form-grid">
        <div class="field"><label>ทะเบียนรถ <span class="req">*</span></label><input class="input" name="plate" required maxlength="20" value="${esc(plate || '')}">${plateHint}</div>
        <div class="field"><label>จังหวัด</label>${provSel('province', '', false)}</div>
        <div class="field"><label>ประเภท</label><select class="input" name="kind"><option value="car">รถยนต์</option><option value="moto">รถจักรยานยนต์</option></select></div>
        <div class="field"><label>ชื่อผู้มาติดต่อ <span class="req">*</span></label><input class="input" name="name" required minlength="2" maxlength="100" autocomplete="off"></div>
        <div class="field"><label>เบอร์โทร</label><input class="input" name="phone" ${UI.numAttrs ? UI.numAttrs('phone') : 'inputmode="numeric" maxlength="10"'}></div>
        <div class="field"><label>มาพบ (ชื่อครู / หน่วยงาน)</label><input class="input" name="meet" list="vis-meet" maxlength="100" autocomplete="off" placeholder="พิมพ์หรือเลือกชื่อครู"><datalist id="vis-meet"></datalist><div class="muted small">เลือกชื่อครูจากรายการ ครูจะได้รับแจ้งเตือน</div></div>
        <div class="field full"><label>เรื่องที่มาติดต่อ <span class="req">*</span></label><input class="input" name="purpose" required minlength="2" maxlength="200" placeholder="ติดต่อธุรการ / ส่งเอกสาร / ส่งของ"></div>
        <div class="field"><label>อนุญาตถึง (วันนี้) <span class="req">*</span></label><input class="input" type="time" name="until" required value="${esc(def)}"></div>
        <div class="field"><label>รูปรถ (ไม่บังคับ)</label><input class="input" type="file" name="photo" accept="image/*" capture="environment"><div class="muted small">ถ่ายรูปรถ ไม่ต้องถ่ายบัตรประชาชน</div></div></div>`,
      onSubmit: async (v, form) => {
        if (!plateOk(norm(v.plate))) throw new Error('ทะเบียนรถไม่ถูกต้อง');
        const until = new Date(`${d}T${v.until}:00+07:00`);
        if (until < new Date(Date.now() + 10 * 6e4)) throw new Error('เวลาที่อนุญาตต้องอีกอย่างน้อย 10 นาที');
        const id = crypto.randomUUID(); let photo = null;
        const file = form.photo.files[0];
        if (file) {
          photo = `${id}/visit-${Date.now()}.jpg`;
          const up = await sb().storage.from('sec-files').upload(photo, await UI.shrinkImage(file, 1280, 0.82), { contentType: 'image/jpeg' });
          if (up.error) throw up.error;
        }
        const meet = meetIds.get((v.meet || '').trim()) || null;
        await rpc('sec_visitor_save', { p: { id, plate: v.plate, province: v.province, kind: v.kind, name: v.name, phone: v.phone, meet_user: meet, meet_name: meet ? null : v.meet, purpose: v.purpose, photo, gate, until: until.toISOString() } });
        lastLook = null; T().render();
      } });
    // the whole staff list (id + name) is read once and kept in memory 10 min (owner, 21 Dec 2026: "โหลดรายชื่อครูครั้งเดียว"); typing filters it in the browser
    meetList().then((L) => {
      L.forEach((p) => meetIds.set(p.name, p.id));
      const dl = dlg.form.querySelector('#vis-meet'); if (dl) dl.innerHTML = L.map((p) => `<option value="${esc(p.name)}">`).join('');
    }).catch(() => { /* free text still works */ });
  }
  let meetCache = null, meetAt = 0;
  function meetList() {
    if (meetCache && Date.now() - meetAt < 6e5) return meetCache;
    meetAt = Date.now();
    meetCache = rpc('sec_meet_find', { p_q: null }).then((L) => L || []).catch((e) => { meetCache = null; throw e; });
    return meetCache;
  }
  function gateTools(gate) {
    const g = S.gates.find((x) => x.code === gate), live = gateLive(g);
    return `<div class="card"><div class="card-body gate-tools">
      <div class="actions" style="flex-wrap:wrap"><button type="button" class="btn amber" data-visit="">${icon('user-round-plus', 'i16')}บันทึกผู้มาติดต่อ</button>
        ${live ? `<button type="button" class="btn green" data-gfix="open">${icon('door-open', 'i16')}ไม้กั้นกลับมาใช้ได้แล้ว</button>` : `<button type="button" class="btn secondary" data-gfix="broken">${icon('construction', 'i16')}ไม้กั้นใช้งานไม่ได้ (เปิดบัตรผ่านออนไลน์)</button>`}</div>
      ${live ? `<div class="notice warn">${icon('qr-code', 'i16')}<span>${esc(g.name)}: ${esc(g.closed_note || 'ปิดปรับปรุง')} ถึง ${esc(fmt(g.closed_to))} · ครูเปิดบัตรผ่านออนไลน์ในเมนู รถของฉัน ให้สแกน QR</span></div>` : ''}
      <form id="gt-pass" class="gate-row"><input class="input gate-in" name="code" autocomplete="off" placeholder="ยิง / วางรหัส QR บัตรผ่านที่นี่ (เครื่องยิงบาร์โค้ด USB)" aria-label="รหัสบัตรผ่าน"><button class="btn secondary" type="submit">${icon('qr-code', 'i16')}ตรวจบัตร</button></form></div></div>
      <div class="card"><div class="card-head"><h3>${icon('user-round-check')} ผู้มาติดต่อวันนี้</h3><a class="btn ghost sm" href="#/sec/visitors">ทั้งหมด</a></div><div class="card-body" id="gt-vis"><p class="muted">กำลังโหลด…</p></div></div>`;
  }
  function bindGateTools(f) {
    document.querySelectorAll('[data-visit]').forEach((b) => b.addEventListener('click', () => visitDialog(b.dataset.visit, f.gate.value)));
    document.querySelectorAll('[data-gfix]').forEach((b) => b.addEventListener('click', () => {
      const g = S.gates.find((x) => x.code === f.gate.value); if (!g) return;
      if (b.dataset.gfix === 'open') return UI.confirm(`${g.name} ไม้กั้นกลับมาใช้ได้แล้ว? บัตรผ่านออนไลน์จะหายจากหน้าครู`, { title: 'ไม้กั้นใช้ได้แล้ว', ok: 'ยืนยัน', run: async () => { await rpc('sec_gate_open', { p_code: g.code }); await S.init(); T().render(); } });
      UI.dialog({ title: g.name + ': ไม้กั้นใช้งานไม่ได้', submitLabel: 'เปิดบัตรผ่านออนไลน์', submitClass: 'amber',
        body: `<p>ครูทุกคนที่มีรถลงทะเบียนจะได้แจ้งเตือน และเห็นบัตรผ่าน QR ในเมนู รถของฉัน ถึง 23:59 วันนี้ หัวหน้างานได้แจ้งเตือนด้วย</p><div class="field full"><label>สาเหตุ</label><input class="input" name="note" maxlength="300" value="ไม้กั้นใช้งานไม่ได้"></div>`,
        onSubmit: async (v) => { await rpc('sec_gate_broken', { p_code: g.code, p_note: v.note }); await S.init(); T().render(); } });
    }));
    const pf = document.querySelector('#gt-pass');
    if (pf) pf.addEventListener('submit', (e) => {
      e.preventDefault();
      const m = String(pf.code.value || '').match(/([0-9a-f]{24})\s*$/i);
      if (!m) { UI.toast('รหัสบัตรผ่านไม่ถูกต้อง'); pf.code.select(); return; }
      location.hash = '#/sec/pass/' + m[1].toLowerCase();
    });
    const box = document.querySelector('#gt-vis');
    if (box) loadVisitors(dayStart(today()), null, true).then((L) => { if (!box.isConnected) return; box.innerHTML = visitTable(L, true); bindVisitOut(box, f.gate.value); UI.paginate(box); UI.hydratePhotos && UI.hydratePhotos(box); UI.refreshIcons(); })
      .catch((e) => { if (box.isConnected) box.innerHTML = `<div class="notice warn">${esc(e.message || e)}</div>`; });
  }
  function bindVisitOut(box, gate) {
    box.querySelectorAll('[data-vout]').forEach((b) => b.addEventListener('click', () => UI.confirm('บันทึกว่าผู้มาติดต่อคันนี้ออกแล้ว?', { title: 'บันทึกออก', ok: 'บันทึกออก',
      run: async () => {
        await rpc('sec_visitor_out', { p_id: b.dataset.vout, p_gate: gate || null });
        // remove only this row, no full page reload (owner, 21 Dec 2026: "บันทึกออกลบแถวในหน้าเลย")
        const tr = b.closest('tr'), tb = tr && tr.parentElement; if (tr) tr.remove();
        if (tb && !tb.children.length) { const w = tb.closest('.tbl-wrap') || tb.closest('table'); if (w) w.outerHTML = UI.empty('ยังไม่มีผู้มาติดต่อ', 'user-round-check'); UI.refreshIcons(); }
        UI.toast('บันทึกออกแล้ว', 'success');
      } })));
    box.querySelectorAll('[data-vcancel]').forEach((b) => b.addEventListener('click', () => UI.confirm('ยกเลิกนัดผู้มาติดต่อนี้? ไม้กั้นจะไม่เปิดให้ทะเบียนนี้ตามนัด', { title: 'ยกเลิกนัด', ok: 'ยกเลิกนัด',
      run: async () => { await rpc('sec_visitor_cancel', { p_id: b.dataset.vcancel }); UI.toast('ยกเลิกนัดแล้ว', 'success'); T().render(); } })));
  }
  /* แจ้งผู้มาติดต่อล่วงหน้า: every staff member (owner, 23 Dec 2026: "ครูแจ้งได้เลย เผื่อก่อน 30 หลัง 60 นาที"); rules in sec_visitor_book */
  function bookDialog() {
    const d = today(), max = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Bangkok' }).format(new Date(Date.now() + 30 * 864e5));
    UI.dialog({ title: 'แจ้งผู้มาติดต่อล่วงหน้า', submitLabel: 'บันทึกนัด', size: 'lg',
      body: `<p class="muted small">ไม้กั้นเปิดให้ทะเบียนนี้อัตโนมัติตั้งแต่ ${BOOK_BEFORE} นาทีก่อนเวลาเริ่ม ถึง ${BOOK_AFTER} นาทีหลังเวลาสิ้นสุด · คุณได้แจ้งเตือนเมื่อรถมาถึงประตู · แจ้งล่วงหน้าได้ไม่เกิน 30 วัน</p><div class="form-grid">
        <div class="field"><label>ทะเบียนรถ <span class="req">*</span></label><input class="input" name="plate" required maxlength="20">${plateHint}</div>
        <div class="field"><label>จังหวัด</label>${provSel('province', '', false)}</div>
        <div class="field"><label>ประเภท</label><select class="input" name="kind"><option value="car">รถยนต์</option><option value="moto">รถจักรยานยนต์</option></select></div>
        <div class="field"><label>ชื่อผู้มาติดต่อ <span class="req">*</span></label><input class="input" name="name" required minlength="2" maxlength="100" autocomplete="off"></div>
        <div class="field"><label>เบอร์โทร</label><input class="input" name="phone" ${UI.numAttrs ? UI.numAttrs('phone') : 'inputmode="numeric" maxlength="10"'}></div>
        <div class="field full"><label>เรื่องที่มาติดต่อ <span class="req">*</span></label><input class="input" name="purpose" required minlength="2" maxlength="200" placeholder="ประชุม / ส่งเอกสาร / ส่งของ"></div>
        <div class="field"><label>วันที่ <span class="req">*</span></label><input class="input" type="date" name="day" required min="${esc(d)}" max="${esc(max)}" value="${esc(d)}"></div>
        <div class="field"><label>ตั้งแต่ <span class="req">*</span></label><input class="input" type="time" name="from" required value="09:00"></div>
        <div class="field"><label>ถึง <span class="req">*</span></label><input class="input" type="time" name="to" required value="12:00"></div></div>`,
      onSubmit: async (v) => {
        if (!plateOk(norm(v.plate))) throw new Error('ทะเบียนรถไม่ถูกต้อง');
        if (v.phone && !phoneOf(v.phone)) throw new Error('เบอร์โทรต้องเป็นตัวเลข 10 หลัก');
        const from = new Date(`${v.day}T${v.from}:00+07:00`), to = new Date(`${v.day}T${v.to}:00+07:00`);
        if (!(to > from)) throw new Error('เวลาสิ้นสุดต้องหลังเวลาเริ่ม');
        if (to < new Date()) throw new Error('เวลานัดผ่านไปแล้ว');
        await rpc('sec_visitor_book', { p: { id: crypto.randomUUID(), plate: v.plate, province: v.province, kind: v.kind, name: v.name, phone: phoneOf(v.phone) || null, purpose: v.purpose, from: from.toISOString(), to: to.toISOString() } });
        T().render();
      } });
  }
  async function visitorsPage(q) {
    const d = /^\d{4}-\d{2}-\d{2}$/.test(q.get('d') || '') ? q.get('d') : today();
    page('ผู้มาติดต่อ', '<div class="card"><div class="card-body muted">กำลังโหลด…</div></div>');
    const tomorrow = new Date(new Date(dayStart(today())).getTime() + 864e5).toISOString();
    let L, U;
    try {
      // the chosen day + bookings for later days (security reads all; a teacher reads only rows they booked or that come to meet them: RLS)
      [L, U] = await Promise.all([loadVisitors(dayStart(d), new Date(new Date(dayStart(d)).getTime() + 864e5).toISOString(), false),
        sb().from('sec_visitors').select(VCOLS).eq('booked', true).is('out_at', null).gte('in_at', tomorrow).order('in_at', { ascending: true }).limit(200)
          .then(({ data, error }) => { if (error) throw error; return data || []; })]);
    } catch (e) { return page('ผู้มาติดต่อ', `<div class="notice warn">${esc(e.message || e)}</div>`); }
    const inNow = L.filter((v) => !v.out_at && (!v.booked || v.arrived_at)).length, booked = L.filter((v) => v.booked && !v.arrived_at && !v.out_at).length;
    page('ผู้มาติดต่อ', head2('ผู้มาติดต่อ', readsAll() ? 'รถที่ไม่ได้ลงทะเบียน: รปภ. บันทึกให้เข้า หรือครูแจ้งล่วงหน้า' : 'ผู้มาติดต่อที่มาพบคุณ และนัดที่คุณแจ้งล่วงหน้า',
      `<button type="button" class="btn blue" data-book>${icon('calendar-plus', 'i16')}แจ้งผู้มาติดต่อล่วงหน้า</button>` + (guard() ? `<button type="button" class="btn amber" data-visit="">${icon('user-round-plus', 'i16')}บันทึกผู้มาติดต่อ</button>` : ''))
      + `<div class="card"><div class="card-body"><form class="gate-row" id="vs-f"><input class="input" type="date" name="d" value="${esc(d)}" aria-label="วันที่"><button class="btn secondary" type="submit">${icon('search', 'i16')}ดู</button></form>
        <p class="muted small">ทั้งหมด ${L.length} คัน · อยู่ในโรงเรียน ${inNow} คัน · นัดที่ยังไม่มา ${booked} คัน</p>${visitTable(L, guard())}</div></div>
      <div class="card"><div class="card-head"><h3>${icon('calendar-clock')} นัดล่วงหน้า (ตั้งแต่พรุ่งนี้)</h3></div><div class="card-body">${visitTable(U, false, 'ยังไม่มีนัดล่วงหน้า')}</div></div>`);
    document.querySelector('#vs-f').addEventListener('submit', (e) => { e.preventDefault(); location.hash = '#/sec/visitors?d=' + e.target.d.value; });
    document.querySelectorAll('[data-visit]').forEach((b) => b.addEventListener('click', () => visitDialog('', localStorage.getItem('sec-gate') || '')));
    document.querySelectorAll('[data-book]').forEach((b) => b.addEventListener('click', bookDialog));
    bindVisitOut(document.querySelector('#content') || document, localStorage.getItem('sec-gate') || '');
    if (q.get('book') === '1') { history.replaceState(null, '', '#/sec/visitors'); bookDialog(); }
    if (UI.hydratePhotos) UI.hydratePhotos(document.querySelector('#content') || document);
  }
  S.canVisitors = () => true;
  /* บัตรผ่าน: the guard scans the QR with the tablet camera → this page */
  async function passPage(code) {
    if (!guard()) return page('บัตรผ่านออนไลน์', `<div class="card"><div class="card-body">${UI.empty('บัตรผ่านนี้ให้เจ้าหน้าที่รักษาความปลอดภัยสแกนที่ประตู', 'qr-code')}</div></div>`);
    page('ตรวจบัตรผ่าน', '<div class="card"><div class="card-body muted">กำลังตรวจ…</div></div>');
    let r;
    try { r = await rpc('sec_pass_check', { p_code: code, p_gate: localStorage.getItem('sec-gate') || null }); } catch (e) { return page('ตรวจบัตรผ่าน', `<div class="notice warn">${esc(e.message)}</div>`); }
    const R = REASON[r.reason] || [r.reason, 'no'];
    page('ตรวจบัตรผ่าน', `<div class="gate-res ${R[1]}"><div class="gr-pic">${r.photo ? UI.picImg('sec-files', r.photo, 'alt=""') : icon(r.ok ? 'circle-check' : 'octagon-x')}</div><div class="grow">
      <div class="gr-big">${esc(R[0])}</div>${r.plate ? `<p><b>${esc(r.plate)}</b> ${esc(r.province || '')} · ${esc(KIND[r.kind] || '')}${r.sticker ? ` · สติกเกอร์ ${esc(r.sticker)}` : ''}</p><p>${esc(r.owner_name || '')}${r.dept ? ` · ${esc(r.dept)}` : ''}</p>` : ''}
      <p class="muted small">ตรวจเมื่อ ${esc(fmt(r.at || new Date()))}</p></div></div><a class="btn secondary" href="#/sec/gate">${icon('arrow-left', 'i16')}กลับหน้าค้นหาป้ายทะเบียน</a>`);
  }

  /* ---- emergency ---- */
  function sosPage() {
    const c = commander();
    page('แจ้งเหตุฉุกเฉิน', `<form class="card sos-f" id="sos-f"><div class="card-body">
      <p class="sos-warn">${icon('phone', 'i16')} อันตรายต่อชีวิต: โทร <a href="tel:191">191</a> · ดับเพลิง <a href="tel:199">199</a> · กู้ชีพ <a href="tel:1669">1669</a> ก่อน แล้วแจ้งในระบบ</p>
      <div class="sos-kinds">${Object.entries(INC).map(([k, [l, ic]]) => `<label class="sos-k ${k}"><input type="radio" name="kind" value="${k}" required>${icon(ic)}<span>${esc(l)}</span></label>`).join('')}</div>
      <div class="form-grid"><div class="field full"><label>สถานที่เกิดเหตุ <span class="req">*</span></label><input class="input" name="place" required maxlength="150" placeholder="อาคาร 3 ชั้น 2 ห้อง 324"></div>
      <div class="field full"><label>รายละเอียด</label><textarea class="input" name="note" rows="2" maxlength="500"></textarea></div>
      ${c ? `<div class="field full"><label class="chip"><input type="checkbox" name="declare" value="1"> ประกาศเหตุทันที (ทุกคนได้รับแจ้งเตือน + แถบแดงทุกหน้า)</label>
        <label class="chip"><input type="checkbox" name="drill" value="1"> เป็นการซ้อม</label></div>` : '<p class="muted small full">ระบบส่งถึงหัวหน้างานรักษาความปลอดภัย ผู้ดูแล และผู้บริหาร เพื่อประกาศเหตุ · แจ้งได้ไม่เกิน 3 ครั้งต่อชั่วโมง</p>'}
      <div class="field full"><button class="btn accent sos-send" type="submit">${icon('siren', 'i16')}ส่งแจ้งเหตุ</button></div></div></div></form>`);
    const f = document.querySelector('#sos-f');
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      if (!f.checkValidity()) return f.reportValidity();
      const v = Object.fromEntries(new FormData(f).entries());
      const go = async () => {
        const id = await rpc('sec_incident_report', { p: { kind: v.kind, place: v.place, note: v.note, declare: !!v.declare, drill: !!v.drill } });
        await Promise.all([S.loadList(), S.checkActive()]);
        location.hash = '#/sec/i/' + id;
      };
      if (v.declare) return UI.confirm(`${v.drill ? 'เริ่มการซ้อม' : 'ประกาศเหตุ'} "${INC[v.kind][0]} · ${v.place}" ถึงบุคลากรทุกคนตอนนี้?`, { title: 'ประกาศเหตุ', ok: 'ประกาศ', tone: 'danger', run: go });
      const b = f.querySelector('button[type=submit]'); b.disabled = true;
      try { await go(); UI.toast('ส่งแจ้งเหตุแล้ว', 'success'); } catch (err) { UI.toast(err.message); b.disabled = false; }
    });
  }
  const incTable = (L) => (L.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>เวลาแจ้ง</th><th>เหตุ</th><th>สถานที่</th><th>สถานะ</th><th></th></tr></thead><tbody>
    ${L.map((x) => `<tr><td>${esc(fmt(x.reported_at))}</td><td>${x.drill ? '<span class="badge b-info">ซ้อม</span> ' : ''}${esc(INC[x.kind][0])}</td><td>${esc(x.place)}</td><td>${badge(IST, x.status)}</td>
      <td><a class="btn secondary sm" href="#/sec/i/${esc(x.id)}">${icon('arrow-right', 'i16')}เปิด</a></td></tr>`).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีเหตุหรือการซ้อม', 'shield-check'));
  function incidentsPage() {
    page('เหตุฉุกเฉินและการซ้อม', head2('เหตุฉุกเฉินและการซ้อม', '180 วันล่าสุด', `<a class="btn accent" href="#/sec/sos">${icon('siren', 'i16')}แจ้งเหตุ</a>`) + `<div class="card"><div class="card-body">${incTable(S.incidents)}</div></div>`);
  }
  let myPlace = null;
  async function incidentPage(id) {
    let x = S.incidents.find((r) => r.id === id);
    if (!x) { const { data } = await sb().from('sec_incidents').select('*').eq('id', id).maybeSingle(); x = data; }
    if (!x) return page('เหตุฉุกเฉิน', `<div class="card"><div class="card-body">${UI.empty('ไม่พบเหตุนี้ หรือคุณไม่มีสิทธิ์ดู', 'search-x')}</div></div>`);
    const live = x.status === 'declared', k = INC[x.kind] || INC.other, board = commander() || guard();
    const [bd, mine] = await Promise.all([board ? rpc('sec_incident_board', { p_id: id }).catch(() => null) : null,
      sb().from('sec_checkins').select('*').eq('incident_id', id).eq('user_id', me()).then((r) => r.data || [])]);
    if (live && myPlace === null && !S.isGuardDevice()) myPlace = await rpc('sec_my_place').catch(() => ({}));
    const a = S.active && S.active.id === id ? S.active : null;
    const btns = [];
    if (commander() && x.status === 'reported') btns.push(`<button type="button" class="btn accent" data-ia="declare">${icon('megaphone', 'i16')}ประกาศเหตุ</button><button type="button" class="btn ghost" data-ia="dismiss">${icon('x', 'i16')}ไม่ประกาศ</button>`);
    if (commander() && live) btns.push(`<button type="button" class="btn green" data-ia="end">${icon('circle-check', 'i16')}${x.drill ? 'จบการซ้อม' : 'ยุติเหตุ'}</button>`);
    if (['ended', 'declared'].includes(x.status) && board) btns.push(`<button type="button" class="btn secondary" data-ia="print">${icon('printer', 'i16')}รายงานเหตุการณ์</button>`);
    const C = (bd && bd.checkins) || [], miss = (bd && bd.missing) || [];
    const n = (s) => C.filter((c) => c.state === s).length, kids = C.reduce((t, c) => t + (Number(c.students) || 0), 0);
    page(k[0], `<div class="inc-head ${x.kind} ${live ? 'live' : ''}">${icon(k[1])}<div class="grow"><h2>${x.drill ? 'ซ้อม: ' : ''}${esc(k[0])}</h2><p>${esc(x.place)}</p>
        <p class="small">${badge(IST, x.status)} แจ้ง ${esc(fmt(x.reported_at))} โดย ${esc(x.reported_name || '-')}${x.declared_at ? ` · ประกาศ ${esc(bkkTime(x.declared_at))} (${esc(x.declared_name || '')})` : ''}${x.ended_at ? ` · ${x.status === 'dismissed' ? 'ไม่ประกาศ' : 'ยุติ'} ${esc(bkkTime(x.ended_at))} (${esc(x.ended_name || '')})` : ''}</p>
        ${x.note ? `<p class="small">${esc(x.note)}</p>` : ''}${x.end_note ? `<p class="small">หมายเหตุ: ${esc(x.end_note)}</p>` : ''}</div></div>
      ${btns.length ? `<div class="page-head acts-only"><div class="actions" style="flex-wrap:wrap">${btns.join('')}</div></div>` : ''}
      ${live && a ? `<div class="card"><div class="card-body"><p><b>ขั้นตอนปฏิบัติ:</b> ${esc(a.instructions || '')}</p>${a.assembly && x.kind !== 'intruder' ? `<p>จุดรวมพล: <b>${esc(a.assembly)}</b></p>` : ''}</div></div>` : ''}
      ${live && !S.isGuardDevice() ? checkinHtml(mine) : mine.length ? `<div class="card"><div class="card-head"><h3>รายงานของฉัน</h3></div><div class="card-body">${mine.map((c) => `<p>${esc(c.place)} · ${badge(STATE, c.state)} ${c.students != null ? `· ${esc(c.students)} คน` : ''}</p>`).join('')}</div></div>` : ''}
      ${board && bd ? `<div class="svc-sts">${st('green', 'shield-check', 'ปลอดภัย', n('safe'), 'ห้อง / สถานที่', '#/sec/i/' + id)}${st('blue', 'footprints', 'อพยพแล้ว', n('evacuated'), 'ถึงจุดรวมพล', '#/sec/i/' + id)}
          ${st('red', 'life-buoy', 'ขอความช่วยเหลือ', n('help'), 'ต้องไปช่วย', '#/sec/i/' + id)}${st('orange', 'clock', 'ยังไม่รายงาน', miss.length, 'ห้องที่มีเรียนคาบนี้', '#/sec/i/' + id)}${st('teal', 'users', 'นักเรียนที่รายงาน', kids, 'คน', '#/sec/i/' + id)}</div>
        <div class="card"><div class="card-head"><h3>${icon('radio')} ศูนย์สั่งการ · รายงานจากครู</h3></div><div class="card-body">${C.length ? `<div class="tbl-wrap"><table class="tbl" data-no-page><thead><tr><th>สถานะ</th><th>ห้อง / สถานที่</th><th>นักเรียน</th><th>ครู</th><th>เวลา</th></tr></thead><tbody>
          ${C.map((c) => `<tr class="${c.state === 'help' ? 'row-help' : ''}"><td>${badge(STATE, c.state)}</td><td><b>${esc(c.place)}</b>${c.note ? `<div class="small">${esc(c.note)}</div>` : ''}</td><td>${esc(c.students ?? '-')}</td><td>${esc(c.user_name || '')}</td><td>${esc(bkkTime(c.at))}</td></tr>`).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีครูรายงาน', 'radio')}</div></div>
        ${live ? `<div class="card"><div class="card-head"><h3>${icon('clock')} ห้องที่มีเรียนคาบนี้แต่ยังไม่รายงาน (${miss.length})</h3></div><div class="card-body">${miss.length ? `<div class="miss-grid">${miss.map((m) => `<span class="miss">ม.${esc(m.grade)}/${esc(m.room)}${m.place ? ` · ${esc(m.place)}` : ''}<small>${esc(m.teacher || '')}</small></span>`).join('')}</div>` : '<p class="muted">ครบทุกห้อง หรือไม่มีคาบเรียนตอนนี้</p>'}</div></div>` : ''}` : ''}`);
    bindIncident(x, C, miss, kids);
  }
  function checkinHtml(mine) {
    const p = myPlace || {}, last = mine[0];
    return `<form class="card ck-f" id="ck-f"><div class="card-head"><h3>${icon('clipboard-check')} รายงานสถานะห้องของฉัน</h3></div><div class="card-body">
      ${mine.length ? `<p class="muted small">รายงานแล้ว: ${mine.map((c) => `${esc(c.place)} (${esc(STATE[c.state][0])} ${esc(bkkTime(c.at))})`).join(' · ')} · ส่งซ้ำ = แก้ไข</p>` : ''}
      <div class="form-grid"><div class="field"><label>ห้อง / สถานที่ <span class="req">*</span></label><input class="input" name="place" required maxlength="100" value="${esc((last && last.place) || p.place || '')}" placeholder="ม.2/3 หรือ ห้อง 324">
        ${p.from ? `<div class="muted small">${p.from === 'timetable' ? 'จากตารางสอนคาบนี้' : 'จากห้องที่ปรึกษา'} · แก้ได้</div>` : ''}</div>
      <div class="field"><label>จำนวนนักเรียนที่อยู่กับฉัน</label><input class="input" name="students" type="number" min="0" max="200" inputmode="numeric" value="${esc((last && last.students) ?? p.students ?? '')}"></div>
      <div class="field full"><label>หมายเหตุ</label><input class="input" name="note" maxlength="300" placeholder="นักเรียนไม่อยู่ 2 คน (ไปห้องน้ำ)"></div></div>
      <input type="hidden" name="grade" value="${esc(p.grade || '')}"><input type="hidden" name="room" value="${esc(p.room || '')}">
      <div class="ck-btns">${Object.entries(STATE).map(([k, [l, , ic]]) => `<button type="button" class="ck-b ${k}" data-ck="${k}">${icon(ic)}<span>${esc(l)}</span></button>`).join('')}</div></div></form>`;
  }
  function bindIncident(x, C, miss, kids) {
    const f = document.querySelector('#ck-f');
    if (f) f.querySelectorAll('[data-ck]').forEach((b) => b.addEventListener('click', async () => {
      if (!f.place.value.trim()) { f.place.focus(); return UI.toast('ระบุห้อง / สถานที่'); }
      f.querySelectorAll('[data-ck]').forEach((y) => { y.disabled = true; });
      try {
        const sameRoom = myPlace && f.place.value.trim() === myPlace.place;
        await rpc('sec_checkin', { p: { incident: x.id, place: f.place.value.trim(), students: f.students.value, note: f.note.value, state: b.dataset.ck,
          grade: sameRoom ? f.grade.value : '', room: sameRoom ? f.room.value : '' } });
        UI.toast('รายงานแล้ว', 'success'); await S.checkActive(); incidentPage(x.id);
      } catch (e) { UI.toast(e.message); f.querySelectorAll('[data-ck]').forEach((y) => { y.disabled = false; }); }
    }));
    document.querySelectorAll('[data-ia]').forEach((b) => b.addEventListener('click', () => {
      const a = b.dataset.ia;
      const after = async () => { await Promise.all([S.loadList(), S.checkActive()]); incidentPage(x.id); };
      if (a === 'declare') return UI.confirm(`ประกาศ "${INC[x.kind][0]} · ${x.place}" ถึงบุคลากรทุกคน? ทุกหน้าจะขึ้นแถบแดงจนกว่าจะยุติเหตุ`, { title: 'ประกาศเหตุ', ok: 'ประกาศ', tone: 'danger', run: async () => { await rpc('sec_incident_declare', { p_id: x.id }); await after(); } });
      if (a === 'dismiss' || a === 'end') return UI.dialog({ title: a === 'end' ? (x.drill ? 'จบการซ้อม' : 'ยุติเหตุ') : 'ไม่ประกาศเหตุนี้', submitLabel: a === 'end' ? 'ยุติ' : 'บันทึก', submitClass: a === 'end' ? 'green' : 'accent',
        body: `<div class="field full"><label>${a === 'end' ? 'ข้อความถึงทุกคน (ไม่บังคับ)' : 'เหตุผล <span class="req">*</span>'}</label><textarea class="input" name="note" rows="2" maxlength="500" ${a === 'dismiss' ? 'required minlength="3"' : ''} placeholder="${a === 'end' ? 'กลับเข้าห้องเรียนตามปกติ' : 'แจ้งผิด / ตรวจแล้วไม่พบเหตุ'}"></textarea></div>`,
        onSubmit: async (v) => { await rpc(a === 'end' ? 'sec_incident_end' : 'sec_incident_dismiss', { p_id: x.id, p_note: v.note }); await after(); } });
      if (a === 'print') return printReport(x, C, kids);
    }));
  }
  function printReport(x, C, kids) {
    const n = (s) => C.filter((c) => c.state === s).length;
    const dur = x.declared_at && x.ended_at ? Math.round((new Date(x.ended_at) - new Date(x.declared_at)) / 60000) : null;
    const times = C.map((c) => new Date(c.at)).sort((p, q) => p - q);
    const html = `<div class="rq2 sec-rp"><h1>รายงานเหตุการณ์${x.drill ? ' (การซ้อม)' : ''}: ${esc(INC[x.kind][0])}</h1><p class="c">โรงเรียนธรรมศาสตร์คลองหลวงวิทยาคม · งานรักษาความปลอดภัย</p>
      <table class="kv"><tr><th>สถานที่</th><td>${esc(x.place)}</td></tr><tr><th>แจ้ง</th><td>${esc(fmt(x.reported_at))} · ${esc(x.reported_name || '')}</td></tr>
      <tr><th>ประกาศ</th><td>${x.declared_at ? `${esc(fmt(x.declared_at))} · ${esc(x.declared_name || '')}` : '-'}</td></tr><tr><th>ยุติ</th><td>${x.ended_at ? `${esc(fmt(x.ended_at))} · ${esc(x.ended_name || '')}` : '-'}</td></tr>
      <tr><th>ระยะเวลา</th><td>${dur != null ? esc(dur) + ' นาที' : '-'}</td></tr><tr><th>รายงานจากครู</th><td>${C.length} ห้อง / สถานที่ · นักเรียนรวม ${kids} คน · ปลอดภัย ${n('safe')} · อพยพแล้ว ${n('evacuated')} · ขอความช่วยเหลือ ${n('help')}</td></tr>
      <tr><th>เวลารายงาน</th><td>${times.length ? `ครั้งแรก ${esc(bkkTime(times[0]))} · ครั้งสุดท้าย ${esc(bkkTime(times[times.length - 1]))}` : '-'}</td></tr>
      ${x.note ? `<tr><th>รายละเอียด</th><td>${esc(x.note)}</td></tr>` : ''}${x.end_note ? `<tr><th>หมายเหตุการยุติ</th><td>${esc(x.end_note)}</td></tr>` : ''}</table>
      <h2>รายการรายงาน</h2><table class="lst"><tr><th>ห้อง / สถานที่</th><th>สถานะ</th><th>นักเรียน</th><th>ครู</th><th>เวลา</th></tr>${C.map((c) => `<tr><td>${esc(c.place)}${c.note ? ` · ${esc(c.note)}` : ''}</td><td>${esc(STATE[c.state][0])}</td><td>${esc(c.students ?? '-')}</td><td>${esc(c.user_name || '')}</td><td>${esc(bkkTime(c.at))}</td></tr>`).join('')}</table>
      <div class="signs"><div>ลงชื่อ ............................................<br>หัวหน้างานรักษาความปลอดภัย</div><div>ลงชื่อ ............................................<br>ผู้อำนวยการโรงเรียน</div></div></div>`;
    const w = document.getElementById('print-sheet') || document.body.appendChild(Object.assign(document.createElement('div'), { id: 'print-sheet' }));
    w.innerHTML = html; document.body.classList.add('printing-sheet');
    const done = () => { document.body.classList.remove('printing-sheet'); w.innerHTML = ''; window.removeEventListener('afterprint', done); };
    window.addEventListener('afterprint', done);
    window.print();
  }

  /* ---- settings (head: gates closures, devices, SOS texts; admin: roles, gates, keys, import, auto open) ---- */
  async function adminPage(q) {
    const tab = q.get('tab') || (admin() ? 'roles' : 'gates');
    const tabs = [admin() && ['roles', 'สิทธิ์'], ['gates', 'ประตู'], ['devices', 'แท็บเล็ตค้นหาป้ายทะเบียน'], admin() && ['keys', 'กุญแจไม้กั้น (API)'], admin() && ['import', 'นำเข้า'], ['sos', 'ขั้นตอนเผชิญเหตุ']].filter(Boolean);
    const shell = (body) => page('ตั้งค่างานรักษาความปลอดภัย', head2('ตั้งค่างานรักษาความปลอดภัย', '')
      + `<div class="tabs">${tabs.map(([k, l]) => `<button type="button" class="${tab === k ? 'active' : ''}" data-href="#/sec/admin?tab=${k}">${esc(l)}</button>`).join('')}</div>${body}`);
    try {
      if (tab === 'roles' && admin()) return rolesTab(shell);
      if (tab === 'keys' && admin()) return keysTab(shell);
      if (tab === 'import' && admin()) return importTab(shell);
      if (tab === 'devices') return devicesTab(shell);
      if (tab === 'sos') return sosTab(shell);
      return gatesTab(shell);
    } catch (e) { shell(`<div class="notice warn">${esc(e.message || e)}</div>`); }
  }
  async function rolesTab(shell) {
    const [list, staff] = await Promise.all([rpc('sec_role_list'), rpc('sec_staff')]);
    const people = list.filter((r) => !r.device);
    const by = {}; people.forEach((r) => { (by[r.user_id] = by[r.user_id] || { name: r.name, email: r.email, roles: [] }).roles.push(r.role); });
    shell(`<div class="card"><div class="card-head"><h3>${icon('users')} หัวหน้างาน / ผู้ดูแลงานรักษาความปลอดภัย</h3></div><div class="card-body">
      <p class="muted small">หัวหน้างาน: อนุมัติรถ ประกาศ / ยุติเหตุ ปิดประตู จับคู่แท็บเล็ต · ผู้ดูแล: + สิทธิ์ นำเข้า กุญแจ API · ผู้ดูแลระบบ TK ONE เป็นผู้ดูแลอยู่แล้ว · ผู้บริหารประกาศ / ยุติเหตุได้</p>
      <div class="form-grid"><div class="field"><label>บุคลากร</label><select class="input" id="sr-u"><option value="">เลือก</option>${staff.map((p) => `<option value="${esc(p.id)}">${esc(p.name || p.email)}</option>`).join('')}</select></div>
      <div class="field"><label>บทบาท</label><div class="chips"><label class="chip"><input type="checkbox" id="sr-h"> หัวหน้างาน</label><label class="chip"><input type="checkbox" id="sr-a"> ผู้ดูแล</label></div></div>
      <div class="field"><button type="button" class="btn primary" id="sr-s">${icon('save', 'i16')}บันทึกสิทธิ์</button></div></div>
      ${Object.keys(by).length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>ชื่อ</th><th>บทบาท</th></tr></thead><tbody>${Object.values(by).map((p) => `<tr><td>${esc(p.name || '')}<div class="muted small">${esc(p.email || '')}</div></td><td>${p.roles.map((r) => `<span class="badge b-info">${r === 'head' ? 'หัวหน้างาน' : 'ผู้ดูแล'}</span>`).join(' ')}</td></tr>`).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีผู้ได้รับสิทธิ์', 'users')}</div></div>`);
    const u = document.querySelector('#sr-u');
    u.addEventListener('change', () => { const p = by[u.value]; document.querySelector('#sr-h').checked = !!(p && p.roles.includes('head')); document.querySelector('#sr-a').checked = !!(p && p.roles.includes('admin')); });
    document.querySelector('#sr-s').addEventListener('click', async () => {
      if (!u.value) return UI.toast('เลือกบุคลากร');
      const roles = [document.querySelector('#sr-h').checked && 'head', document.querySelector('#sr-a').checked && 'admin'].filter(Boolean);
      try { await rpc('sec_admin_roles', { p_user: u.value, p_roles: roles }); UI.toast('บันทึกแล้ว', 'success'); await S.init(); T().render(); } catch (e) { UI.toast(e.message); }
    });
  }
  function gatesTab(shell) {
    const ga = S.settings.gate || {};
    shell(`${admin() ? `<div class="card"><div class="card-body"><label class="chip"><input type="checkbox" id="g-auto" ${ga.auto_open !== false ? 'checked' : ''}> ไม้กั้นเปิดอัตโนมัติเมื่อป้ายอยู่ในระบบ</label>
        <p class="muted small">ปิด = เครื่องที่ประตูได้คำตอบ SERVICE_OFF ทุกคัน ให้ รปภ. ตัดสินเอง (ใช้ตอนทดสอบ / มีงานพิเศษ)</p></div></div>` : ''}
      <div class="card"><div class="card-head"><h3>${icon('door-open')} ประตู</h3>${admin() ? `<button type="button" class="btn secondary sm" data-g="new">${icon('plus', 'i16')}เพิ่มประตู</button>` : ''}</div><div class="card-body">
      <div class="tbl-wrap"><table class="tbl"><thead><tr><th>ประตู</th><th>รหัส</th><th>ปิดปรับปรุง</th><th></th></tr></thead><tbody>
      ${S.gates.map((g) => `<tr><td><b>${esc(g.name)}</b>${g.active ? '' : ' <span class="badge b-neutral">ไม่ใช้</span>'}</td><td>${esc(g.code)}</td>
        <td>${g.closed_to && new Date(g.closed_to) > new Date() ? `${esc(fmt(g.closed_from))} – ${esc(fmt(g.closed_to))}${g.alt_gate ? ` · ใช้${esc(gateName(g.alt_gate))}` : ''}` : '-'}</td>
        <td><div class="row-acts">${g.closed_to && new Date(g.closed_to) > new Date() ? `<button type="button" class="btn green sm" data-g="open" data-c="${esc(g.code)}">${icon('door-open', 'i16')}เปิดประตูแล้ว</button>` : `<button type="button" class="btn amber sm" data-g="close" data-c="${esc(g.code)}">${icon('construction', 'i16')}ปิดปรับปรุง</button>`}
          ${admin() ? `<button type="button" class="btn ghost sm" data-g="edit" data-c="${esc(g.code)}">${icon('pencil', 'i16')}</button>` : ''}</div></td></tr>`).join('')}</tbody></table></div></div></div>`);
    const auto = document.querySelector('#g-auto');
    if (auto) auto.addEventListener('change', async () => { try { await rpc('sec_admin_settings', { p_key: 'gate', p_value: { auto_open: auto.checked } }); await S.init(); UI.toast('บันทึกแล้ว', 'success'); } catch (e) { UI.toast(e.message); auto.checked = !auto.checked; } });
    const local = (d) => { const z = new Date(d); return new Date(z.getTime() - z.getTimezoneOffset() * 60000).toISOString().slice(0, 16); };
    document.querySelectorAll('[data-g]').forEach((b) => b.addEventListener('click', () => {
      const a = b.dataset.g, g = S.gates.find((r) => r.code === b.dataset.c);
      const after = async () => { await S.init(); T().render(); };
      if (a === 'open') return UI.confirm(`เปิด${g.name}แล้ว? บัตรผ่านออนไลน์จะหายจากหน้าเจ้าของรถ`, { title: 'เปิดประตู', ok: 'เปิดแล้ว', run: async () => { await rpc('sec_gate_open', { p_code: g.code }); await after(); } });
      if (a === 'close') return UI.dialog({ title: 'ปิดปรับปรุง ' + g.name, submitLabel: 'ประกาศปิดประตู', submitClass: 'amber',
        body: `<p class="muted">เจ้าของรถที่อนุญาตทุกคนได้รับแจ้งเตือน และเห็นบัตรผ่านออนไลน์ (QR ใหม่ทุกครั้งที่ประกาศ) ตั้งแต่ 1 วันก่อนเริ่มถึงเวลาสิ้นสุด</p><div class="form-grid">
          <div class="field"><label>เริ่ม <span class="req">*</span></label><input class="input" type="datetime-local" name="from" required value="${local(new Date())}"></div>
          <div class="field"><label>ถึง <span class="req">*</span></label><input class="input" type="datetime-local" name="to" required value="${local(Date.now() + 864e5)}"></div>
          <div class="field"><label>ใช้ประตูแทน</label><select class="input" name="alt"><option value="">-</option>${S.gates.filter((r) => r.active && r.code !== g.code).map((r) => `<option value="${esc(r.code)}">${esc(r.name)}</option>`).join('')}</select></div>
          <div class="field full"><label>หมายเหตุ</label><input class="input" name="note" maxlength="300" placeholder="ซ่อมผิวถนน"></div></div>`,
        onSubmit: async (v) => { await rpc('sec_gate_close', { p: { code: g.code, from: new Date(v.from).toISOString(), to: new Date(v.to).toISOString(), alt: v.alt, note: v.note } }); await after(); } });
      if (a === 'edit' || a === 'new') return UI.dialog({ title: g ? 'แก้ไขประตู' : 'เพิ่มประตู',
        body: `<div class="form-grid"><div class="field"><label>รหัส (a-z 0-9) <span class="req">*</span></label><input class="input" name="code" required pattern="[a-z0-9_-]{1,20}" value="${esc(g ? g.code : '')}" ${g ? 'readonly' : ''}></div>
          <div class="field"><label>ชื่อ <span class="req">*</span></label><input class="input" name="name" required maxlength="60" value="${esc(g ? g.name : '')}"></div>
          <div class="field"><label>ลำดับ</label><input class="input" type="number" name="sort" value="${esc(g ? g.sort : S.gates.length + 1)}"></div>
          <div class="field"><label class="chip"><input type="checkbox" name="active" ${!g || g.active ? 'checked' : ''}> ใช้งาน</label></div></div>`,
        onSubmit: async (v) => { await rpc('sec_admin_gate', { p: { code: v.code, name: v.name, sort: v.sort, active: !!v.active } }); await after(); } });
    }));
  }
  async function devicesTab(shell) {
    const list = admin() ? (await rpc('sec_role_list')).filter((r) => r.device) : [];
    shell(`<div class="card"><div class="card-head"><h3>${icon('tablet')} จับคู่แท็บเล็ตค้นหาป้ายทะเบียน</h3></div><div class="card-body">
      <ol class="small dev-steps"><li>บนแท็บเล็ต เปิด <b>${esc(location.href.split('#')[0])}#/sec/device</b> (ยังไม่เข้าสู่ระบบ) → ขึ้นรหัส 6 ตัว</li><li>ใส่รหัสและชื่อเครื่องด้านล่าง → แท็บเล็ตเข้าหน้าค้นหาป้ายทะเบียนเองภายในไม่กี่วินาที ไม่ต้องใช้รหัสผ่าน</li><li>บนแท็บเล็ต กด "เปิดการแจ้งเตือน" 1 ครั้ง เพื่อรับแจ้งเตือนย้ายรถ / เหตุฉุกเฉิน</li></ol>
      <form class="form-grid" id="dv-f"><div class="field"><label>รหัสบนแท็บเล็ต <span class="req">*</span></label><input class="input" name="code" required maxlength="8" autocapitalize="characters" placeholder="ABC-123"></div>
        <div class="field"><label>ชื่อเครื่อง <span class="req">*</span></label><input class="input" name="name" required minlength="2" maxlength="60" placeholder="แท็บเล็ตประตูหน้า"></div>
        <div class="field"><button class="btn primary" type="submit">${icon('link', 'i16')}จับคู่</button></div></form></div></div>
      ${admin() ? `<div class="card"><div class="card-head"><h3>${icon('list')} เครื่องที่จับคู่แล้ว</h3></div><div class="card-body">${list.length ? list.map((d) => `<div class="hm-row"><span class="grow">${esc(d.name || '')}</span><button type="button" class="btn ghost sm" data-dv="${esc(d.user_id)}">${icon('unlink', 'i16')}ถอนสิทธิ์</button></div>`).join('')
        : UI.empty('ยังไม่มีแท็บเล็ต', 'tablet')}<p class="muted small">ถอนสิทธิ์แล้วเครื่องใช้หน้าค้นหาป้ายทะเบียนไม่ได้ทันที · ลบบัญชีเครื่องได้ที่ Student Life → ทะเบียนครู</p></div></div>` : ''}`);
    document.querySelector('#dv-f').addEventListener('submit', async (e) => {
      e.preventDefault(); const f = e.target; if (!f.checkValidity()) return f.reportValidity();
      try {
        const r = await rpc('sec_pair_approve', { p_code: f.code.value, p_name: f.name.value });
        UI.toast(r === 'ok' ? 'จับคู่แล้ว แท็บเล็ตจะเข้าระบบเอง' : r === 'name' ? 'ตั้งชื่อเครื่อง 2–60 ตัว' : 'ไม่พบรหัส หรือรหัสหมดอายุ (15 นาที)', r === 'ok' ? 'success' : 'error');
        if (r === 'ok') f.reset();
      } catch (err) { UI.toast(err.message); }
    });
    document.querySelectorAll('[data-dv]').forEach((b) => b.addEventListener('click', () => UI.confirm('ถอนสิทธิ์แท็บเล็ตค้นหาป้ายทะเบียนของเครื่องนี้?', { title: 'ถอนสิทธิ์', ok: 'ถอนสิทธิ์', tone: 'danger',
      run: async () => { await rpc('sec_device_revoke', { p_user: b.dataset.dv }); T().render(); } })));
  }
  async function keysTab(shell) {
    const list = await rpc('sec_list_gate_keys');
    shell(`<div class="card"><div class="card-head"><h3>${icon('key-round')} กุญแจสำหรับคอมพิวเตอร์ไม้กั้น</h3><button type="button" class="btn primary sm" id="k-new">${icon('plus', 'i16')}ออกกุญแจ</button></div><div class="card-body">
      <p class="muted small">ให้บริษัทติดตั้งใส่กุญแจในเครื่องที่ประตูเท่านั้น · กุญแจอ่านข้อมูลนักเรียน / ครูไม่ได้ · ไม่เกิน 120 ครั้งต่อนาที · เอกสาร API: docs/gate-api-th.md ใน repo</p>
      ${list.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>ชื่อ</th><th>ขึ้นต้น</th><th>ใช้ล่าสุด</th><th>วันนี้</th><th></th></tr></thead><tbody>${list.map((k) => `<tr><td>${esc(k.name)}${k.active ? '' : ' <span class="badge b-neutral">ยกเลิกแล้ว</span>'}</td><td><code>${esc(k.key_prefix)}…</code></td>
        <td>${k.last_used_at ? esc(fmt(k.last_used_at)) : '-'}</td><td>${esc(k.calls_today)}</td><td>${k.active ? `<button type="button" class="btn ghost sm" data-kr="${esc(k.id)}">${icon('ban', 'i16')}ยกเลิก</button>` : ''}</td></tr>`).join('')}</tbody></table></div>` : UI.empty('ยังไม่มีกุญแจ', 'key-round')}</div></div>`);
    document.querySelector('#k-new').addEventListener('click', () => UI.dialog({ title: 'ออกกุญแจไม้กั้น', submitLabel: 'ออกกุญแจ',
      body: '<div class="field full"><label>ชื่อเครื่อง <span class="req">*</span></label><input class="input" name="name" required maxlength="80" placeholder="ประตูหน้า (บริษัทผู้ติดตั้ง)"></div>',
      onSubmit: async (v) => {
        const r = (await rpc('sec_issue_gate_key', { p_name: v.name }))[0];
        setTimeout(() => UI.dialog({ title: 'กุญแจ (แสดงครั้งเดียว)', cancelLabel: 'ปิด', body: `<p>คัดลอกแล้วส่งให้บริษัทผู้ติดตั้งทางที่ปลอดภัย ระบบจะไม่แสดงกุญแจนี้อีก</p><p class="temp-pw" style="word-break:break-all">${esc(r.api_key)}</p>
          <button type="button" class="btn secondary" id="k-cp">${icon('copy', 'i16')}คัดลอก</button>` }), 450);
        setTimeout(() => { const c = document.querySelector('#k-cp'); if (c) c.onclick = () => navigator.clipboard.writeText(r.api_key).then(() => { UI.copied(c); UI.toast('คัดลอกแล้ว'); }, () => UI.toast('คัดลอกไม่สำเร็จ · เลือกข้อความแล้วคัดลอกเอง', 'error')); T().render(); }, 600);
      } }));
    document.querySelectorAll('[data-kr]').forEach((b) => b.addEventListener('click', () => UI.confirm('ยกเลิกกุญแจนี้? เครื่องที่ใช้กุญแจนี้จะถามระบบไม่ได้ทันที', { title: 'ยกเลิกกุญแจ', ok: 'ยกเลิกกุญแจ', tone: 'danger',
      run: async () => { await rpc('sec_revoke_gate_key', { p_id: b.dataset.kr }); T().render(); } })));
  }
  function sosTab(shell) {
    const s = S.settings.sos || {};
    shell(`<form class="card" id="so-f"><div class="card-body form-grid"><p class="muted small full">ข้อความนี้ขึ้นในแถบแดงและหน้าเหตุเมื่อประกาศ (เก็บสำเนาไว้กับเหตุแต่ละครั้ง)</p>
      ${[['fire', 'ไฟไหม้'], ['intruder', 'บุคคลอันตราย'], ['other', 'เหตุอื่น']].map(([k, l]) => `<div class="field full"><label>${esc(l)}</label><textarea class="input" name="${k}" rows="3" maxlength="1000">${esc(s[k] || '')}</textarea></div>`).join('')}
      <div class="field full"><label>จุดรวมพล</label><input class="input" name="assembly" maxlength="1000" value="${esc(s.assembly || '')}"></div>
      <div class="field full"><button class="btn primary" type="submit">${icon('save', 'i16')}บันทึก</button></div></div></form>`);
    document.querySelector('#so-f').addEventListener('submit', async (e) => {
      e.preventDefault(); const v = Object.fromEntries(new FormData(e.target).entries());
      try { await rpc('sec_admin_settings', { p_key: 'sos', p_value: v }); await S.init(); UI.toast('บันทึกแล้ว', 'success'); } catch (err) { UI.toast(err.message); }
    });
  }

  /* import: the sticker list (Google Form export as .xlsx / .csv / .html table); newest row wins on duplicate plates; nothing personal passes through chat */
  const HEAD = { name: /ชื่อ|name/i, dept: /กลุ่ม|ฝ่าย|ตำแหน่ง|dept/i, kind: /ประเภท|type/i, plate: /ทะเบียน|plate/i, province: /จังหวัด|province/i, sticker: /สติ|sticker|ลำดับ|เลขที่/i, phone: /เบอร์|โทร|phone|tel/i, at: /ประทับเวลา|timestamp/i };
  S.importRows = (rows) => {
    let h = -1, col = {};
    for (let i = 0; i < Math.min(rows.length, 10); i++) {
      const c = {}; rows[i].forEach((v, j) => { Object.entries(HEAD).forEach(([k, re]) => { if (c[k] == null && re.test(String(v || ''))) c[k] = j; }); });
      if (c.plate != null && c.name != null) { h = i; col = c; break; }
    }
    if (h < 0) return { error: 'ไม่พบหัวตาราง (ต้องมีคอลัมน์ ชื่อ และ ทะเบียน)' };
    const out = new Map(), bad = [];
    rows.slice(h + 1).forEach((r, i) => {
      const g = (k) => (col[k] == null ? '' : String(r[col[k]] == null ? '' : r[col[k]]).trim());
      if (!g('name') && !g('plate')) return;
      const kindTxt = g('kind'), n = norm(g('plate'));
      const kind = /จักรยานยนต์|มอเตอร์|moto/i.test(kindTxt) ? 'moto' : 'car';
      let prov = g('province').replace(/^จ\.\s*/, '').replace(/^จังหวัด/, '').trim(); if (/^(กทม|กรุงเทพ)/.test(prov)) prov = 'กรุงเทพมหานคร';
      if (!plateOk(n) || !PROVINCES.includes(prov) || !g('name')) { bad.push({ row: h + 2 + i, plate: g('plate'), province: g('province') }); return; }
      // newest row wins, but a phone from an earlier row of the same plate is kept when the newest row has none (owner, 23 Dec 2026)
      const key = n + '|' + prov, prev = out.get(key);
      out.set(key, { name: g('name').slice(0, 100), dept: g('dept').slice(0, 100), kind, plate: g('plate').slice(0, 20), province: prov, sticker: (g('sticker').match(/\d+/) || [''])[0], phone: phoneOf(g('phone')) || (prev && prev.phone) || '' });
    });
    return { rows: [...out.values()], bad };
  };
  function importTab(shell) {
    shell(`<div class="card"><div class="card-body"><p>นำเข้ารายชื่อขอรับสติกเกอร์ (ไฟล์ .xlsx / .csv) — ต้องมีคอลัมน์ ชื่อ ทะเบียน (และถ้ามี: จังหวัด ประเภทรถ ฝ่าย เลขสติกเกอร์ เบอร์โทร)</p>
      <p class="muted small">เลือกไฟล์แล้วระบบตรวจกับข้อมูลในระบบก่อน (ยังไม่บันทึก) · ทะเบียนซ้ำในไฟล์ใช้แถวล่าสุด · ทะเบียนที่มีในระบบแล้วไม่เพิ่มซ้ำ แต่ใส่ / ปรับเบอร์โทรให้ · <b>รถที่ครูแจ้งเลิกใช้ หรือหัวหน้าไม่อนุมัติ จะไม่ถูกเพิ่มกลับ</b> · รถที่ครูลงทะเบียนเองและใส่เบอร์ไว้แล้ว ระบบไม่เปลี่ยนเบอร์ · ผูกบัญชีให้อัตโนมัติเมื่อชื่อตรงกับบุคลากรคนเดียว</p>
      <input type="file" class="input" id="im-f" accept=".xlsx,.xls,.csv"><div id="im-p"></div></div></div>`);
    // owner, 22 Dec 2026: "รายการที่มีครูเจ้าของแจ้งยกเลิกแล้ว และที่มีครูลงทะเบียนเข้ามาใหม่ให้ตรวจก่อนจะลงข้อมูล" → a dry run (p_dry) shows what would happen; nothing is written until นำเข้า
    const run = async (rows, dry) => {
      const tot = { added: 0, existing: 0, bad: 0, matched: 0, phones: 0, cancelled: 0, self_kept: 0, new_stickers: 0 }, cp = [];
      for (let i = 0; i < rows.length; i += 500) {
        const x = await rpc('sec_import', { p_rows: rows.slice(i, i + 500), p_dry: dry });
        Object.keys(tot).forEach((k) => { tot[k] += x[k] || 0; }); (x.cancelled_plates || []).forEach((c) => cp.push(c));
      }
      return { tot, cp };
    };
    const csv = (name, head, L) => UI.download(name, '﻿' + head + '\n' + L.map((r) => r.map((v) => `"${String(v).replace(/"/g, '""')}"`).join(',')).join('\n'));
    document.querySelector('#im-f').addEventListener('change', async (e) => {
      const file = e.target.files[0]; if (!file) return;
      const p = document.querySelector('#im-p');
      let sheets; try { sheets = await UI.readSheets(file, true); } catch (err) { return UI.toast('อ่านไฟล์ไม่ได้: ' + err.message); }
      const sh = (sheets || []).find((s) => !S.importRows(s.rows).error) || (sheets || [])[0];
      const r = sh ? S.importRows(sh.rows) : { error: 'ไฟล์ว่าง' };
      if (r.error) { p.innerHTML = `<div class="notice warn">${esc(r.error)}</div>`; return; }
      p.innerHTML = '<p class="muted">กำลังตรวจกับข้อมูลในระบบ…</p>';
      let pre; try { pre = await run(r.rows, true); } catch (err) { p.innerHTML = `<div class="notice warn">${esc('ตรวจไม่สำเร็จ: ' + (err.message || err))}</div>`; return; }
      const t = pre.tot, withPh = r.rows.filter((x) => x.phone).length;
      p.innerHTML = `<h4>ผลตรวจก่อนนำเข้า (ยังไม่บันทึก)</h4>
        <div class="tbl-wrap"><table class="tbl" data-no-page><tbody>
          <tr><td>แถวที่อ่านได้ในไฟล์</td><td><b>${r.rows.length}</b> คัน (มีเบอร์โทร ${withPh})</td></tr>
          <tr><td>จะเพิ่มเป็นรถใหม่</td><td><b>${t.added}</b> คัน (ผูกบัญชีครูได้ ${t.matched}${t.new_stickers ? ` · ไม่มีเลขสติกเกอร์ ${t.new_stickers} คัน ระบบออกเลขต่อจากล่าสุดให้` : ''})</td></tr>
          <tr><td>มีในระบบแล้ว (ไม่เพิ่มซ้ำ)</td><td>${t.existing} คัน · จะใส่ / ปรับเบอร์โทร <b>${t.phones}</b> คัน</td></tr>
          <tr><td>ครูลงทะเบียนเองและใส่เบอร์ไว้แล้ว</td><td>${t.self_kept} คัน · <b>ไม่เปลี่ยน</b>เบอร์ที่ครูใส่</td></tr>
          <tr><td>ครูแจ้งเลิกใช้ / ไม่อนุมัติไว้แล้ว</td><td>${t.cancelled ? `<span class="badge b-warning">${t.cancelled} คัน · ข้าม ไม่เพิ่มกลับ</span>` : '0'}</td></tr>
          <tr><td>แถวที่ทะเบียน / จังหวัดไม่ถูกต้อง</td><td>${r.bad.length + t.bad}</td></tr>
        </tbody></table></div>
        <div class="actions" style="flex-wrap:wrap"><button type="button" class="btn primary" id="im-go">${icon('upload', 'i16')}นำเข้า</button>
          ${pre.cp.length ? `<button type="button" class="btn secondary" id="im-can">${icon('download', 'i16')}รถที่ครูเลิกใช้ (CSV)</button>` : ''}
          ${r.bad.length ? `<button type="button" class="btn secondary" id="im-bad">${icon('download', 'i16')}แถวที่ข้าม (CSV)</button>` : ''}</div>`;
      UI.refreshIcons();
      const bb = document.querySelector('#im-bad'); if (bb) bb.onclick = () => csv('แถวที่ไม่ได้นำเข้า.csv', 'แถว,ทะเบียน,จังหวัด', r.bad.map((x) => [x.row, x.plate, x.province]));
      const cb = document.querySelector('#im-can'); if (cb) cb.onclick = () => csv('รถที่ครูเลิกใช้แล้ว.csv', 'ทะเบียน', pre.cp.map((x) => [x]));
      document.querySelector('#im-go').onclick = () => UI.confirm(`เพิ่มรถใหม่ ${t.added} คัน และใส่ / ปรับเบอร์โทร ${t.phones} คัน?`, { title: 'นำเข้า', ok: 'นำเข้า', run: async () => {
        const { tot } = await run(r.rows, false);
        await S.loadList();
        p.innerHTML = `<div class="notice">${icon('circle-check', 'i16')}<span>เพิ่ม ${tot.added} คัน${tot.new_stickers ? ` (ออกเลขสติกเกอร์ใหม่ ${tot.new_stickers})` : ''} · ผูกบัญชีอัตโนมัติ ${tot.matched} · มีในระบบแล้ว ${tot.existing} · ใส่ / ปรับเบอร์โทร ${tot.phones} คัน · ข้ามรถที่ครูเลิกใช้ ${tot.cancelled} · ไม่เปลี่ยนเบอร์ที่ครูใส่เอง ${tot.self_kept} · ไม่ถูกต้อง ${tot.bad}</span></div>`; UI.refreshIcons();
      } });
    });
  }

  /* ---- guard tablet pairing (signed out): the same pipe as the Student Life gate TV ---- */
  S.deviceScreen = async (gateEl, sbc) => {
    const ls = window.localStorage;
    let secret = ls.getItem('tk-dev-secret');
    if (!/^[0-9a-f]{64}$/.test(secret || '')) { secret = Array.from(crypto.getRandomValues(new Uint8Array(32)), (b) => b.toString(16).padStart(2, '0')).join(''); ls.setItem('tk-dev-secret', secret); }
    const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(secret))), (b) => b.toString(16).padStart(2, '0')).join('');
    let code = null, timer = null;
    const show = (inner) => { gateEl.hidden = false; gateEl.classList.add('auth-mode'); document.querySelector('.shell').hidden = true; gateEl.innerHTML = `<div class="dev-pair"><img src="img/logo-full.webp?v=20261216f" alt="" class="dev-logo">${inner}</div>`; UI.refreshIcons(); };
    const fresh = async () => {
      code = null;
      const { data, error } = await sbc.rpc('tv_pair_start', { p_hash: hash });
      if (error || !data || data.state !== 'ok') { show(`<p>${icon('wifi-off')}<br>ยังเชื่อมต่อไม่ได้ จะลองใหม่ใน 30 วินาที</p>`); setTimeout(fresh, 30000); return; }
      code = data.code;
      show(`<h1>แท็บเล็ตค้นหาป้ายทะเบียน</h1><p>หัวหน้างานรักษาความปลอดภัย: TK ONE → งานรักษาความปลอดภัย → ตั้งค่า → <b>แท็บเล็ตค้นหาป้ายทะเบียน</b> แล้วใส่รหัสนี้</p>
        <div class="dev-code">${esc(code.slice(0, 3))}-${esc(code.slice(3))}</div><p class="muted">รหัสใช้ได้ 15 นาที หมดแล้วสร้างใหม่ให้เอง · ไม่ต้องใส่รหัสผ่านบนเครื่องนี้</p>`);
    };
    const poll = async () => {
      if (!code) return;
      const { data: stt } = await sbc.rpc('tv_pair_status', { p_code: code, p_hash: hash });
      if (stt === 'ready') {
        clearInterval(timer); show('<p>กำลังเชื่อมต่อ…</p>');
        try {
          const res = await fetch(SA_CONFIG.supabaseUrl + '/functions/v1/tv-activate', { method: 'POST', headers: { apikey: SA_CONFIG.supabaseKey, 'Content-Type': 'application/json' }, body: JSON.stringify({ code, secret }) });
          const body = await res.json().catch(() => ({}));
          if (!res.ok || !body.token) throw new Error(body.error || 'server');
          ls.setItem('sa-remember', '1'); ls.setItem('sa-tv', '1');
          const { error } = await sbc.auth.verifyOtp({ token_hash: body.token, type: 'email' });
          if (error) throw error;
          ls.setItem('tk-dev-secret', '');
          location.hash = '#/sec/gate'; location.reload();
        } catch (e) { show('<p>เชื่อมต่อไม่สำเร็จ จะเริ่มใหม่ใน 10 วินาที</p>'); setTimeout(() => location.reload(), 10000); }
      } else if (['expired', 'invalid', 'used'].includes(stt)) fresh();
    };
    timer = setInterval(poll, 3000);
    await fresh();
  };
})();
