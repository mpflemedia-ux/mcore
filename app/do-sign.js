/* do-sign.js — Delivery Order: PV-style Send link per signature slot, drawn signatures, print/PDF images. EN/BM. v1 */
(function () {
  if (window.DOSign) return;
  function bm() { try { return APP.language === 'bm'; } catch (e) { return false; } }
  function L(en, b) { return bm() ? b : en; }
  function esc(s) { return DOSignForm.esc(s); }
  function tid() { try { return APP.tenant.id; } catch (e) { return null; } }
  function toast(m, k) { try { showToast(m, k || 'success'); } catch (e) {} }
  function isPA() { try { return String(APP.user.role || '').toLowerCase() === 'platform_admin' || !!(window.WAD && WAD.inSupport && WAD.inSupport()); } catch (e) { return false; } }
  var IMG = {};
  var css = '.dos-img{--dos-paper:white;display:block;max-width:180px;width:100%;height:64px;object-fit:contain;object-position:left center;background:var(--dos-paper);border-radius:var(--radius-sm,6px)}' +
    '.dks-a .dos-b{min-height:40px}.dos-att{align-self:flex-start;min-height:40px;white-space:nowrap}';
  function addCss() { if (document.getElementById('do-sign-css')) return; var s = document.createElement('style'); s.id = 'do-sign-css'; s.textContent = css; document.head.appendChild(s); }
  function labels(slot) { return slot === 'received' ? ['Received by', 'Diterima oleh'] : ['Delivered by', 'Dihantar oleh']; }
  function errMsg(e) {
    var m = String(e && e.message || e || '');
    if (/already signed/.test(m)) return L('Already signed.', 'Sudah ditandatangani.');
    if (/name required/.test(m)) return L('Type your full name to sign.', 'Taip nama penuh untuk tandatangan.');
    if (/no access|not found/.test(m)) return L('You do not have access to this document.', 'Anda tiada akses kepada dokumen ini.');
    return m;
  }
  async function call(fn, args) { var r = await sb.rpc(fn, args); if (r.error) throw r.error; return r.data; }
  function dataUrl(blob) { return new Promise(function (res) { var f = new FileReader(); f.onload = function () { res(String(f.result || '')); }; f.onerror = function () { res(''); }; f.readAsDataURL(blob); }); }
  async function image(path) {
    if (!path) return '';
    if (IMG[path]) return IMG[path];
    try {
      var r = await sb.storage.from('doc-files').download(path);
      if (r.error || !r.data) return '';
      var u = await dataUrl(r.data); if (u) IMG[path] = u; return u;
    } catch (e) { return ''; }
  }
  async function state(id) {
    addCss();
    var st = await call('do_sign_state', { p_id: id });
    if (st && st.slots) await Promise.all(st.slots.map(async function (s) { if (s.storage_path) s.img = await image(s.storage_path); }));
    return st;
  }
  function signedHtml(s) {
    return (s.img ? '<img class="dos-img" src="' + esc(s.img) + '" alt="' + esc(L('Signature', 'Tandatangan')) + '">' : '') +
      (s.attachment_path ? '<button type="button" class="btn btn-outline btn-sm dos-att" data-a="do-att"><i class="ti ti-paperclip"></i> ' + esc(L('View attachment', 'Lihat lampiran')) + '</button>' : '');
  }
  function sendHtml() {
    return '<button type="button" class="btn btn-outline btn-sm dos-b" data-a="do-send"><i class="ti ti-brand-whatsapp"></i> ' + esc(L('Send link', 'Hantar pautan')) + '</button>';
  }
  async function attachment(path) {
    var w = window.open('', '_blank');
    try {
      var r = await sb.storage.from('doc-files').createSignedUrl(path, 600);
      if (r.error || !r.data) throw r.error || new Error('attachment');
      if (w) { w.opener = null; w.location.href = r.data.signedUrl; } else window.location.href = r.data.signedUrl;
    } catch (e) { if (w) w.close(); toast(L('Could not open the attachment.', 'Tidak dapat membuka lampiran.'), 'error'); }
  }
  function sign(id, s, ref, done) {
    if (typeof canAccess === 'function' && !canAccess('logistics')) return;
    var t = tid(), bg = document.createElement('div'); bg.className = 'dks-bg';
    bg.innerHTML = '<div class="dks-m" role="dialog" aria-modal="true"><h3>' + esc(L('Sign', 'Tandatangan') + ' · ' + s.label) + '</h3>' +
      (ref ? '<p>' + esc(ref) + '</p>' : '') + '<div data-form></div></div>';
    document.body.appendChild(bg);
    var close = function () { bg.remove(); }, u = {};
    try { u = APP.user || {}; } catch (e) {}
    DOSignForm.mount(bg.querySelector('[data-form]'), {
      bm: bm(), slot: s.slot, name: u.full_name || u.name || '', prefix: t + '/do-signatures/' + id + '/', cancel: close, error: errMsg,
      submit: async function (v) {
        if (String(tid()) !== String(t)) throw new Error(L('The company has changed. Reopen the delivery order.', 'Syarikat telah bertukar. Buka semula pesanan penghantaran.'));
        var r = await call('do_sign_app', { p_id: id, p_slot: s.slot, p_name: v.name, p_note: v.note, p_path: v.path, p_attach: v.attach });
        var st = await state(id).catch(function () { return r.state; });
        close(); toast(L('Signed', 'Ditandatangani') + ' (' + r.done + '/' + r.total + ')');
        if (done) done(st);
      }
    });
  }
  function text(lang, o) {
    var en = lang !== 'bm', lb = labels(o.slot)[en ? 0 : 1], co = window.WAD && WAD.company ? WAD.company() : 'M-Core';
    if (en) return (o.remind ? 'Hi, reminder: ' : 'Hi, ') + 'please review the delivery order ' + o.ref + ' and sign as ' + lb + ' via the link below (no login needed, valid 30 days).\nView & sign: ' + o.url + '\nThank you. – ' + co;
    return (o.remind ? 'Salam, peringatan: ' : 'Salam, ') + 'sila semak pesanan penghantaran ' + o.ref + ' dan tandatangan sebagai ' + lb + ' melalui pautan di bawah (tidak perlu log masuk, sah 30 hari).\nSemak & tandatangan: ' + o.url + '\nTerima kasih. – ' + co;
  }
  function url(tok, lang) {
    var W = window.WAD, th = W && typeof W.theme === 'function' ? W.theme() : null;
    var b = W && W.base ? W.base() : (location.origin + location.pathname).replace(/index\.html$/, '').replace(/\/?$/, '/');
    return b + 'public-do-sign.html?do_sign=' + encodeURIComponent(tok) + '&lang=' + (lang === 'bm' ? 'bm' : 'en') + (th ? '&theme=' + th : '');
  }
  function addLabels() {
    var add = { en: { doSignSend: 'Request signature', doSignSendD: 'Delivery order summary + link — signer signs without login (30 days, one use)' },
      bm: { doSignSend: 'Minta tandatangan', doSignSendD: 'Ringkasan pesanan penghantaran + pautan — tandatangan tanpa log masuk (30 hari, sekali guna)' } };
    ['en', 'bm'].forEach(function (l) {
      [window.__WAD_S && window.__WAD_S[l], (function () { try { return LANG[l].waDoc; } catch (e) { return null; } })()].forEach(function (d) {
        if (d) Object.keys(add[l]).forEach(function (k) { if (d[k] == null) d[k] = add[l][k]; });
      });
    });
  }
  async function share(id, s, ref) {
    if (typeof canAccess === 'function' && !canAccess('logistics')) return;
    var t = tid(), W = window.WAD, link = null;
    try {
      var r = await sb.from('delivery_orders').select('do_no,customers(name,phone)').eq('id', id).eq('tenant_id', t).is('deleted_at', null).maybeSingle();
      if (r.error) throw r.error;
      if (!r.data) throw new Error('document not found');
      if (String(tid()) !== String(t)) throw new Error(L('The company has changed. Reopen the delivery order.', 'Syarikat telah bertukar. Buka semula pesanan penghantaran.'));
      var c = s.slot === 'received' ? (r.data.customers || {}) : {}, no = r.data.do_no || ref || 'DO';
      var mk = function (lang) {
        if (!link) link = call('do_sign_link_create', { p_id: id, p_slot: s.slot, p_lang: lang }).catch(function (e) { link = null; throw e; });
        return link;
      };
      var build = async function (k, lang) {
        var l = await mk(lang);
        return { text: text(lang, { slot: s.slot, ref: no, url: url(l.token, lang), remind: k === 'reminder' }), link_id: null, expires_at: l.expires_at };
      };
      if (isPA() || !W || typeof W.open !== 'function') {
        // Platform admin: no share log, so the tenant does not see this action.
        var b = await build('sign_req', bm() ? 'bm' : 'en');
        var ph = W && W.phone ? W.phone(c.phone) : { d: '' };
        var wa = 'https://wa.me/' + (ph.st === 'ok' ? ph.d : '') + '?text=' + encodeURIComponent(b.text);
        var opened = window.open(wa, '_blank');
        if (!opened && typeof _promptSheet === 'function') _promptSheet(L('Copy this link', 'Salin pautan ini'), url((await mk()).token, bm() ? 'bm' : 'en'));
        return;
      }
      addLabels();
      W.open({
        docType: 'do', docId: id, docRef: labels(s.slot)[bm() ? 1 : 0] + ' · ' + no,
        to: c.name || null, phone: c.phone || '', recipientKind: s.slot === 'received' ? 'customer' : 'other',
        k: 'sign_req', tpls: [{ k: 'sign_req', label: 'doSignSend', desc: 'doSignSendD' }], build: build
      });
    } catch (e) { toast(errMsg(e), 'error'); }
  }
  function sync(el, id, st, p, model) {
    if (!st || !st.do_sign || !st.do_status) return;
    var label = { pending: L('Pending', 'Menunggu'), in_transit: L('In Transit', 'Dalam Perjalanan'), delivered: L('Delivered', 'Dihantar') }[st.do_status];
    if (!label) return;
    var sel = document.getElementById('do-status-select');
    if (sel && String(sel.dataset.dkDo || '') === String(id)) sel.value = st.do_status;
    var w = el && el.closest ? el.closest('.dk-doc') : null;
    if (!w && p && p.previousElementSibling && p.previousElementSibling.classList.contains('dk-doc')) w = p.previousElementSibling;
    if (w) w.querySelectorAll('.dk-doc-meta > div').forEach(function (r) {
      var k = r.querySelector('span'), v = r.querySelector('b');
      if (k && v && k.textContent === 'Status') v.textContent = label;
    });
    if (p) p.querySelectorAll('.pdoc-meta strong').forEach(function (v) {
      var k = v.previousSibling;
      if (k && k.nodeType === 3 && k.textContent === 'Status: ') v.textContent = label;
    });
    if (model && model.meta) model.meta.forEach(function (x) { if (x.k === 'Status') x.v = label; });
  }
  function bind(el, id, st, p) {
    sync(el, id, st, p, null);
    el.querySelectorAll('[data-slot]').forEach(function (b) {
      var s = st.slots.filter(function (x) { return x.slot === b.dataset.slot; })[0]; if (!s) return;
      var a = b.querySelector('[data-a=do-att]'); if (a) a.onclick = function () { attachment(s.attachment_path); };
      var w = b.querySelector('[data-a=do-send]');
      if (w) w.onclick = function () {
        w.disabled = true;
        Promise.resolve(share(id, s, el.dataset.ref || '')).then(function () { w.disabled = false; });
      };
    });
  }
  window.DOSign = { sync: sync, state: state, sign: sign, share: share, signedHtml: signedHtml, sendHtml: sendHtml, bind: bind };
})();
