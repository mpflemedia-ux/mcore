/* Payment Vouchers — 4 signatures v1 (needs supabase/pv_revamp_01.sql; loads after pv-core.js).
   Prepared By / Checked By / First Approval / Second Approval, any order, in the app (draw pad) or via a
   per-role WhatsApp link (public-pv.html, no login; only the token's SHA-256 is stored).
   Required count from pv_settings: below the threshold (default RM5,000) the first N roles (default 3), else all 4.
   All required signed -> server auto-approves; a PVD also gets its approved single PVs created (RPC).
   Reset -> Draft, signatures voided + links revoked (server). Bell + push per signature come from the RPC, no amounts.
   API: PVS.mount(el, {kind, id, amount, status, ref, title, beforeShare, onChange, onProgress}), PVS.load(kind, id),
        PVS.printHtml(kind, id), PVS.images(kind, id). */
(function () {
  if (window.PVS || !window.PVX) return;
  var X = window.PVX, L = X.L, esc = X.esc;
  var P = window.PVS = {};
  var IMG = {}, pad = null;
  function $(id) { return document.getElementById(id); }

  /* wa-doc labels (WAD.t falls back to the key, so register ours) */
  (function () {
    var add = {
      en: { pvSign: 'Request signature', pvSignD: 'Voucher summary + link — signer signs without login', pvRemind: 'Reminder', pvRemindD: 'Nudge the signer to sign', pvPdf: 'Payment voucher PDF', pvPdfD: 'Send the voucher as a PDF' },
      bm: { pvSign: 'Minta tandatangan', pvSignD: 'Ringkasan baucar + link — penandatangan tandatangan tanpa log masuk', pvRemind: 'Peringatan', pvRemindD: 'Ingatkan penandatangan untuk tandatangan', pvPdf: 'PDF baucar bayaran', pvPdfD: 'Hantar baucar sebagai PDF' }
    };
    ['en', 'bm'].forEach(function (l) {
      try { if (window.__WAD_S && window.__WAD_S[l]) Object.keys(add[l]).forEach(function (k) { if (window.__WAD_S[l][k] == null) window.__WAD_S[l][k] = add[l][k]; }); } catch (e) {}
      try { if (window.LANG && LANG[l] && LANG[l].waDoc) Object.keys(add[l]).forEach(function (k) { if (LANG[l].waDoc[k] == null) LANG[l].waDoc[k] = add[l][k]; }); } catch (e) {}
    });
  })();

  /* ---------- load ---------- */
  P.load = async function (kind, id) {
    var r = await sb.from('pv_signatures').select('id,role,signer_name,signed_at,signed_via,storage_path,attachment_path').eq('doc_kind', kind).eq('doc_id', id).eq('tenant_id', X.tid()).is('voided_at', null);
    var m = {};
    ((r && r.data) || []).forEach(function (s) { m[s.role] = s; });
    return m;
  };
  function toData(url) {
    return fetch(url).then(function (x) { return x.blob(); }).then(function (bl) {
      return new Promise(function (res) { var fr = new FileReader(); fr.onload = function () { res(fr.result); }; fr.onerror = function () { res(''); }; fr.readAsDataURL(bl); });
    });
  }
  P.loadImgs = async function (sigs) {
    var need = Object.keys(sigs).map(function (k) { return sigs[k].storage_path; }).filter(function (p) { return p && !IMG[p]; });
    if (!need.length) return;
    try {
      var r = await sb.storage.from('doc-files').createSignedUrls(need, 600);
      await Promise.all(((r && r.data) || []).map(function (u, i) {
        if (!u || !u.signedUrl) return null;
        var p = u.path || need[i];
        return toData(u.signedUrl).then(function (d) { if (d) IMG[p] = d; }, function () {});
      }));
    } catch (e) {}
  };
  P.images = async function (kind, id) {
    var sigs = await P.load(kind, id);
    await P.loadImgs(sigs);
    return X.ROLES.map(function (x) { var g = sigs[x.r]; return { role: x.r, label: X.roleLabel(x.r), name: g ? g.signer_name : '', date: g ? X.dmy(g.signed_at) : '', img: g ? IMG[g.storage_path] || '' : '' }; });
  };
  /* Print/PDF slots: ONLY roles with an active signature (pv_signatures.voided_at is null) print — signature image,
     signer name, date. Nothing signed -> [] -> no signatory block at all (no blank wet-ink lines, no typed-name-only slots).
     The same person is never printed twice: slots with the same name merge into ONE slot with combined roles
     ("First Approval & Second Approval"), keeping the signature image / date of whichever slot has them. */
  P.mergeSameName = function (cells) {
    var out = [], seen = {};
    cells.forEach(function (c) {
      var k = String(c.name || '').replace(/\s+/g, ' ').trim().toLowerCase();
      if (!k) { out.push(c); return; }
      var o = seen[k];
      if (!o) { o = seen[k] = Object.assign({}, c, { _labels: [c.label], _dates: c.date ? [c.date] : [] }); out.push(o); return; }
      if (o._labels.indexOf(c.label) < 0) o._labels.push(c.label);
      if (c.date && o._dates.indexOf(c.date) < 0) o._dates.push(c.date);
      if (!o.img && c.img) o.img = c.img;
    });
    out.forEach(function (o) {
      if (o._labels) { o.label = o._labels.join(' & '); o.date = o._dates.join(' / '); delete o._labels; delete o._dates; }
    });
    return out;
  };
  P.printSlots = async function (kind, id) {
    var cells = await P.images(kind, id);
    var signed = cells.filter(function (c) { return !!(c.img || c.date); });
    return signed.length ? P.mergeSameName(signed) : [];
  };
  P.printHtml = async function (kind, id, amount, doc) {
    var cells = await P.printSlots(kind, id, doc, amount);
    if (!cells.length) return '';
    return '<div class="pvp-sgrid" style="grid-template-columns:repeat(' + cells.length + ',minmax(0,1fr))">' + cells.map(function (c) {
      return '<div class="pvp-sg"><div class="pvp-sgi">' + (c.img ? '<img alt="" src="' + c.img + '">' : '') + '</div><div class="pvp-sgl"></div>' +
        '<div class="pvp-sgn">' + esc(c.name || '\u00a0') + '</div><div class="pvp-sgr">' + esc(c.label) + '</div>' +
        '<div class="pvp-sgd">' + esc(L('Date', 'Tarikh') + ': ' + (c.date || '')) + '</div></div>';
    }).join('') + '</div>';
  };
})();
