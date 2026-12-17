/* dk-sign-pub.js — public-dk-sign.html?dk_sign=<token>[&lang=bm][&theme=dark] — sign one DK staff-document slot
   without login (OT / leave / expense claim / cash advance). RPCs get_public_dk_sign / dk_sign_public
   (supabase/dk_sign_public_01.sql). Shows key fields + amount only (never IC, bank or phone). EN/BM. v1 */
(function () {
  var qs = new URLSearchParams(location.search), tok = (qs.get('dk_sign') || '').trim(), bm = qs.get('lang') === 'bm';
  var root = document.getElementById('root');
  function L(en, b) { return bm ? b : en; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function dt(s, t) {
    if (!s) return '-'; var d = new Date(String(s).length <= 10 ? s + 'T00:00:00+08:00' : s); if (isNaN(d)) return String(s);
    var o = { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' };
    return d.toLocaleDateString(bm ? 'ms-MY' : 'en-MY', o) + (t ? ' ' + d.toLocaleTimeString(bm ? 'ms-MY' : 'en-MY', { hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Kuala_Lumpur' }) : '');
  }
  function rm(n) { return 'RM ' + Number(n || 0).toLocaleString('en-MY', { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  function num(n) { return n == null ? '-' : String(Number(n)); }
  var TT = { ot: ['Overtime claim', 'Tuntutan kerja lebih masa'], leave: ['Leave application', 'Permohonan cuti'], exp: ['Expense claim', 'Tuntutan perbelanjaan'], adv: ['Cash advance', 'Pendahuluan tunai'] };
  var ST = { pending: ['Pending', 'Menunggu'], submitted: ['Submitted', 'Dihantar'], draft: ['Draft', 'Draf'], approved: ['Approved', 'Diluluskan'], paid: ['Paid', 'Dibayar'],
    rejected: ['Rejected', 'Ditolak'], cancelled: ['Cancelled', 'Dibatalkan'], disbursed: ['Disbursed', 'Dikeluarkan'], settled: ['Settled', 'Selesai'] };
  var DT = { normal: ['Normal day', 'Hari biasa'], workday: ['Normal day', 'Hari biasa'], rest: ['Rest day', 'Hari rehat'], rest_day: ['Rest day', 'Hari rehat'], restday: ['Rest day', 'Hari rehat'], off: ['Off day', 'Hari cuti'], public_holiday: ['Public holiday', 'Cuti umum'], ph: ['Public holiday', 'Cuti umum'], holiday: ['Public holiday', 'Cuti umum'] };
  function dty(s) { var x = DT[String(s || '').toLowerCase()]; return x ? L(x[0], x[1]) : s; }
  function st(s) { var x = ST[String(s || '').toLowerCase()]; return x ? L(x[0], x[1]) : (s || '-'); }
  function langBar() {
    var u = function (b) { var q = new URLSearchParams(location.search); q.set('lang', b ? 'bm' : 'en'); return '?' + q.toString(); };
    return '<div class="lang"><a href="' + u(0) + '" class="' + (bm ? '' : 'on') + '">EN</a><a href="' + u(1) + '" class="' + (bm ? 'on' : '') + '">BM</a></div>';
  }
  function msg(t, sub) { root.innerHTML = langBar() + '<div class="msg"><b>' + esc(t) + '</b>' + (sub ? '<div class="sub" style="margin-top:8px">' + esc(sub) + '</div>' : '') + '</div>'; }
  function errText(k) {
    return k === 'used' || k === 'signed' ? L('This link has already been used to sign.', 'Pautan ini telah digunakan untuk tandatangan.')
      : k === 'expired' ? L('This link has expired. Ask for a new link.', 'Pautan ini telah tamat tempoh. Minta pautan baharu.')
      : k === 'decided' ? L('This document was already rejected or cancelled.', 'Dokumen ini telah ditolak atau dibatalkan.')
      : k === 'name' ? L('Please type your full name.', 'Sila taip nama penuh anda.')
      : L('This link is invalid or has been replaced by a newer link.', 'Pautan ini tidak sah atau telah diganti dengan pautan baharu.');
  }
  function kv(k, v) { return '<div><span>' + esc(k) + '</span><b>' + esc(v == null || v === '' ? '-' : v) + '</b></div>'; }
  function fields(t, d) {
    var h = kv(L('Staff', 'Staf'), d.staff);
    if (t === 'ot') h += kv(L('Date', 'Tarikh'), dt(d.date)) + kv(L('OT hours', 'Jam OT'), num(d.approved_hours != null ? d.approved_hours : d.hours)) + kv(L('Amount', 'Amaun'), rm(d.amount)) + (d.day_type ? kv(L('Day type', 'Jenis hari'), dty(d.day_type)) : '');
    else if (t === 'leave') h += kv(L('Leave type', 'Jenis cuti'), d.leave_type) + kv(L('Dates', 'Tarikh'), dt(d.start) + (d.end && d.end !== d.start ? ' – ' + dt(d.end) : '')) + kv(L('Days', 'Hari'), num(d.days) + (d.half ? ' (' + L('half day', 'separuh hari') + ')' : ''));
    else if (t === 'exp') h += kv(L('Ref', 'Rujukan'), d.ref) + kv(L('Date', 'Tarikh'), dt(d.date)) + kv(L('Amount', 'Amaun'), rm(d.amount));
    else if (t === 'adv') h += kv(L('Date', 'Tarikh'), dt(d.date)) + kv(L('Amount', 'Amaun'), rm(d.amount));
    return '<div class="kv">' + h + '</div>';
  }
  function render(r) {
    var c = r.company || {}, d = r.doc || {}, t = r.doc_type, tt = TT[t] || ['Document', 'Dokumen'], lbl = bm ? r.label_bm : r.label_en;
    document.title = L(tt[0], tt[1]) + ' · ' + (c.name || 'M-Core');
    var h = langBar() + '<div class="wrap"><div class="co">' + (c.logo ? '<img src="' + esc(c.logo) + '" alt="">' : '') + '<div><b>' + esc(c.name || '') + '</b></div></div>';
    h += '<div class="ttl"><h1>' + esc(L(tt[0], tt[1])) + '</h1><span class="chip' + (/approved|paid/i.test(d.status) ? ' ok' : '') + '">' + esc(st(d.status)) + '</span></div>';
    h += fields(t, d);
    var txt = d.description || d.reason;
    if (txt) h += '<div class="lb">' + esc(t === 'exp' ? L('Description', 'Keterangan') : L('Reason', 'Sebab')) + '</div><div class="sub" style="white-space:pre-wrap;color:var(--psd-text)">' + esc(txt) + '</div>';
    h += '<div class="lb">' + esc(L('Signatures', 'Tandatangan')) + '</div><div class="sg">' + (r.slots || []).map(function (s) {
      return '<div class="' + (s.at ? 'on' : '') + '"><span>' + esc(bm ? s.bm : s.en) + '</span><b>' + esc(s.name || '—') + '</b>' + (s.at ? '<div class="sub">' + esc(dt(s.at, 1)) + '</div>' : '') + '</div>';
    }).join('') + '</div>';
    h += '<div class="box">';
    if (r.signed) h += '<div class="ok">✓ ' + esc(L('Signed', 'Ditandatangani')) + '</div><div class="sub">' + esc((r.signer_name || '-') + ' · ' + dt(r.signed_at, 1)) + '</div>';
    else {
      h += '<b>' + esc(L('Sign as "', 'Tandatangan sebagai "') + lbl + '"') + '</b><div class="sub">' + esc(L('Check the details above, then type your full name. It is recorded with the date and time.', 'Semak butiran di atas, kemudian taip nama penuh anda. Ia direkod bersama tarikh dan masa.')) + '</div>';
      if (r.who === 'approver' && (t === 'ot' || t === 'leave') && /pending|submitted/i.test(d.status)) h += '<div class="warn">' + esc(L('Signing here also approves this ' + (t === 'ot' ? 'overtime claim' : 'leave') + '.', 'Tandatangan di sini juga meluluskan ' + (t === 'ot' ? 'tuntutan OT' : 'permohonan cuti') + ' ini.')) + '</div>';
      h += '<label for="dks-n">' + esc(L('Full name', 'Nama penuh')) + '</label><input id="dks-n" maxlength="120" autocomplete="name">' +
        '<label for="dks-t">' + esc(L('Note (optional)', 'Nota (pilihan)')) + '</label><textarea id="dks-t" maxlength="500"></textarea>' +
        '<div class="err" id="dks-e"></div><button class="btn" id="dks-b" type="button">' + esc(L('Sign now', 'Tandatangan sekarang')) + '</button>';
    }
    h += '</div><div class="foot">' + esc(L('Link valid until ', 'Pautan sah sehingga ') + dt(r.expires_at, 1) + ' · ' + L('Shared securely by ', 'Dikongsi dengan selamat oleh ') + (c.name || 'M-Core')) + '</div></div>';
    root.innerHTML = h;
    var b = document.getElementById('dks-b'); if (!b) return;
    b.onclick = function () {
      var n = document.getElementById('dks-n').value.trim(), nt = document.getElementById('dks-t').value.trim(), e = document.getElementById('dks-e');
      var lab = L('Sign now', 'Tandatangan sekarang'), fail = function (m) { e.textContent = m; e.style.display = 'block'; b.disabled = false; b.textContent = lab; };
      e.style.display = 'none';
      if (n.length < 2) return fail(errText('name'));
      b.disabled = true; b.textContent = L('Signing…', 'Menandatangani…');
      sb.rpc('dk_sign_public', { p_token: tok, p_name: n, p_note: nt || null }).then(function (x) {
        var o = x.data || {};
        if (x.error || !o.ok) return fail(x.error ? L('Could not sign. Please try again.', 'Tidak dapat tandatangan. Sila cuba lagi.') : errText(o.error));
        r.signed = true; r.signer_name = o.signer_name || n; r.signed_at = o.signed_at || new Date().toISOString();
        (r.slots || []).forEach(function (s) { if (s.slot === r.slot) { s.name = r.signer_name; s.at = r.signed_at; } });
        if (o.approved) d.status = 'approved';
        render(r);
      }, function () { fail(L('Network error. Please try again.', 'Ralat rangkaian. Sila cuba lagi.')); });
    };
  }
  document.documentElement.lang = bm ? 'ms' : 'en';
  if (!/^[0-9a-f]{64}$/.test(tok)) { msg(errText('invalid')); return; }
  sb.rpc('get_public_dk_sign', { p_token: tok }).then(function (x) {
    var r = x.data;
    if (x.error || !r) return msg(errText('invalid'));
    if (!r.ok) return msg(errText(r.error), r.error === 'used' && r.signer_name ? L('Signed by ', 'Ditandatangani oleh ') + r.signer_name + ' · ' + dt(r.signed_at, 1) : '');
    render(r);
  }, function () { msg(L('Network error. Please refresh.', 'Ralat rangkaian. Sila muat semula.')); });
})();
