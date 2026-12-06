/* public-err.js — shared error state for public link pages (public.html, public-sd/pv/svc/report/recon, dk-public).
   Mobile margin, human EN/BM copy instead of technical messages ("Missing token.", raw DB errors), EN/BM toggle.
   Language follows each page's own rule (?lang=bm|en, default EN) so copy never disagrees with the page.
   v2: tiny themed EN/BM dialog (PUBERR.dialog) so public pages never show native alert/confirm/prompt;
   exposes _confirmSheet/_promptSheet/_alertSheet only when the app (index.html) has not defined them. */
(function () {
  if (window.PUBERR) return;
  var PUBERR = window.PUBERR = { v: 2 };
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
  /* ---------- dialog (fixed light paper colours; public pages are not themed) ---------- */
  var dcss = document.createElement('style');
  dcss.textContent =
    '.puberr-dlg{position:fixed;inset:0;z-index:2147483640;background:rgba(15,23,42,.5);display:flex;align-items:center;justify-content:center;padding:16px;box-sizing:border-box}' +
    '.puberr-dlg>div{background:#fff;color:#0F172A;border-radius:14px;max-width:420px;width:100%;padding:20px;box-shadow:0 10px 30px rgba(0,0,0,.2);font:15px/1.5 Inter,system-ui,sans-serif}' +
    '.puberr-dlg p{margin:0 0 14px;white-space:pre-line;overflow-wrap:anywhere}.puberr-dlg input{width:100%;box-sizing:border-box;font-size:16px;padding:10px 12px;border:1px solid #CBD5E1;border-radius:8px;margin:0 0 14px;color:#0F172A;background:#fff}' +
    '.puberr-dlg .b{display:flex;gap:8px;justify-content:flex-end;flex-wrap:wrap}.puberr-dlg button{min-height:44px;padding:0 18px;border-radius:8px;font-weight:600;font-size:15px;cursor:pointer;white-space:nowrap;border:1px solid #CBD5E1;background:#fff;color:#0F172A}' +
    '.puberr-dlg button.ok{background:#0E7490;border-color:#0E7490;color:#fff}.puberr-dlg button.ok.dg{background:#DC2626;border-color:#DC2626}' +
    '@media (max-width:640px){.puberr-dlg{align-items:flex-end;padding:0}.puberr-dlg>div{border-radius:14px 14px 0 0;max-width:none;padding-bottom:calc(20px + env(safe-area-inset-bottom,0px))}.puberr-dlg button{flex:1 1 auto}}';
  document.head.appendChild(dcss);
  PUBERR.dialog = function (o) {
    return new Promise(function (resolve) {
      var kind = o.kind || 'alert', prev = document.activeElement;
      var w = document.createElement('div'); w.className = 'puberr-dlg';
      w.innerHTML = '<div role="' + (kind === 'prompt' ? 'dialog' : 'alertdialog') + '" aria-modal="true"><p></p>' + (kind === 'prompt' ? '<input type="text" autocomplete="off">' : '') +
        '<div class="b">' + (kind === 'alert' ? '' : '<button type="button" data-r="0"></button>') + '<button type="button" class="ok' + (o.danger ? ' dg' : '') + '" data-r="1"></button></div></div>';
      w.querySelector('p').textContent = String(o.message == null ? '' : o.message);
      var inp = w.querySelector('input'); if (inp) inp.value = o.value == null ? '' : String(o.value);
      var c = w.querySelector('[data-r="0"]'); if (c) c.textContent = L('Cancel', 'Batal');
      w.querySelector('[data-r="1"]').textContent = 'OK';
      function done(ok) { document.removeEventListener('keydown', key, true); w.remove(); try { prev && prev.focus && prev.focus(); } catch (e) {} resolve(kind === 'prompt' ? (ok ? inp.value : null) : (kind === 'alert' ? true : ok)); }
      function key(e) {
        if (e.key === 'Escape') { e.preventDefault(); done(false); }
        else if (e.key === 'Enter' && e.target.tagName !== 'BUTTON') { e.preventDefault(); done(true); }
        else if (e.key === 'Tab') { var f = [].slice.call(w.querySelectorAll('input,button')), i = f.indexOf(document.activeElement); if (e.shiftKey && i <= 0) { e.preventDefault(); f[f.length - 1].focus(); } else if (!e.shiftKey && i === f.length - 1) { e.preventDefault(); f[0].focus(); } }
      }
      w.addEventListener('click', function (e) { var b = e.target.closest('[data-r]'); if (b) done(b.getAttribute('data-r') === '1'); else if (e.target === w) done(false); });
      document.addEventListener('keydown', key, true);
      document.body.appendChild(w);
      setTimeout(function () { var t = inp || c || w.querySelector('[data-r="1"]'); t.focus(); if (inp) inp.select(); }, 20);
    });
  };
  if (typeof window._confirmSheet !== 'function') window._confirmSheet = function (m, o) { return PUBERR.dialog({ kind: 'confirm', message: m, danger: o && o.danger }); };
  if (typeof window._promptSheet !== 'function') window._promptSheet = function (m, v) { return PUBERR.dialog({ kind: 'prompt', message: m, value: v }); };
  if (typeof window._alertSheet !== 'function') window._alertSheet = function (m) { return PUBERR.dialog({ kind: 'alert', message: m }); };

  function scan() { var list = document.querySelectorAll('div.err'); for (var i = 0; i < list.length; i++) fix(list[i]); }
  PUBERR.scan = scan;
  function start() {
    scan();
    try { new MutationObserver(scan).observe(document.body, { childList: true, subtree: true }); } catch (e) {}
  }
  if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);
})();
