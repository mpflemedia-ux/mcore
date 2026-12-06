/* POS mobile bar (UI audit phase 4, UI-05) — v1
   ≤900px: sticky bottom bar (item count, total, Pay) + the existing .pos-cart opens as a bottom sheet.
   Laptop (>900px) keeps the 2-column layout untouched. _posCheckout / _posRenderCart logic unchanged:
   the bar only reads #pos-total and _posCart after each render. */
(function () {
  if (window.PMB) return;
  var MQ = window.matchMedia('(max-width:900px)');
  var bm = function () { return (window.APP && APP.language) === 'bm'; };

  var css = document.createElement('style'); css.id = 'pmb-css';
  css.textContent = [
    '.pmb-bar,.pmb-bg,.pmb-close{display:none}',
    '@media (max-width:900px){',
    ' body.pmb-on .pmb-bar{display:flex;position:fixed;left:0;right:0;bottom:0;z-index:1980;align-items:center;gap:12px;',
    '  padding:10px 16px calc(10px + env(safe-area-inset-bottom,0px));background:var(--bg-card);border-top:1px solid var(--border);box-shadow:var(--shadow-lg)}',
    ' .pmb-sum{flex:1 1 auto;min-width:0;display:flex;flex-direction:column;align-items:flex-start;gap:0;background:none;border:0;color:var(--text);text-align:left;min-height:44px;justify-content:center;cursor:pointer;padding:0}',
    ' .pmb-cnt{font-size:12px;color:var(--text-2);display:flex;align-items:center;gap:4px;white-space:nowrap}',
    ' .pmb-tot{font-family:"Space Grotesk",sans-serif;font-size:18px;font-weight:700;white-space:nowrap}',
    ' .pmb-pay{flex:0 0 auto;min-height:48px;padding:0 22px;white-space:nowrap;font-weight:700}',
    ' body.pmb-on .pos-wrap .pos-cart{display:none}',
    ' body.pmb-on.pmb-open .pmb-bg{display:block;position:fixed;inset:0;background:rgba(0,0,0,.45);z-index:1985}',
    ' body.pmb-on.pmb-open .pos-wrap .pos-cart{display:flex;position:fixed!important;left:0;right:0;bottom:0;top:auto!important;z-index:1990;',
    '  max-height:calc(100dvh - 48px)!important;height:auto!important;min-height:0!important;border-radius:var(--radius-lg) var(--radius-lg) 0 0;',
    '  padding-bottom:env(safe-area-inset-bottom,0px)!important;box-shadow:var(--shadow-lg)}',
    ' body.pmb-on.pmb-open .pos-cart .pos-cart-body{min-height:80px}',
    ' body.pmb-on.pmb-open .pmb-bar{display:none}',
    ' body.pmb-on .pmb-close{display:inline-flex;align-items:center;justify-content:center;min-width:44px;min-height:44px;margin:-10px -8px -10px 4px;border:0;background:none;color:var(--text-2);font-size:20px;cursor:pointer}',
    ' body.pmb-on.pmb-open{overflow:hidden}',
    ' body.pmb-on #ai-chat-fab{bottom:calc(96px + env(safe-area-inset-bottom,0px))}',
    ' body.pmb-on #dash-home-fab{bottom:calc(156px + env(safe-area-inset-bottom,0px))}',
    ' body.pmb-on #scroll-top-btn{bottom:calc(216px + env(safe-area-inset-bottom,0px))}',
    '}'
  ].join('');
  document.head.appendChild(css);

  var bar, bg;
  function build() {
    if (bar) return;
    bg = document.createElement('div'); bg.className = 'pmb-bg'; bg.onclick = close;
    bar = document.createElement('div'); bar.className = 'pmb-bar no-print'; bar.setAttribute('role', 'region');
    bar.innerHTML = '<button type="button" class="pmb-sum"><span class="pmb-cnt"></span><span class="pmb-tot">RM 0.00</span></button>' +
      '<button type="button" class="btn btn-primary pmb-pay"><i class="ti ti-cash"></i> <span class="pmb-pay-l"></span></button>';
    bar.querySelector('.pmb-sum').onclick = open;
    bar.querySelector('.pmb-pay').onclick = function () { open(true); };
    document.body.appendChild(bg); document.body.appendChild(bar);
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && document.body.classList.contains('pmb-open')) close(); });
  }
  function count() { try { return (typeof _posCart !== 'undefined' && _posCart) ? _posCart.reduce(function (s, c) { return s + (Number(c.qty) || 0); }, 0) : 0; } catch (e) { return 0; } }
  function addClose() {
    var head = document.querySelector('#main .pos-cart-head');
    if (!head || head.querySelector('.pmb-close')) return;
    var b = document.createElement('button'); b.type = 'button'; b.className = 'pmb-close';
    b.innerHTML = '<i class="ti ti-x"></i>'; b.onclick = close; head.appendChild(b);
  }
  function update() {
    var on = MQ.matches && !!document.querySelector('#main .pos-wrap');
    document.body.classList.toggle('pmb-on', on);
    if (!on) { document.body.classList.remove('pmb-open'); return; }
    build(); addClose();
    var n = count(), isBm = bm();
    var tot = document.getElementById('pos-total');
    bar.querySelector('.pmb-cnt').innerHTML = '<i class="ti ti-shopping-cart"></i> ' + n + ' ' + (isBm ? 'item' : (n === 1 ? 'item' : 'items'));
    bar.querySelector('.pmb-tot').textContent = tot ? tot.textContent : 'RM 0.00';
    bar.querySelector('.pmb-pay-l').textContent = isBm ? 'Bayar' : 'Pay';
    bar.setAttribute('aria-label', isBm ? 'Ringkasan troli' : 'Cart summary');
    bar.querySelector('.pmb-sum').setAttribute('aria-label', isBm ? 'Buka troli' : 'Open cart');
    var x = document.querySelector('#main .pmb-close'); if (x) { x.title = isBm ? 'Tutup' : 'Close'; x.setAttribute('aria-label', x.title); }
    if (!n) document.body.classList.remove('pmb-open');
  }
  function open(toPay) {
    if (!document.body.classList.contains('pmb-on')) return;
    document.body.classList.add('pmb-open');
    var cart = document.querySelector('#main .pos-cart');
    if (cart) cart.setAttribute('role', 'dialog');
    setTimeout(function () {
      var t = toPay === true ? document.getElementById('pos-checkout-btn') : document.querySelector('#main .pmb-close');
      if (t) { try { t.focus({ preventScroll: true }); } catch (e) {} }
      if (toPay === true) { var f = document.querySelector('#main .pos-cart-foot'); if (f) f.scrollIntoView({ block: 'end' }); }
    }, 30);
  }
  function close() {
    document.body.classList.remove('pmb-open');
    var cart = document.querySelector('#main .pos-cart'); if (cart) cart.removeAttribute('role');
  }

  function hook() {
    if (typeof window._posRenderCart !== 'function' || window._posRenderCart._pmb) return !!(window._posRenderCart && window._posRenderCart._pmb);
    var orig = window._posRenderCart;
    var w = function () { var r = orig.apply(this, arguments); try { update(); } catch (e) {} return r; };
    w._pmb = 1; window._posRenderCart = w; return true;
  }
  hook();
  var t0 = 0, mo = new MutationObserver(function () { clearTimeout(t0); t0 = setTimeout(function () { hook(); update(); }, 60); });
  function watch() { var m = document.getElementById('main'); if (m) mo.observe(m, { childList: true }); else setTimeout(watch, 300); }
  watch();
  if (MQ.addEventListener) MQ.addEventListener('change', update); else if (MQ.addListener) MQ.addListener(update);
  window.PMB = { update: update, open: open, close: close };
})();
