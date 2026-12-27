// builds js/vendor/lucide-sub.js: only the icons whose names appear as string literals in js/*.js or index.html
const fs = require('fs');
const g = {}, m = { exports: {} };
new Function('globalThis', 'self', 'window', 'module', 'exports', 'define', fs.readFileSync('js/vendor/lucide-0.460.0.min.js', 'utf8'))(g, g, g, m, m.exports, undefined);
const icons = m.exports.icons;
const pascal = (s) => s.replace(/(^\w|-\w)/g, (x) => x.replace('-', '').toUpperCase());
let src = fs.readFileSync('index.html', 'utf8');
for (const f of fs.readdirSync('js')) if (f.endsWith('.js')) src += '\n' + fs.readFileSync('js/' + f, 'utf8');
const names = new Set();
for (const [, s] of src.matchAll(/['"`]([a-z0-9][a-z0-9-]{0,40})['"`]/g)) if (icons[pascal(s)]) names.add(s);
for (const [, s] of src.matchAll(/data-lucide="([a-z0-9-]+)"/g)) if (icons[pascal(s)]) names.add(s);
const sub = {};
[...names].sort().forEach((n) => { sub[n] = icons[pascal(n)][2]; });
const out = `/* Lucide v0.460.0 (ISC, https://lucide.dev) — only the icons TK ONE SERVICES uses, made by tools/mklucide.js.
   A name that is not here loads the full js/vendor/lucide-0.460.0.min.js once and draws with it. */
(function () {
  var I = ${JSON.stringify(sub)};
  var NS = 'http://www.w3.org/2000/svg', full = null, missing = false;
  var base = { xmlns: NS, width: 24, height: 24, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': 2, 'stroke-linecap': 'round', 'stroke-linejoin': 'round' };
  function draw(el) {
    var name = el.getAttribute('data-lucide'), kids = I[name];
    if (!kids) { missing = true; if (api.miss.indexOf(name) < 0) api.miss.push(name); return; }
    var svg = document.createElementNS(NS, 'svg'), k;
    for (k in base) svg.setAttribute(k, base[k]);
    for (var i = 0; i < el.attributes.length; i++) { var a = el.attributes[i]; if (a.name !== 'class') svg.setAttribute(a.name, a.value); }
    svg.setAttribute('class', ['lucide', 'lucide-' + name, el.getAttribute('class') || ''].join(' ').trim().replace(/\\s+/g, ' '));
    kids.forEach(function (c) { var e = document.createElementNS(NS, c[0]); for (var p in c[1]) e.setAttribute(p, c[1][p]); svg.appendChild(e); });
    el.parentNode.replaceChild(svg, el);
  }
  function loadFull() {
    if (full) return;
    full = document.createElement('script');
    full.src = 'js/vendor/lucide-0.460.0.min.js';
    full.integrity = 'sha384-ieG+IKD0d/ZPXyCBTMVAbqsQdns8QGJR/e26WMw7M4fkaI/rHcS/YIoi+ah9WGge';
    full.onload = function () { var L = window.lucide; window.lucide = api; api.createIcons = function () { L.createIcons({ icons: L.icons }); }; api.createIcons(); };
    document.head.appendChild(full);
  }
  var api = { names: Object.keys(I), miss: [], createIcons: function () {
    missing = false;
    Array.prototype.forEach.call(document.querySelectorAll('i[data-lucide]'), draw);
    if (missing) loadFull();
  } };
  window.lucide = api;
})();
`;
fs.writeFileSync('js/vendor/lucide-sub.js', out);
console.log(names.size + ' icons, ' + out.length + ' bytes');
