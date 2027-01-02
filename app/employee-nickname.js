/* Employee nickname — form + People / Attendance Tracker / HR log / Top Sales */
(function () {
  function label(e) {
    if (!e) return '';
    var n = String(e.nickname || '').trim();
    return n || String(e.name || '').trim();
  }
  function initials(name) {
    return String(name || 'S').split(/\s+/).filter(Boolean).slice(0, 2).map(function (w) {
      return w.charAt(0);
    }).join('').toUpperCase();
  }
  async function loadMap() {
    if (!window.sb || !window.APP || !APP.tenant || !APP.tenant.id) return [];
    var res = await sb.from('employees').select('id,tenant_id,name,nickname,staff_code')
      .eq('tenant_id', APP.tenant.id).is('deleted_at', null).limit(400);
    if (res.error) {
      console.warn('nickname load', res.error.message);
      return [];
    }
    return res.data || [];
  }
  function injectForm(emp) {
    var nameEl = document.getElementById('emp-name');
    if (!nameEl) return;
    var existing = document.getElementById('emp-nickname');
    if (existing) {
      if (emp) existing.value = emp.nickname || '';
      return;
    }
    var group = nameEl.closest('.form-group') || nameEl.parentNode;
    var wrap = document.createElement('div');
    wrap.className = 'form-group';
    wrap.style.gridColumn = '1 / -1';
    var isBm = APP.language === 'bm';
    wrap.innerHTML = '<label class="form-label">' + (isBm ? 'Nama panggilan' : 'Nickname') +
      '</label><input id="emp-nickname" class="form-input" maxlength="40" placeholder="' +
      (isBm ? 'Contoh: Hafizh / Mike' : 'e.g. Hafizh / Mike') + '" value="">' +
      '<div style="font-size:11px;color:var(--text-3);margin-top:4px">' +
      (isBm ? 'Dipapar pada People, Attendance dan Top Sales' :
        'Shown on People, Attendance and Top Sales') + '</div>';
    group.parentNode.insertBefore(wrap, group.nextSibling);
    if (emp) document.getElementById('emp-nickname').value = emp.nickname || '';
  }
  function wrapForm() {
    var orig = window.renderEmployeeForm;
    if (typeof orig !== 'function' || orig._nickWrapped) return;
    var wrapped = async function (id) {
      var r = await orig.apply(this, arguments);
      var emp = null;
      if (id && window.sb) {
        var q = await sb.from('employees').select('*').eq('id', id).eq('tenant_id', APP.tenant.id).maybeSingle();
        emp = q.data;
      }
      injectForm(emp);
      return r;
    };
    wrapped._nickWrapped = true;
    window.renderEmployeeForm = wrapped;
  }
  function wrapSave() {
    var orig = window._employeeSave;
    if (typeof orig !== 'function' || orig._nickWrapped) return;
    var wrapped = async function (id) {
      var nickEl = document.getElementById('emp-nickname');
      var nameEl = document.getElementById('emp-name');
      var nick = nickEl ? (nickEl.value.trim() || null) : undefined;
      var nameSnap = nameEl ? nameEl.value.trim() : '';
      if (id && nick !== undefined && window.sb) {
        var pre = await sb.from('employees').update({ nickname: nick }).eq('id', id).eq('tenant_id', APP.tenant.id);
        if (pre.error) console.warn('nickname pre-save', pre.error.message);
      }
      var r = await orig.apply(this, arguments);
      if (nick !== undefined && window.sb) {
        var empId = id;
        if (!empId && nameSnap) {
          var q = await sb.from('employees').select('id').eq('tenant_id', APP.tenant.id).eq('name', nameSnap)
            .is('deleted_at', null).order('created_at', { ascending: false }).limit(1);
          empId = q.data && q.data[0] && q.data[0].id;
        }
        if (empId) {
          var up = await sb.from('employees').update({ nickname: nick }).eq('id', empId).eq('tenant_id', APP.tenant.id);
          if (up.error) console.warn('nickname save', up.error.message);
        }
      }
      return r;
    };
    wrapped._nickWrapped = true;
    window._employeeSave = wrapped;
  }
  function wrapTopSalesEmployees() {
    var orig = window._scLoadEmployees;
    if (typeof orig !== 'function' || orig._nickWrapped) return;
    var wrapped = async function () {
      var rows = await loadMap();
      return rows.map(function (e) { return { id: e.id, name: label(e) || e.name }; });
    };
    wrapped._nickWrapped = true;
    window._scLoadEmployees = wrapped;
  }
  var nickI18n = {
    en: { fullName: 'Full name', staffId: 'Staff ID' },
    bm: { fullName: 'Nama penuh', staffId: 'ID Staf' }
  };
  try {
    if (typeof LANG !== 'undefined') ['en', 'bm'].forEach(function (l) {
      if (LANG[l] && !LANG[l].employeeSharedNickname) LANG[l].employeeSharedNickname = nickI18n[l];
    });
  } catch (e) {}
  function nickT(k) {
    var l = window.APP && APP.language === 'bm' ? 'bm' : 'en';
    try {
      if (typeof LANG !== 'undefined' && LANG[l] && LANG[l].employeeSharedNickname && LANG[l].employeeSharedNickname[k]) {
        return LANG[l].employeeSharedNickname[k];
      }
    } catch (e) {}
    return nickI18n[l][k];
  }
  function byEmployeeId(rows, id) {
    if (id == null || id === '') return null;
    for (var i = 0; i < rows.length; i++) {
      if (String(rows[i].id) === String(id)) return rows[i];
    }
    return null;
  }
  function employeeForElement(el, rows, useTitle) {
    if (el.hasAttribute('data-nick-employee')) {
      return byEmployeeId(rows, el.getAttribute('data-nick-employee'));
    }
    // Compatibility with cached markup: always match the original name.
    if (!el.hasAttribute('data-nick-original')) {
      el.setAttribute('data-nick-original', String((useTitle && el.getAttribute('title')) || el.textContent || '').trim());
    }
    var t = el.getAttribute('data-nick-original');
    if (!t) return null;
    for (var i = 0; i < rows.length; i++) {
      if (String(rows[i].name || '').trim() === t) return rows[i];
    }
    for (var j = 0; j < rows.length; j++) {
      if (String(rows[j].nickname || '').trim() === t) return rows[j];
    }
    if (/…|\.\.\.$/.test(t)) {
      var prefix = t.replace(/…/g, '').replace(/\.\.\.$/, '').trim();
      var partial = prefix ? rows.filter(function (e) { return String(e.name || '').trim().indexOf(prefix) === 0; }) : [];
      if (partial.length === 1) return partial[0];
    }
    return null;
  }
  function distinction(rows, e) {
    var l = label(e).toLowerCase();
    var shared = rows.filter(function (other) {
      return String(other.id) !== String(e.id) && label(other).toLowerCase() === l;
    });
    if (!shared.length) return null;
    var full = String(e.name || '').trim();
    var code = String(e.staff_code || '').trim();
    var details = [];
    if (full) details.push(nickT('fullName') + ': ' + full);
    if (code) details.push(nickT('staffId') + ': ' + code);
    var uniqueCode = code && !shared.some(function (other) { return String(other.staff_code || '').trim() === code; });
    var second = uniqueCode ? code : [full, code].filter(Boolean).join(' · ');
    return { second: second, title: details.join(' · ') };
  }
  function showNick(el, e, rows, dashboard) {
    var lab = label(e);
    var d = distinction(rows, e);
    var signature = JSON.stringify([String(e.id), lab, d]);
    if (el.getAttribute('data-nick-rendered') === signature) return;
    el.textContent = lab;
    if (d) {
      var small = document.createElement('small');
      small.style.cssText = 'display:block;font-size:10px;font-weight:400;line-height:1.25;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' +
        (dashboard ? 'var(--db-text3,var(--text-3))' : 'var(--text-3)');
      small.textContent = d.second;
      el.appendChild(small);
      el.setAttribute('title', d.title);
    } else if (dashboard && el.tagName === 'TD') {
      el.setAttribute('title', lab);
    } else if (el.getAttribute('data-nick-rendered')) {
      el.removeAttribute('title');
    }
    el.setAttribute('data-nick-rendered', signature);
  }

  function relabelPeople(rows) {
    var el = document.getElementById('db-people-list');
    if (!el || !rows.length) return;
    el.querySelectorAll('div[style*="font-weight:600"]').forEach(function (div) {
      var e = employeeForElement(div, rows, false);
      if (!e) return;
      var lab = label(e);
      if (!lab) return;
      showNick(div, e, rows, true);
      var avatar = div.parentNode && div.parentNode.previousElementSibling;
      if (avatar && String(e.nickname || '').trim() && lab !== String(e.name || '').trim()) avatar.textContent = initials(lab);
    });
  }
  function relabelTracker(rows) {
    var el = document.getElementById('db-att-tracker');
    if (!el || !rows.length) return;
    el.querySelectorAll('tbody td:first-child').forEach(function (td) {
      var e = employeeForElement(td, rows, true);
      if (e && label(e)) showNick(td, e, rows, true);
    });
  }
  function relabelAttendanceLog(rows) {
    var wrap = document.getElementById('att-table-wrap');
    if (!wrap || !rows.length) return;
    wrap.querySelectorAll('tbody tr').forEach(function (tr) {
      var td = tr.children && tr.children[3];
      if (!td) return;
      var e = employeeForElement(td, rows, false);
      if (e && label(e)) showNick(td, e, rows, false);
    });
    wrap.querySelectorAll('#att-hist-emp option').forEach(function (opt) {
      if (opt.value === 'all') return;
      var e = byEmployeeId(rows, opt.value);
      var lab = label(e);
      if (lab) {
        var d = distinction(rows, e);
        opt.textContent = d ? lab + ' — ' + d.second : lab;
      }
    });
  }
  function stampRecords(rows) {
    var recs = window._attendanceRecords;
    if (!recs || !recs.length || !rows.length) return;
    recs.forEach(function (a) {
      var e = byEmployeeId(rows, a.employee_id);
      if (!e) return;
      a.employees = a.employees || {};
      a.employees.name = label(e);
    });
  }
  async function applyAll() {
    try {
      var rows = await loadMap();
      if (!rows.length) return;
      stampRecords(rows);
      relabelPeople(rows);
      relabelTracker(rows);
      relabelAttendanceLog(rows);
      // Do not re-render Top Sales here: that issued one sales_commissions
      // query per employee and amplified the dashboard date-picker loop.
      // Nickname already flows through dash-topsp-sales.js / _scLoadEmployees.
    } catch (e) { console.warn('nickname apply', e); }
  }
  function wrapDash() {
    ['_dbLoadPeople', '_dbLoadAttTracker', 'loadDashboardData'].forEach(function (name) {
      var orig = window[name];
      if (typeof orig !== 'function' || orig._nickWrapped) return;
      var wrapped = async function () {
        var r = await orig.apply(this, arguments);
        setTimeout(applyAll, 50);
        return r;
      };
      wrapped._nickWrapped = true;
      window[name] = wrapped;
    });
  }
  function wrapAttendance() {
    ['_attendanceRenderHistoryTable', '_attendanceLoadTable', 'renderAttendance'].forEach(function (name) {
      var orig = window[name];
      if (typeof orig !== 'function' || orig._nickWrapped) return;
      var wrapped = async function () {
        var r = await orig.apply(this, arguments);
        setTimeout(applyAll, 30);
        setTimeout(applyAll, 250);
        return r;
      };
      wrapped._nickWrapped = true;
      window[name] = wrapped;
    });
  }
  function boot() {
    wrapForm();
    wrapSave();
    wrapTopSalesEmployees();
    wrapDash();
    wrapAttendance();
    applyAll();
    setTimeout(applyAll, 400);
    setTimeout(applyAll, 1200);
    setTimeout(applyAll, 2500);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
