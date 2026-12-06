/* public-err.js — shared error state for public link pages (public.html, public-sd/pv/svc/report/recon, dk-public).
   Mobile margin, human EN/BM copy instead of technical messages ("Missing token.", raw DB errors), EN/BM toggle.
   Language follows each page's own rule (?lang=bm|en, default EN) so copy never disagrees with the page. v1 */
(function () {
  if (window.PUBERR) return;
  var PUBERR = window.PUBERR = { v: 1 };
  var qs = new URLSearchParams(location.search);
  var bm = qs.get('lang') === 'bm';
  function L(en, b) { return bm ? b : en; }
  var css = document.createElement('style');
  css.textContent =
    '@media (max-width:640px){.err,.msg{margin:32px 16px!important;padding:20px!important;box-sizing:border-box}}' +
    '.err h2{font-size:20px;line-height:1.3;margin:0 0 8px}.err p{font-size:15px;line-height:1.5;margin:0}' +
    '.puberr-lang{display:flex;justify-content:flex-end;gap:6px;margin:0 0 12px}' +
    '.puberr-lang a{font-size:12px;font-weight:700;color:inherit;opacity:.65;text-decoration:none;padding:6px 12px;min-height:32px;' +
    'border:1px solid currentColor;border-radius:999px;white-space:nowrap;display:inline-flex;align-items:center}' +
    '.puberr-lang a.on{opacity:1}' +
    '@media (max-width:640px){.puberr-lang a{min-height:44px;min-width:44px;justify-content:center}}';
  document.head.appendChild(css);
  // Technical texts that must never reach a customer
  var TECH = /missing token|token tiada|not found|tidak dijumpai|pgrst|jwt|permission|violates|function|null|undefined|fetch|network|syntax|relation|column|uuid|rpc|42501|23505|expired/i;
  function langUrl(l) { var q = new URLSearchParams(location.search); q.set('lang', l); return location.pathname + '?' + q.toString() + location.hash; }
  function fix(el) {
    if (!el || el.getAttribute('data-puberr')) return;
    if (el.offsetParent === null && getComputedStyle(el).display === 'none') return; // inline field errors (dk-public) stay as-is
    var h = el.querySelector('h2'), p = el.querySelector('p');
    if (!h && !p) return;
    el.setAttribute('data-puberr', '1');
    if (h) h.textContent = L("This link can't be opened", 'Pautan ini tidak dapat dibuka');
    if (p) {
      var t = (p.textContent || '').trim();
      var human = t.length > 40 && !TECH.test(t.replace(/expired|tamat tempoh/ig, ''));
      if (!human) p.textContent = L('The link is incomplete or has expired. Please ask the sender for a new link.',
        'Pautan tidak lengkap atau telah tamat tempoh. Sila minta pautan baharu daripada pengirim.');
    }
    if (!document.querySelector('.lang,.puberr-lang')) {
      var bar = document.createElement('div');
      bar.className = 'puberr-lang';
      bar.innerHTML = '<a href="' + langUrl('en') + '" class="' + (bm ? '' : 'on') + '" aria-pressed="' + (!bm) + '">EN</a>' +
        '<a href="' + langUrl('bm') + '" class="' + (bm ? 'on' : '') + '" aria-pressed="' + bm + '">BM</a>';
      el.insertBefore(bar, el.firstChild);
    }
  }
  function scan() { var list = document.querySelectorAll('div.err'); for (var i = 0; i < list.length; i++) fix(list[i]); }
  PUBERR.scan = scan;
  function start() {
    scan();
    try { new MutationObserver(scan).observe(document.body, { childList: true, subtree: true }); } catch (e) {}
  }
  if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);
})();
