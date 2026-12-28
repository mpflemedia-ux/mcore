/* do-sign-pub.js — public-do-sign.html?do_sign=<token>: sign one Delivery Order slot without login. EN/BM. v1 */
(function () {
  var qs = new URLSearchParams(location.search), tok = (qs.get('do_sign') || '').trim(), bm = qs.get('lang') === 'bm';
  var root = document.getElementById('root');
  function L(en, b) { return bm ? b : en; }
  var esc = DOSignForm.esc;
  document.documentElement.lang = bm ? 'ms' : 'en';
  function dt(v, time) {
    if (!v) return '';
    try { var d = new Date(v); return time ? d.toLocaleString('en-GB', { timeZone: 'Asia/Kuala_Lumpur', day: '2-digit', month: '2-digit', year: 'numeric', hour: 'numeric', minute: '2-digit', hour12: true }) : d.toLocaleDateString('en-GB', { timeZone: 'Asia/Kuala_Lumpur' }); } catch (e) { return ''; }
  }
  function msg(code) {
    return code === 'used' ? L('This link has already been used.', 'Pautan ini telah digunakan.')
      : code === 'expired' ? L('This link has expired. Ask the sender for a new link.', 'Pautan ini telah tamat tempoh. Minta pautan baharu daripada pengirim.')
      : code === 'signed' ? L('This signature has already been recorded.', 'Tandatangan ini telah direkodkan.')
      : code === 'name' ? L('Please enter your full name.', 'Sila masukkan nama penuh anda.')
      : code === 'network' ? L('Network error. Please try again.', 'Ralat rangkaian. Sila cuba lagi.')
      : L('This link is invalid or has been replaced. Ask the sender for a new link.', 'Pautan ini tidak sah atau telah diganti. Minta pautan baharu daripada pengirim.');
  }
  function langBar() {
    return '<div class="lang">' + ['en', 'bm'].map(function (l) {
      var p = new URLSearchParams(location.search); p.set('lang', l);
      return '<a class="' + ((l === 'bm') === bm ? 'on' : '') + '" href="?' + esc(p.toString()) + '">' + (l === 'bm' ? 'BM' : 'EN') + '</a>';
    }).join('') + '</div>';
  }
  function kv(k, v) { return v ? '<div><span>' + esc(k) + '</span><b>' + esc(v) + '</b></div>' : ''; }
  function fail(code) { document.title = L('Sign', 'Tandatangan') + ' · M-Core'; root.innerHTML = langBar() + '<div class="msg">' + esc(msg(code)) + '</div>'; }
  function render(r) {
    var c = r.company || {}, d = r['do'] || {}, items = r.items || [];
    var label = r.slot === 'received' ? L('Received by', 'Diterima oleh') : L('Delivered by', 'Dihantar oleh');
    var st = { pending: L('Pending', 'Menunggu'), in_transit: L('In Transit', 'Dalam Perjalanan'), delivered: L('Delivered', 'Dihantar') }[d.status] || d.status || '';
    document.title = L('Delivery Order', 'Pesanan Penghantaran') + ' ' + (d.no || '') + ' · ' + (c.name || 'M-Core');
    var logo = /^https?:\/\//i.test(c.logo || '') ? '<img src="' + esc(c.logo) + '" alt="">' : '';
    var h = langBar() + '<div class="wrap"><div class="co">' + logo + '<div><b>' + esc(c.name || '') + '</b></div></div>' +
      '<div class="ttl"><h1>' + esc(L('Delivery Order', 'Pesanan Penghantaran') + ' ' + (d.no || '')) + '</h1><span class="chip">' + esc(st) + '</span></div>' +
      '<div class="kv">' + kv(L('Date', 'Tarikh'), dt(d.date)) + kv(L('Customer', 'Pelanggan'), d.customer) + kv(L('Driver', 'Pemandu'), d.driver) + kv(L('Vehicle', 'Kenderaan'), d.vehicle) + '</div>' +
      (d.address ? '<div class="lb">' + esc(L('Deliver to', 'Hantar kepada')) + '</div><div class="sub" style="white-space:pre-line">' + esc(d.address) + '</div>' : '') +
      '<div class="lb">' + esc(L('Items', 'Item')) + '</div><div class="items" style="overflow-x:auto"><table class="dos-t"><thead><tr><th>' + esc(L('Item', 'Item')) + '</th><th>' + esc(L('Qty', 'Kuantiti')) + '</th></tr></thead><tbody>' +
      (items.length ? items.map(function (i) { return '<tr><td>' + esc(i.d) + '</td><td>' + esc(i.q == null ? '-' : i.q) + '</td></tr>'; }).join('') : '<tr><td colspan="2">-</td></tr>') + '</tbody></table></div>' +
      (d.notes ? '<div class="lb">' + esc(L('Notes', 'Nota')) + '</div><div class="sub" style="white-space:pre-line">' + esc(d.notes) + '</div>' : '') +
      '<div class="lb">' + esc(L('Signatures', 'Tandatangan')) + '</div><div class="sg">' + (r.slots || []).map(function (s) {
        return '<div class="' + (s.at ? 'on' : '') + '"><span>' + esc(bm ? s.label_bm : s.label_en) + '</span><b>' + esc(s.at ? s.name : L('Not signed', 'Belum ditandatangani')) + '</b></div>';
      }).join('') + '</div><div class="box" id="signbox"><b>' + esc(L('Sign as ', 'Tandatangan sebagai ') + label) + '</b><div id="form"></div></div>' +
      '<div class="foot">' + esc(L('Link valid until ', 'Pautan sah sehingga ') + dt(r.expires_at, true)) + '</div></div>';
    root.innerHTML = h;
    DOSignForm.mount(document.getElementById('form'), {
      bm: bm, slot: r.slot, prefix: r.upload_prefix,
      submit: async function (v) {
        var x = await sb.rpc('do_sign_public', { p_token: tok, p_name: v.name, p_path: v.path, p_attach: v.attach, p_note: v.note });
        if (x.error) throw x.error;
        var z = x.data || {};
        if (!z.ok) { var e = new Error(z.error || 'invalid'); e.pub = z.error || 'invalid'; throw e; }
        document.getElementById('signbox').innerHTML = '<div class="ok">' + esc(L('Thank you! Your signature has been recorded.', 'Terima kasih! Tandatangan anda telah direkodkan.')) + '</div><div class="sub">' + esc(v.name + ' · ' + dt(z.signed_at, true)) + '</div>';
        var slots = document.querySelectorAll('.sg>div'), idx = (r.slots || []).map(function (s) { return s.slot; }).indexOf(r.slot);
        if (slots[idx]) { slots[idx].className = 'on'; slots[idx].querySelector('b').textContent = v.name; }
        if (r.slot === 'received') document.querySelector('.ttl .chip').textContent = L('Delivered', 'Dihantar');
      },
      error: function (e) {
        if (e && e.pub) return msg(e.pub);
        var m = String(e && e.message || e || '');
        if (/already signed/i.test(m)) return msg('signed');
        if (/row-level security|42501|403|401/i.test(m)) return msg('invalid');
        if (/network|failed to fetch/i.test(m)) return msg('network');
        return L('Could not send. Please try again.', 'Tidak dapat menghantar. Sila cuba lagi.');
      }
    });
  }
  if (!tok) return fail('invalid');
  sb.rpc('get_public_do_sign', { p_token: tok }).then(function (x) {
    if (x.error) return fail('network');
    if (!x.data || !x.data.ok) return fail(x.data && x.data.error || 'invalid');
    render(x.data);
  }, function () { fail('network'); });
})();
