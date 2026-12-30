/* Sales Commission — role 'staff' sees only their own data; Rules tab hidden for staff.
   DB side: restrictive RLS (supabase/migrations/20261230180000_*, 20261230183000_*).
   Sales person link: employees.email = login email (same tenant), fallback employees.name = profile full name.
   Staff capture of invoice/POS commission goes through RPC sc_capture_commission_for_sale,
   because direct writes by staff are blocked in the database. */
(function () {
  if (window._scStaffOwn) return;
  window._scStaffOwn = true;

  function role() {
    try { return String((APP.user && APP.user.role) || '').toLowerCase().trim(); } catch (e) { return ''; }
  }
  function isStaff() { return role() === 'staff'; }
  function bm() { try { return APP.language === 'bm'; } catch (e) { return false; } }
  function tid() { try { return APP.tenant && APP.tenant.id; } catch (e) { return null; } }

  var selfP = null, selfKey = '';
  function selfEmployee() {
    var key = String(tid()) + '|' + String(APP.user && APP.user.id);
    if (selfP && selfKey === key) return selfP;
    selfKey = key;
    selfP = (async function () {
      try {
        var t = tid();
        if (!t || !window.sb) return null;
        var email = String((APP.user && APP.user.email) || '').trim().toLowerCase();
        var list = await sb.from('employees').select('id,name,email').eq('tenant_id', t).is('deleted_at', null);
        var rows = list.data || [];
        if (email) {
          var byEmail = rows.filter(function (e) { return String(e.email || '').trim().toLowerCase() === email; });
          if (byEmail.length === 1) return byEmail[0];
          if (byEmail.length > 1) return null;
        }
        var nm = String((APP.user && (APP.user.name || APP.user.full_name)) || '').trim().toLowerCase();
        if (nm) {
          var byName = rows.filter(function (e) { return String(e.name || '').trim().toLowerCase() === nm; });
          if (byName.length === 1) return byName[0];
        }
      } catch (e) {}
      return null;
    })();
    return selfP;
  }

  function note() {
    return '<div class="sc-own-note" style="font-size:12px;color:var(--text-3);margin:-8px 0 12px">' +
      (bm() ? 'Anda hanya nampak komisyen anda sendiri.' : 'You only see your own commission.') + '</div>';
  }

  function lockSelect(id, emp) {
    var sel = document.getElementById(id);
    if (!sel) return;
    var label = emp ? (emp.name || '') : (bm() ? 'Saya' : 'Me');
    sel.innerHTML = '<option value="' + (emp ? String(emp.id) : '') + '">' + String(label).replace(/[&<>"]/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c];
    }) + '</option>';
    sel.disabled = true;
  }

  async function afterRender(kind) {
    if (!isStaff()) return;
    // Renderers are async and not awaited by callers: wait until this tab's controls exist.
    var need = kind === 'ledger' ? 'sc-ledger-sp' : kind === 'achievements' ? 'sc-ach-sp' : null;
    for (var i = 0; i < 40; i++) {
      if (document.querySelector('#main .sc-tabs') && (!need || document.getElementById(need))) break;
      await new Promise(function (r) { setTimeout(r, 100); });
    }
    if (!isStaff()) return;
    var emp = await selfEmployee();
    if (kind === 'ledger') lockSelect('sc-ledger-sp', emp);
    if (kind === 'achievements') lockSelect('sc-ach-sp', emp);
    var tabs = document.querySelector('#main .sc-tabs');
    if (tabs && !document.querySelector('#main .sc-own-note')) tabs.insertAdjacentHTML('afterend', note());
  }

  function allowedViews() {
    // Child permissions (sc_ledger, sc_leaderboard, sc_achievements) if the role-permission helper exists.
    var all = ['ledger', 'leaderboard', 'achievements'];
    try {
      if (typeof canAccess !== 'function') return all;
      if (canAccess('sales_commission')) return all;
      var map = { ledger: 'sc_ledger', leaderboard: 'sc_leaderboard', achievements: 'sc_achievements' };
      var v = all.filter(function (k) { return canAccess(map[k]); });
      return v.length ? v : all;
    } catch (e) { return all; }
  }

  function wrapRender() {
    var orig = window.renderSalesCommission;
    if (typeof orig !== 'function' || orig._scOwn) return;
    var w = function (params) {
      params = params || {};
      if (isStaff()) {
        var view = params.view || 'rules';
        if (view === 'rules') {
          var ok = (typeof canAccess === 'function') && (canAccess('sales_commission') || canAccess('sc_achievements') ||
            canAccess('sc_ledger') || canAccess('sc_leaderboard'));
          if (!ok) return orig.apply(this, arguments);
          view = allowedViews()[0];
          params = Object.assign({}, params, { view: view });
        }
        var r = orig.call(this, params);
        Promise.resolve(r).then(function () { return afterRender(view); }).catch(function () {});
        return r;
      }
      return orig.apply(this, arguments);
    };
    w._scOwn = true;
    window.renderSalesCommission = w;
  }

  function wrapRules() {
    var orig = window._scRenderRules;
    if (typeof orig !== 'function' || orig._scOwn) return;
    var w = function () {
      if (isStaff()) return window.renderSalesCommission({ view: 'ledger' });
      return orig.apply(this, arguments);
    };
    w._scOwn = true;
    window._scRenderRules = w;
  }

  function wrapAch() {
    var orig = window._scRenderAchievements;
    if (typeof orig !== 'function' || orig._scOwn) return;
    var w = function () {
      var r = orig.apply(this, arguments);
      Promise.resolve(r).then(function () { return afterRender('achievements'); }).catch(function () {});
      return r;
    };
    w._scOwn = true;
    window._scRenderAchievements = w;
  }

  function wrapTabs() {
    var orig = window._scTabsHtml;
    if (typeof orig !== 'function' || orig._scOwn) return;
    var w = function (active) {
      var html = orig.apply(this, arguments);
      if (!isStaff()) return html;
      try {
        var box = document.createElement('div');
        box.innerHTML = html;
        box.querySelectorAll('.sc-tab').forEach(function (b) {
          if (String(b.getAttribute('onclick') || '').indexOf("view:'rules'") >= 0) b.remove();
        });
        return box.innerHTML;
      } catch (e) { return html; }
    };
    w._scOwn = true;
    window._scTabsHtml = w;
  }

  function wrapCapture() {
    var orig = window._commissionCaptureForSale;
    if (typeof orig !== 'function' || orig._scOwn) return;
    var w = async function (sourceType, sourceId) {
      if (isStaff()) {
        try {
          if (!tid() || !sourceId || !window.sb) return;
          // Probation rule (same as employee-probation.js): checked again inside the RPC.
          var res = await sb.rpc('sc_capture_commission_for_sale', { p_source_type: sourceType, p_source_id: sourceId });
          if (res && res.error) console.warn('sc_capture_commission_for_sale', res.error.message);
          try { if (typeof _scCommCacheClear === 'function') _scCommCacheClear(); } catch (e) {}
        } catch (e) { console.warn('sc staff capture', e); }
        return;
      }
      return orig.apply(this, arguments);
    };
    w._scOwn = true;
    if (orig._prb) w._prb = true;
    window._commissionCaptureForSale = w;
  }

  function boot() {
    wrapRender(); wrapRules(); wrapAch(); wrapTabs(); wrapCapture();
  }
  boot();
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  setTimeout(boot, 1200);
  setTimeout(boot, 3000);
})();
