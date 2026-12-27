/* งานโภชนาการและอนามัย (owner, 27 Dec 2026; spec docs/specs/2026-12-27-nutrition-design.md). Loaded by js/repair.js only when a #/nt page opens.
   Every right is decided in the database (nt_* functions); hiding a button here is only for looks. Everything from the database or a file goes through esc(). */
(function () {
  'use strict';
  const { Store, setPage } = window.TK;
  const { esc, icon } = UI;
  const TITLE = 'งานโภชนาการและอนามัย';
  const PAGES = { '': 'ภาพรวมร้านอาหาร', check: 'ตรวจร้าน', reports: 'เรื่องที่นักเรียนแจ้ง', report: 'รายงาน', settings: 'ตั้งค่างานโภชนาการ' };
  const boxed = (html) => `<div class="card"><div class="card-body">${html}</div></div>`;

  function route(sub, q) {
    const page = String(sub || '').replace(/^\//, '').split('/')[0];
    const me = Store.ntMe;
    if (!me || !me.staff) return setPage(TITLE, boxed(UI.empty('เฉพาะทีมงานโภชนาการและอนามัย', 'lock')));
    if (!(page in PAGES)) { location.replace('#/nt'); return; }
    setPage(PAGES[page] || TITLE, boxed(`<p class="muted">${icon('construction', 'i16')} ${esc(PAGES[page])} · กำลังสร้าง</p>`));
  }
  function refresh() { if (/^#\/nt(\/|$|\?)/.test(location.hash)) window.TK.render(); }

  window.Nutrition = { route, refresh };
})();
