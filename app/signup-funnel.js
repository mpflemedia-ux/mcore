/* signup-funnel.js — landing "Start free" funnel.
 * 1) /app/?signup=1 (or ?ref=) opens the Register tab on the first auth screen. No param -> Sign In stays default.
 * 2) Captures src / utm_source / utm_medium / utm_campaign / ref from the URL (sanitised) into sessionStorage and
 *    sends it with sb.auth.signUp as user metadata (signup_source). DB trigger trg_signup_source_notify stores it in
 *    tenant_signup_sources and alerts the platform admin (bell + push). Invite sign-ups are left untouched.
 * 3) Super Admin > All Clients: "Source" column + filter (tiktok / instagram / facebook / threads / direct / other).
 */
(function () {
  if (window.SFN) return;
  var KEY = 'mcore_signup_src';
  var FIELDS = ['src', 'utm_source', 'utm_medium', 'utm_campaign', 'ref'];
  var clean = function (v) { return String(v == null ? '' : v).replace(/[^A-Za-z0-9_.\-]/g, '').slice(0, 64); };
  var ss = { get: function () { try { return JSON.parse(sessionStorage.getItem(KEY) || 'null'); } catch (e) { return null; } },
             set: function (o) { try { sessionStorage.setItem(KEY, JSON.stringify(o)); } catch (e) {} } };

  // Original navigation URL: index.html strips ?ref= (history.replaceState) before this file runs.
  var qs; try {
    var nav = (performance.getEntriesByType && performance.getEntriesByType('navigation')[0]) || null;
    var u = new URL(nav && nav.name ? nav.name : location.href);
    qs = u.pathname === location.pathname ? u.searchParams : new URLSearchParams(location.search);
    location.search.length > 1 && new URLSearchParams(location.search).forEach(function (v, k) { if (!qs.get(k)) qs.set(k, v); });
  } catch (e) { qs = { get: function () { return null; }, set: function () {} }; }
  var stGet = function () { try { return typeof _adminClientsState !== 'undefined' && _adminClientsState ? _adminClientsState : {}; } catch (e) { return {}; } };
  var intent = qs.get('signup') === '1' || !!qs.get('ref');

  // ---- 1) capture source (first touch in this tab wins) ----
  (function capture() {
    var got = {}, any = false;
    FIELDS.forEach(function (k) { var v = clean(qs.get(k)); if (v) { got[k] = v; any = true; } });
    if (!any && ss.get()) return;
    if (!any && !intent) return;
    got.landed_at = new Date().toISOString();
    ss.set(got);
  })();

  function source() {
    var s = ss.get() || {}, o = {};
    FIELDS.forEach(function (k) { var v = clean(s[k]); if (v) o[k] = v; });
    if (s.landed_at && !isNaN(Date.parse(s.landed_at))) o.landed_at = new Date(s.landed_at).toISOString();
    return o;
  }

  // ---- 2) send source with sign-up (owner sign-ups only; invite joins skip) ----
  function wrapSignUp() {
    try {
      if (typeof sb === 'undefined' || !sb.auth || sb.auth.signUp._sfn) return;
      var orig = sb.auth.signUp.bind(sb.auth);
      var w = function (args) {
        try {
          var inv = (document.getElementById('reg-invite') && document.getElementById('reg-invite').value || localStorage.getItem('nexerp_invite_token') || '').trim();
          if (!inv && args && typeof args === 'object') {
            args.options = args.options || {};
            args.options.data = Object.assign({}, args.options.data || {}, { signup_source: source() });
          }
        } catch (e) {}
        return orig(args);
      };
      w._sfn = true; sb.auth.signUp = w;
    } catch (e) {}
  }
  wrapSignUp();

  // ---- 1b) Register tab on the first auth screen when the link asked for it ----
  var used = false;
  function applyTab() {
    if (!intent || used) return;
    try {
      if (document.getElementById('shell') && document.getElementById('shell').classList.contains('active')) return;
      var ap = document.getElementById('auth-page'); if (!ap || ap.style.display === 'none') return;
      var fr = document.getElementById('form-reset'), fo = document.getElementById('form-reset-otp');
      if ((fr && fr.style.display === 'block') || (fo && fo.style.display === 'block')) { used = true; return; }
      if (typeof switchAuthTab === 'function') { switchAuthTab('register'); used = true; }
    } catch (e) {}
  }
  if (typeof window.showAuthPage === 'function' && !window.showAuthPage._sfn) {
    var origShow = window.showAuthPage;
    var ws = function () { var r = origShow.apply(this, arguments); applyTab(); return r; };
    ws._sfn = true; window.showAuthPage = ws;
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', applyTab); else applyTab();

  // ---- 3) Super Admin: Source column + filter ----
  var CH = ['tiktok', 'instagram', 'facebook', 'threads', 'direct', 'other'];
  var srcMap = null;
  function label(ch) {
    var bm = window.APP && APP.language === 'bm';
    return ({ tiktok: 'TikTok', instagram: 'Instagram', facebook: 'Facebook', threads: 'Threads', direct: bm ? 'Terus' : 'Direct', other: bm ? 'Lain' : 'Other' })[ch] || '—';
  }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function chOf(d) { var r = srcMap && srcMap[String(d.id)]; return r ? r.channel : null; }
  async function loadSources() {
    try {
      var res = await sb.from('tenant_signup_sources').select('tenant_id,channel,src,utm_source,utm_campaign').is('deleted_at', null);
      if (res.error) { srcMap = srcMap || {}; return; }
      srcMap = {}; (res.data || []).forEach(function (r) { srcMap[String(r.tenant_id)] = r; });
    } catch (e) { srcMap = srcMap || {}; }
  }
  function injectFilter() {
    if (document.getElementById('admin-cl-src')) return;
    var plan = document.getElementById('admin-cl-plan'); if (!plan) return;
    var grp = plan.closest('.form-group'); if (!grp) return;
    var bm = window.APP && APP.language === 'bm', st = stGet();
    var cur = st.src || 'all';
    var g = document.createElement('div'); g.className = 'form-group'; g.style.margin = '0';
    g.innerHTML = '<label class="form-label">' + (bm ? 'Sumber' : 'Source') + '</label><select id="admin-cl-src" class="form-select">' +
      '<option value="all">' + (bm ? 'Semua' : 'All') + '</option>' + CH.map(function (c) { return '<option value="' + c + '"' + (cur === c ? ' selected' : '') + '>' + label(c) + '</option>'; }).join('') +
      '<option value="none"' + (cur === 'none' ? ' selected' : '') + '>' + (bm ? 'Tiada rekod' : 'Not recorded') + '</option></select>';
    grp.parentNode.insertBefore(g, grp.nextSibling);
    g.querySelector('select').addEventListener('change', function () {
      var st2 = stGet(); st2.src = this.value; st2.page = 1; _adminClientsRenderTable();
    });
  }
  function decorateTable() {
    var host = document.getElementById('admin-clients-table-host'); if (!host || !srcMap) return;
    var table = host.querySelector('table'); if (!table) return;
    var bm = window.APP && APP.language === 'bm';
    var hr = table.querySelector('thead tr');
    if (hr && !hr.querySelector('[data-sfn]')) {
      var th = document.createElement('th'); th.setAttribute('data-sfn', '1'); th.style.whiteSpace = 'nowrap'; th.textContent = bm ? 'Sumber' : 'Source';
      var ref = hr.children[3]; hr.insertBefore(th, ref || null);
    }
    table.querySelectorAll('tbody tr').forEach(function (tr) {
      if (tr.querySelector('[data-sfn]')) return;
      var chk = tr.querySelector('.admin-tenant-chk'); var id = chk && chk.getAttribute('data-tenant-id');
      var r = id && srcMap[String(id)];
      var td = document.createElement('td'); td.setAttribute('data-sfn', '1'); td.style.whiteSpace = 'nowrap'; td.style.fontSize = '12px';
      if (r) {
        var det = r.utm_campaign || ((r.channel === 'other') ? (r.src || r.utm_source) : '');
        td.innerHTML = '<span class="badge ' + (r.channel === 'direct' || r.channel === 'other' ? 'badge-gray' : 'badge-blue') + '">' + esc(label(r.channel)) + '</span>' + (det ? ' <span style="color:var(--text-3)">' + esc(det) + '</span>' : '');
      } else { td.style.color = 'var(--text-3)'; td.textContent = '—'; }
      tr.insertBefore(td, tr.children[3] || null);
    });
  }
  function hookAdmin() {
    if (typeof window._adminClientsFiltered === 'function' && !window._adminClientsFiltered._sfn) {
      var of = window._adminClientsFiltered;
      var wf = function () {
        var rows = of.apply(this, arguments), st = stGet();
        if (st.src && st.src !== 'all' && srcMap) rows = rows.filter(function (d) { var c = chOf(d); return st.src === 'none' ? !c : c === st.src; });
        return rows;
      };
      wf._sfn = true; window._adminClientsFiltered = wf;
    }
    if (typeof window._adminClientsRenderTable === 'function' && !window._adminClientsRenderTable._sfn) {
      var orr = window._adminClientsRenderTable;
      var wr = function () { var r = orr.apply(this, arguments); try { injectFilter(); decorateTable(); } catch (e) {} return r; };
      wr._sfn = true; window._adminClientsRenderTable = wr;
    }
    if (typeof window.renderAdminClients === 'function' && !window.renderAdminClients._sfn) {
      var orc = window.renderAdminClients;
      var wc = async function () {
        var p = loadSources();
        var r = await orc.apply(this, arguments);
        await p;
        try { if (window.isPlatformAdmin && isPlatformAdmin() && document.getElementById('admin-clients-table-host')) _adminClientsRenderTable(); } catch (e) {}
        return r;
      };
      wc._sfn = true; window.renderAdminClients = wc;
    }
  }
  hookAdmin();
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', hookAdmin);
  window.addEventListener('load', hookAdmin);

  window.SFN = { source: source, label: label, clean: clean };
})();
