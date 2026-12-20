/* night mode (owner, 20 Dec 2026): set before the page paints so it never flashes light; the button in the top bar toggles it (repair.js) */
(function () {
  var t = null;
  try { t = localStorage.getItem('tk-theme'); } catch (e) { /* private mode */ }
  if (t === 'dark') document.documentElement.setAttribute('data-theme', 'dark');
})();
