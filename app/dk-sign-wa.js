/* dk-sign-wa.js — WhatsApp public sign link for DK staff documents (OT / leave / expense claim / cash advance).
   Loaded by dk-sign.js. After "Ask to sign" / "Remind" saves the in-app request, opens the WAD 3-step sheet with a
   7-day single-use link to public-dk-sign.html (RPC dk_sign_link_create, supabase/dk_sign_public_01.sql).
   Stays silent until that SQL exists. Platform-admin sessions skip the share log (tenant never sees them). EN/BM. v1 */
(function () {
  if (window.DKSW) return;
  var DOCS = { ot: 'ot_claims', leave: 'leave_requests', exp: 'expense_claims', adv: 'cash_advances' };
  var TT = { ot: ['overtime claim', 'tuntutan OT'], leave: ['leave application', 'permohonan cuti'], exp: ['expense claim', 'tuntutan perbelanjaan'], adv: ['cash advance request', 'permohonan pendahuluan tunai'] };
  var off = false;
  function bm() { try { return APP.language === 'bm'; } catch (e) { return false; } }
  function L(en, b) { return bm() ? b : en; }
  function toast(m, k) { try { showToast(m, k || 'success'); } catch (e) {} }
  function tid() { try { return APP.tenant.id; } catch (e) { return null; } }
  function isPA() { try { return String(APP.user.role || '').toLowerCase() === 'platform_admin' || !!(window.WAD && WAD.inSupport && WAD.inSupport()); } catch (e) { return false; } }
  (function () { // wa-doc labels (new keys only)
    var add = { en: { dkSignWa: 'Request signature', dkSignWaD: 'Summary + link — signer signs without login (7 days, one use)' },
      bm: { dkSignWa: 'Minta tandatangan', dkSignWaD: 'Ringkasan + pautan — tandatangan tanpa log masuk (7 hari, sekali guna)' } };
    ['en', 'bm'].forEach(function (l) {
      try { if (window.__WAD_S && __WAD_S[l]) Object.keys(add[l]).forEach(function (k) { if (__WAD_S[l][k] == null) __WAD_S[l][k] = add[l][k]; }); } catch (e) {}
      try { if (window.LANG && LANG[l] && LANG[l].waDoc) Object.keys(add[l]).forEach(function (k) { if (LANG[l].waDoc[k] == null) LANG[l].waDoc[k] = add[l][k]; }); } catch (e) {}
    });
  })();
  function missing(e) { return /PGRST202|42883|does not exist|Could not find the function/i.test(String(e && (e.message || e.code) || e)); }
  function errMsg(e) {
    var m = String(e && e.message || e);
    if (/approver role required/.test(m)) return L('Only an approver can send the "Approved by" link.', 'Hanya pelulus boleh hantar pautan "Diluluskan oleh".');
    if (/already signed/.test(m)) return L('Already signed.', 'Sudah ditandatangani.');
    if (/already decided/.test(m)) return L('This document was already rejected or cancelled.', 'Dokumen ini telah ditolak atau dibatalkan.');
    return m;
  }
  function info(doc, id) {
    var q = doc === 'exp' ? 'claimed_by,claim_date,ref_no' : doc === 'leave' ? 'employee_id,start_date' : doc === 'adv' ? 'employee_id,request_date' : 'employee_id,claim_date';
    return sb.from(DOCS[doc]).select(q).eq('id', id).eq('tenant_id', tid()).maybeSingle().then(function (r) {
      var x = r.data || {}, day = x.claim_date || x.start_date || x.request_date || '';
      if (!x.employee_id) return { name: '', phone: '', day: day, ref: x.ref_no || '' };
      return sb.from('employees').select('name,nickname,phone').eq('id', x.employee_id).eq('tenant_id', tid()).maybeSingle().then(function (e) {
        var p = e.data || {}; return { name: (p.nickname && String(p.nickname).trim()) || p.name || '', phone: p.phone || '', day: day, ref: '' };
      });
    }, function () { return { name: '', phone: '', day: '', ref: '' }; });
  }
  function text(doc, lang, o) {
    var en = lang !== 'bm', what = TT[doc][en ? 0 : 1], ref = (o.ref ? o.ref + ' ' : '') + (o.name || o.day ? '(' + [o.name, o.day].filter(Boolean).join(', ') + ')' : '');
    var co = window.WAD && WAD.company ? WAD.company() : 'M-Core';
    if (en) return (o.remind ? 'Hi, reminder: ' : 'Hi, ') + 'please review the ' + what + ' ' + ref + ' and sign as "' + o.label_en + '" via the link below (no login needed, valid 7 days).\nView & sign: ' + o.url + '\nThank you. – ' + co;
    return (o.remind ? 'Salam, peringatan: ' : 'Salam, ') + 'sila semak ' + what + ' ' + ref + ' dan tandatangan sebagai "' + o.label_bm + '" melalui pautan di bawah (tiada log masuk, sah 7 hari).\nSemak & tandatangan: ' + o.url + '\nTerima kasih. – ' + co;
  }
  function url(tok, lang) {
    var W = window.WAD, th = W && typeof W.theme === 'function' ? W.theme() : null;
    var b = W && W.base ? W.base() : (location.origin + location.pathname).replace(/index\.html$/, '').replace(/\/?$/, '/');
    return b + 'public-dk-sign.html?dk_sign=' + encodeURIComponent(tok) + (lang === 'bm' ? '&lang=bm' : '&lang=en') + (th ? '&theme=' + th : '');
  }
  function labels(doc, slot) {
    var S = { claimant: ['Claimant', 'Penuntut'], applicant: ['Applicant', 'Pemohon'], requested: ['Requested by', 'Dipohon oleh'], approved: ['Approved by', 'Diluluskan oleh'] }[slot] || [slot, slot];
    return { label_en: S[0], label_bm: S[1] };
  }
  /* share(doc, id, slot{slot, who, requested_at}, ref, remind) -> Promise<bool> */
  function share(doc, id, s, ref, remind) {
    if (off || !DOCS[doc] || !s || !window.sb) return Promise.resolve(false);
    var link = null, lb = labels(doc, s.slot);
    var mk = function (lang) {
      return link ? Promise.resolve(link) : Promise.resolve(sb.rpc('dk_sign_link_create', { p_type: doc, p_id: id, p_slot: s.slot, p_lang: lang })).then(function (r) {
        if (r.error) throw r.error; link = r.data; return link;
      });
    };
    return info(doc, id).then(function (inf) {
      var claim = s.who !== 'approver', base = { ref: ref || inf.ref, name: inf.name, day: inf.day, remind: !!remind, label_en: lb.label_en, label_bm: lb.label_bm };
      var W = window.WAD, lang0 = bm() ? 'bm' : 'en';
      if (isPA() || !W || typeof W.open !== 'function') {
        // no share log (platform admin stays invisible) — straight to WhatsApp
        return mk(lang0).then(function (l) {
          var ph = claim && W && W.phone ? W.phone(inf.phone) : { d: '' };
          window.open('https://wa.me/' + (ph.st === 'ok' ? ph.d : '') + '?text=' + encodeURIComponent(text(doc, lang0, Object.assign({ url: url(l.token, lang0) }, base))), '_blank');
          return true;
        });
      }
      return mk(lang0).then(function () {
        W.open({
          docType: doc, docId: id, docRef: (bm() ? lb.label_bm : lb.label_en) + ' · ' + (base.ref || TT[doc][bm() ? 1 : 0]),
          to: claim ? inf.name || null : null, phone: claim ? inf.phone || '' : '', recipientKind: 'other',
          k: 'sign_req', tpls: [{ k: 'sign_req', label: 'dkSignWa', desc: 'dkSignWaD' }],
          build: function (k, lang) {
            return mk(lang).then(function (l) { return { text: text(doc, lang, Object.assign({ url: url(l.token, lang) }, base)), link_id: null, expires_at: l.expires_at }; });
          }
        });
        return true;
      });
    }).catch(function (e) {
      if (missing(e)) { off = true; return false; }
      toast(errMsg(e), 'error'); return false;
    });
  }
  window.DKSW = { share: share, has: function (doc) { return !off && !!DOCS[doc]; } };
})();
