/* HR Advance + Leave — role 'staff': own requests only.
   DB side: restrictive RLS (supabase/migrations/20261230190000_hr_staff_advance_leave_own_only.sql).
   Employee link: employees.email = login email (same tenant, unique match). No name matching for staff.
   Loaded by staff-hr-access.js. Does nothing for other roles. */
(function () {
  if (window._hrStaffOwn) return;
  window._hrStaffOwn = true;

  function role() {
    try { return String((APP.user && APP.user.role) || '').toLowerCase().trim(); } catch (e) { return ''; }
  }
  function isStaff() { return role() === 'staff'; }
  function bm() { try { return APP.language === 'bm'; } catch (e) { return false; } }
  function tid() { try { return APP.tenant && APP.tenant.id; } catch (e) { return null; } }
  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c];
    });
  }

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
        if (!email) return null;
        var list = await sb.from('employees').select('id,name,email').eq('tenant_id', t).is('deleted_at', null);
        var hits = (list.data || []).filter(function (e) {
          return String(e.email || '').trim().toLowerCase() === email;
        });
        return hits.length === 1 ? hits[0] : null;
      } catch (e) { return null; }
    })();
    return selfP;
  }
  window._hrStaffSelfEmployee = selfEmployee;

  // Staff: _hrResolveSelfEmployee (attendance, payslips, ...) must not fall back to name matching.
  function wrapResolve() {
    var orig = window._hrResolveSelfEmployee;
    if (typeof orig !== 'function' || orig._hrStaffOwn) return;
    var w = async function () {
      if (!isStaff()) return orig.apply(this, arguments);
      var e = await selfEmployee();
      return e ? { id: e.id, name: e.name, email: e.email } : null;
    };
    w._hrStaffOwn = true;
    window._hrResolveSelfEmployee = w;
  }

  function lockSelect(id, emp) {
    var sel = document.getElementById(id);
    if (!sel) return;
    var label = emp ? (emp.name || '') : (bm() ? 'Tiada rekod pekerja dipautkan' : 'No linked employee record');
    sel.innerHTML = '<option value="' + (emp ? esc(emp.id) : '') + '" selected>' + esc(label) + '</option>';
    sel.disabled = true;
    var card = sel.closest('.card');
    if (!emp && card) {
      var btn = card.querySelector('button.btn-primary');
      if (btn) btn.disabled = true;
    }
    if (card && !card.querySelector('.hr-own-note')) {
      var n = document.createElement('div');
      n.className = 'hr-own-note';
      n.style.cssText = 'font-size:12px;color:var(--text-3);margin-top:8px';
      n.textContent = bm() ? 'Anda hanya boleh mohon dan lihat permohonan anda sendiri.' : 'You can only apply for and see your own requests.';
      card.appendChild(n);
    }
  }

  function hideApprovalButtons(wrapId) {
    var wrap = document.getElementById(wrapId);
    if (!wrap) return;
    wrap.querySelectorAll('button[onclick*="Approve"],button[onclick*="Reject"],button[onclick*="approve"],button[onclick*="reject"]').forEach(function (b) {
      b.style.display = 'none';
    });
  }

  async function waitFor(id) {
    for (var i = 0; i < 60; i++) {
      if (document.getElementById(id)) return true;
      await new Promise(function (r) { setTimeout(r, 100); });
    }
    return false;
  }

  function wrapRender(name, selId, tableWrapId) {
    var orig = window[name];
    if (typeof orig !== 'function' || orig._hrStaffOwn) return;
    var w = async function () {
      var r = await orig.apply(this, arguments);
      if (!isStaff()) return r;
      try {
        if (await waitFor(selId)) {
          if (!isStaff()) return r;
          lockSelect(selId, await selfEmployee());
          hideApprovalButtons(tableWrapId);
        }
      } catch (e) {}
      return r;
    };
    w._hrStaffOwn = true;
    window[name] = w;
  }

  // Re-hide approval buttons whenever the list reloads (status filter chips).
  function wrapLoad(name, tableWrapId) {
    var orig = window[name];
    if (typeof orig !== 'function' || orig._hrStaffOwn) return;
    var w = async function () {
      var r = await orig.apply(this, arguments);
      if (isStaff()) { try { hideApprovalButtons(tableWrapId); } catch (e) {} }
      return r;
    };
    w._hrStaffOwn = true;
    window[name] = w;
  }

  // Staff: own request only — refuse a submit for another employee (DB blocks it too).
  function wrapSave(name, selId) {
    var orig = window[name];
    if (typeof orig !== 'function' || orig._hrStaffOwn) return;
    var w = async function () {
      if (isStaff()) {
        var emp = await selfEmployee();
        var sel = document.getElementById(selId);
        if (!emp) {
          try { showToast(bm() ? 'Rekod pekerja anda tidak dijumpai. Hubungi admin.' : 'Your employee record was not found. Contact your admin.', 'error'); } catch (e) {}
          return;
        }
        if (sel && String(sel.value) !== String(emp.id)) sel.value = String(emp.id);
      }
      return orig.apply(this, arguments);
    };
    w._hrStaffOwn = true;
    window[name] = w;
  }

  // Role permissions map Advance to 'hr_advance'; staff with hr_attendance are sent back to
  // Attendance by the renderHR guard. For role staff, open Advance directly (own data only).
  function wrapHR() {
    var orig = window.renderHR;
    if (typeof orig !== 'function' || orig._hrStaffOwn) return;
    var w = function (params) {
      params = params || {};
      if (isStaff() && params.view === 'advance' && typeof window.renderAdvance === 'function') {
        try { if (typeof canAccess === 'function' && !canAccess('hr') && !canAccess('hr_attendance')) return orig.apply(this, arguments); } catch (e) {}
        return window.renderAdvance(params);
      }
      return orig.apply(this, arguments);
    };
    w._hrStaffOwn = true;
    w._rpBdWrapped = orig._rpBdWrapped;
    window.renderHR = w;
  }

  function boot() {
    wrapHR();
    wrapResolve();
    wrapRender('renderAdvance', 'adv-employee', 'adv-table-wrap');
    wrapRender('renderLeave', 'lv-employee', 'lv-table-wrap');
    wrapLoad('_advLoadTable', 'adv-table-wrap');
    wrapLoad('_leaveLoadTable', 'lv-table-wrap');
    wrapSave('_advSave', 'adv-employee');
    wrapSave('_leaveSave', 'lv-employee');
  }
  boot();
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  setTimeout(boot, 500);
  setTimeout(boot, 1500);
  setTimeout(boot, 3500);
})();
