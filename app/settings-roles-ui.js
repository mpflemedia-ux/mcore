/* Settings → Role Permissions redesign + add-ons.
   Loads before role-permissions-sync.js so that file can still wrap _rpRenderList
   and inject child-module groups into the active role card.
   Graceful: staff list / audit / bell hide themselves if a query or NT is not ready. */
(function () {
  var RP = window._rpUi = window._rpUi || {};
  RP.active = 'staff';
  RP.preview = false;
  RP.staff = [];
  RP.staffOk = false;
  RP.audit = [];
  RP.auditOk = false;

  function bm() { return !!(window.APP && APP.language === 'bm'); }
  function L(en, b) { return bm() ? b : en; }
  function jsq(r) { return typeof window._rpEsc === 'function' ? window._rpEsc(r) : String(r).replace(/\\/g, '\\\\').replace(/'/g, "\\'").replace(/"/g, '&quot;'); }
  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  function same(a, b) { return String(a) === String(b); }
  function roleKey(r) { return String(r || '').toLowerCase().trim(); }
  function isPA() { try { return typeof isPlatformAdmin === 'function' && isPlatformAdmin(); } catch (e) { return false; } }
  function isLocked(r) {
    var k = roleKey(r);
    return k === 'owner' || k === 'admin' || k === 'platform_admin';
  }
  function labelOf(r) {
    if (typeof _roleLabel === 'function') return _roleLabel(r, bm());
    var k = roleKey(r);
    var extra = { marketing: 'Marketing', hr: 'HR' };
    if (extra[k]) return extra[k];
    return k ? k.charAt(0).toUpperCase() + k.slice(1) : r;
  }

  var TEMPLATES = [
    { id: 'marketing', en: 'Marketing', bm: 'Marketing', modules: ['planner', 'crm', 'sales', 'sales_plan', 'sales_commission', 'sales_academy'] },
    { id: 'cashier', en: 'Cashier', bm: 'Juruwang', modules: ['pos', 'sales'] },
    { id: 'accountant', en: 'Accountant', bm: 'Akauntan', modules: ['accounting', 'vouchers', 'reports', 'purchasing', 'sales', 'crm'] },
    { id: 'hr', en: 'HR', bm: 'HR', modules: ['hr_attendance', 'hr_employees', 'hr_payroll', 'hr_recruit', 'hr_leave', 'hr_advance', 'hr_disbursement'] }
  ];

  var SENSITIVE = {
    hr_payroll: { en: 'Payroll / Salary', bm: 'Gaji' },
    hr: { en: 'HR (full)', bm: 'HR (penuh)' },
    accounting: { en: 'Accounting / Journals', bm: 'Perakaunan / Jurnal' },
    acc_journal: { en: 'Journal Entries', bm: 'Entri jurnal' },
    acc_reconcile: { en: 'Bank Reconciliation', bm: 'Penyesuaian bank' },
    vouchers: { en: 'Payment Vouchers', bm: 'Baucar Bayaran' },
    admin: { en: 'Admin, Role permissions, Audit log, Backup, Period lock', bm: 'Admin, Kebenaran Peranan, Log Audit, Sandaran, Kunci Tempoh' }
  };

  function cssOnce() {
    if (document.getElementById('rp-ui-css')) return;
    var s = document.createElement('style');
    s.id = 'rp-ui-css';
    s.textContent = [
      '#stg-roles{max-width:min(700px,100%)!important;width:100%;box-sizing:border-box}',
      '#stg-roles .rp-note{font-size:12px;color:var(--text-3);margin:0 0 12px}',
      '#stg-roles .rp-note a,#stg-roles .rp-note button.link{color:var(--primary);background:none;border:none;padding:0;font:inherit;cursor:pointer;text-decoration:underline}',
      '#stg-roles .rp-chips{display:flex;gap:6px;overflow-x:auto;-webkit-overflow-scrolling:touch;padding:2px 0 10px;scrollbar-width:thin}',
      '#stg-roles .rp-chip{flex:0 0 auto;border:1px solid var(--border);background:var(--bg);color:var(--text);border-radius:99px;padding:6px 12px;font-size:12px;font-weight:600;cursor:pointer;white-space:nowrap}',
      '#stg-roles .rp-chip.on{background:var(--primary);color:var(--on-primary);border-color:var(--primary)}',
      '#stg-roles .rp-chip.lock{opacity:.9}',
      '#stg-roles .rp-tpl{display:flex;gap:6px;flex-wrap:wrap;margin:0 0 12px}',
      '#stg-roles .rp-row{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:10px 0;border-bottom:1px solid var(--border);font-size:13px}',
      '#role-perms-wrap label{display:flex!important;align-items:center;justify-content:space-between;gap:10px;width:100%!important;min-width:0!important;max-width:100%;box-sizing:border-box;padding:8px 0!important;margin:0;border-bottom:1px solid var(--border);font-size:13px!important;cursor:pointer}',
      '#role-perms-wrap label input{margin-left:auto;flex-shrink:0}',
      '#role-perms-wrap div[style*="flex-wrap"]{display:block!important}',
      '#stg-roles .rp-locked{border:1px solid var(--border);border-radius:var(--radius-sm);padding:14px;margin-bottom:12px;background:var(--bg)}',
      '#stg-roles .rp-preview{border:1px dashed var(--border);border-radius:var(--radius-sm);padding:12px;margin:0 0 12px;background:var(--bg)}',
      '#stg-roles .rp-preview .rp-menu{font-size:13px;display:flex;flex-direction:column;gap:2px}',
      '#stg-roles .rp-preview .rp-sec{font-size:11px;font-weight:600;color:var(--text-3);text-transform:uppercase;letter-spacing:.04em;margin:8px 0 4px}',
      '#stg-roles .rp-staff,#stg-roles .rp-audit{margin:0 0 12px}',
      '#stg-roles .rp-save-bar{position:sticky;bottom:0;background:var(--bg-card);padding:12px 0 4px;margin-top:8px;border-top:1px solid var(--border);z-index:2}',
      '@media screen and (min-width:901px){#stg-roles .rp-save-bar{position:static;padding-right:60px}}',
      '#stg-booking,#stg-probation{max-width:min(700px,100%);width:100%;box-sizing:border-box}',
      '#stg-booking #bk-settings-box > strong:first-of-type{display:none}'
    ].join('\n');
    document.head.appendChild(s);
  }

  function roleList() {
    var std = (window.RP_STANDARD_ROLES || ['staff', 'cashier', 'accountant', 'manager', 'admin']).map(roleKey);
    var state = window._rolePermsState || {};
    var custom = Object.keys(state).map(roleKey).filter(function (r) { return r && std.indexOf(r) < 0 && !isLocked(r); }).sort();
    var out = [];
    std.forEach(function (r) { if (r !== 'admin') out.push(r); });
    custom.forEach(function (r) { out.push(r); });
    out.push('admin');
    out.push('owner');
    return out;
  }

  function ensureActive() {
    var list = roleList();
    if (list.indexOf(roleKey(RP.active)) < 0) RP.active = list[0] || 'staff';
  }

  function chrome() {
    var card = document.getElementById('stg-roles');
    if (!card) return null;
    cssOnce();
    var note = card.querySelector(':scope > div > p');
    if (note && !note.classList.contains('rp-note')) {
      note.className = 'rp-note';
      note.innerHTML = L(
        'Set modules for each role. Owner and admin always have full access. To change a staff member\'s role, go to ',
        'Tetapkan modul untuk setiap peranan. Owner dan admin sentiasa ada akses penuh. Untuk tukar peranan staf, pergi '
      ) + '<button type="button" class="link" id="rp-goto-team">' + L('Admin → Team', 'Admin → Pasukan') + '</button>.';
    }
    var wrap = document.getElementById('role-perms-wrap');
    if (!wrap) return null;
    var parent = wrap.parentNode;
    var box = document.getElementById('rp-ui-chrome');
    if (!box) {
      box = document.createElement('div');
      box.id = 'rp-ui-chrome';
      parent.insertBefore(box, wrap);
    }
    var locked = document.getElementById('rp-locked');
    if (!locked) {
      locked = document.createElement('div');
      locked.id = 'rp-locked';
      locked.className = 'rp-locked';
      parent.insertBefore(locked, wrap);
    }
    var saveBar = parent.querySelector('.rp-save-bar') || document.getElementById('rp-new-role') && document.getElementById('rp-new-role').parentNode;
    if (saveBar && !saveBar.classList.contains('rp-save-bar')) {
      var bar = document.createElement('div');
      bar.className = 'rp-save-bar';
      var addRow = document.getElementById('rp-new-role') && document.getElementById('rp-new-role').parentNode;
      var btn = addRow && addRow.nextElementSibling;
      var msg = document.getElementById('rp-save-msg');
      if (addRow) bar.appendChild(addRow);
      if (btn && btn.getAttribute && btn.getAttribute('onclick') === '_rpSave()') bar.appendChild(btn);
      if (msg) bar.appendChild(msg);
      parent.appendChild(bar);
    }
    var team = document.getElementById('rp-goto-team');
    if (team && !team._rpBound) {
      team._rpBound = true;
      team.onclick = function () { try { openPage('admin'); } catch (e) {} };
    }
    return box;
  }

  function confirmSensitive(role, ids) {
    if (isLocked(role)) return true;
    var hit = (ids || []).filter(function (id) { return SENSITIVE[id]; });
    if (!hit.length) return true;
    var names = hit.map(function (id) { return bm() ? SENSITIVE[id].bm : SENSITIVE[id].en; }).join(', ');
    return confirm(L(
      'Enable a sensitive module for this role?\n\n' + names + '\n\nOnly do this if the person in this role should see that area.',
      'Hidupkan modul sensitif untuk peranan ini?\n\n' + names + '\n\nBuat ni hanya kalau orang dalam peranan ni patut nampak bahagian tu.'
    ));
  }

  async function applyTemplate(tpl) {
    if (!tpl) return;
    if (typeof _rpEnsureStandardRoles === 'function') _rpEnsureStandardRoles();
    var state = window._rolePermsState || (window._rolePermsState = {});
    var target = roleKey(tpl.id);
    if (!(await _confirmSheet(L(
      'Apply the ' + (bm() ? tpl.bm : tpl.en) + ' preset to the "' + labelOf(target) + '" role? Press Save afterwards to keep it.',
      'Guna preset ' + (bm() ? tpl.bm : tpl.en) + ' untuk peranan "' + labelOf(target) + '"? Tekan Simpan lepas tu untuk simpan.'
    )))) return;
    if (!confirmSensitive(target, tpl.modules)) return;
    if (isLocked(target)) return;
    if (!state[target]) state[target] = [];
    state[target] = tpl.modules.slice();
    RP.active = target;
    if (typeof _rpRenderList === 'function') _rpRenderList();
  }

  async function duplicateRole() {
    if (isLocked(RP.active)) {
      if (typeof showToast === 'function') showToast(L('Owner and admin cannot be duplicated.', 'Owner dan admin tak boleh disalin.'), 'error');
      return;
    }
    var name = await _promptSheet(L('New role name', 'Nama peranan baru'), roleKey(RP.active) + '-copy');
    if (name == null) return;
    var role = roleKey(name);
    if (!role) return;
    if (isLocked(role)) {
      if (typeof showToast === 'function') showToast(L('This role already has full access by default.', 'Peranan ni sentiasa ada akses penuh.'), 'error');
      return;
    }
    var state = window._rolePermsState || (window._rolePermsState = {});
    if (state[role]) {
      if (!(await _confirmSheet(L('Role already exists. Overwrite its modules with a copy of "' + labelOf(RP.active) + '"?', 'Peranan dah ada. Tulis ganti modul dia dengan salinan "' + labelOf(RP.active) + '"?')))) return;
    }
    state[role] = ((state[RP.active] || []).slice());
    RP.active = role;
    if (typeof _rpRenderList === 'function') _rpRenderList();
  }

  function withRolePreview(role, fn) {
    var u = (window.APP && APP.user) || {};
    var cfg = (window.APP && APP.tenantConfig) || (window.APP ? (APP.tenantConfig = {}) : {});
    var prevRole = u.role, prevOv = u.module_override, prevCfg = cfg.roles;
    try {
      u.role = role;
      u.module_override = null;
      cfg.roles = window._rolePermsState || {};
      return fn();
    } finally {
      u.role = prevRole;
      u.module_override = prevOv;
      cfg.roles = prevCfg;
    }
  }

  function previewMenu(role) {
    var items = window.NAV_ITEMS || [];
    if (isLocked(role)) {
      return items.filter(function (it) { return it.id; });
    }
    return withRolePreview(role, function () {
      var out = [];
      items.forEach(function (item) {
        if (!item.id) { out.push(item); return; }
        try {
          if (typeof canAccess === 'function' && !canAccess(item.module)) return;
          if (item.id === 'applicants' && typeof canAccess === 'function' && !canAccess('hr_recruit') && typeof canManageHR === 'function' && !canManageHR()) return;
          if (item.id === 'admin' && typeof isTenantAdmin === 'function' && !isTenantAdmin() && typeof canAccess === 'function' && !canAccess('admin')) return;
        } catch (e) { return; }
        out.push(item);
      });
      return out;
    });
  }

  function renderPreview(host) {
    if (!RP.preview) { host.innerHTML = ''; return; }
    var role = RP.active;
    var items = previewMenu(role);
    var html = '<div class="rp-preview"><div style="font-size:12px;font-weight:600;margin-bottom:6px">' +
      esc(L('View as this role (preview, not saved)', 'Lihat sebagai peranan ini (pratonton, belum disimpan)')) +
      ' — ' + esc(labelOf(role)) + '</div>' +
      '<div style="font-size:11px;color:var(--text-3);margin-bottom:8px">' +
      esc(L('Menu this role would see on this company. Your own login is unchanged.', 'Menu yang peranan ni akan nampak dalam syarikat ini. Login kau sendiri tak berubah.')) +
      '</div><div class="rp-menu">';
    var any = false;
    items.forEach(function (it) {
      if (it.section) {
        html += '<div class="rp-sec">' + esc(it.section) + '</div>';
        return;
      }
      any = true;
      html += '<div><i class="ti ' + esc(it.icon || 'ti-point') + '"></i> ' + esc(bm() ? it.label_bm : it.label_en) + '</div>';
    });
    if (!any) html += '<div style="color:var(--text-3)">' + esc(L('No modules yet. Tick modules below, then look again.', 'Belum ada modul. Tanda modul di bawah, lepas tu tengok semula.')) + '</div>';
    html += '</div></div>';
    host.innerHTML = html;
  }

  function renderStaff(host) {
    var role = RP.active;
    var rows = (RP.staff || []).filter(function (u) { return same(roleKey(u.role), role) && u.is_active !== false; });
    var html = '<div class="rp-staff"><div style="display:flex;justify-content:space-between;gap:8px;align-items:center;margin-bottom:6px">' +
      '<div style="font-size:12px;font-weight:600">' + esc(L('Staff with this role', 'Staf dengan peranan ini')) + '</div>' +
      '<button type="button" class="btn btn-outline btn-sm" id="rp-staff-team">' + esc(L('Admin → Team', 'Admin → Pasukan')) + '</button></div>';
    if (!RP.staffOk) {
      html += '<div style="font-size:12px;color:var(--text-3)">' + esc(L('Staff list is not available yet.', 'Senarai staf belum tersedia.')) + '</div></div>';
      host.innerHTML = html;
      bindStaff(host);
      return;
    }
    if (!rows.length) {
      html += '<div style="font-size:12px;color:var(--text-3)">' + esc(L('No staff in this role yet. Assign one in Admin → Team.', 'Tiada staf dalam peranan ini lagi. Tetapkan kat Admin → Pasukan.')) + '</div></div>';
    } else {
      html += rows.map(function (u) {
        return '<div class="rp-row"><span>' + esc(u.full_name || u.email || 'User') + '</span><span style="font-size:11px;color:var(--text-3)">' + esc(labelOf(u.role)) + '</span></div>';
      }).join('') + '</div>';
    }
    host.innerHTML = html;
    bindStaff(host);
  }

  function bindStaff(host) {
    var b = host.querySelector('#rp-staff-team');
    if (b) b.onclick = function () { try { openPage('admin'); } catch (e) {} };
  }

  function diffsFromAudit(row) {
    var oldD = row.old_data, newD = row.new_data;
    try { if (typeof oldD === 'string') oldD = JSON.parse(oldD); } catch (e) { oldD = {}; }
    try { if (typeof newD === 'string') newD = JSON.parse(newD); } catch (e) { newD = {}; }
    oldD = oldD || {}; newD = newD || {};
    if (oldD.role != null || newD.role != null) {
      return { kind: 'user', from: oldD.role || '—', to: newD.role || '—' };
    }
    if (oldD.roles || newD.roles || oldD.roles_diff) {
      return { kind: 'modules', from: 'modules', to: 'modules', diff: oldD.roles_diff || null, oldR: oldD.roles, newR: newD.roles };
    }
    return null;
  }

  function isRoleAuditRow(row) {
    var t = String(row.table_name || '');
    if (t !== 'user_profiles' && t !== 'tenants') return false;
    return !!diffsFromAudit(row);
  }

  function renderAudit(host) {
    if (!RP.auditOk) { host.innerHTML = ''; return; }
    var rows = (RP.audit || []).filter(isRoleAuditRow).slice(0, 8);
    var html = '<div class="rp-audit"><div style="font-size:12px;font-weight:600;margin-bottom:6px">' +
      esc(L('Role change log', 'Log tukar peranan')) + '</div>';
    if (!rows.length) {
      html += '<div style="font-size:12px;color:var(--text-3)">' + esc(L('No role changes recorded yet.', 'Belum ada rekod tukar peranan.')) + '</div></div>';
      host.innerHTML = html;
      return;
    }
    html += rows.map(function (a) {
      var d = diffsFromAudit(a);
      var when = a.created_at ? new Date(a.created_at).toLocaleString('en-MY') : '—';
      var who = a._name || L('System', 'Sistem');
      var what;
      if (d && d.kind === 'user') {
        what = L('Role ', 'Peranan ') + labelOf(d.from) + ' → ' + labelOf(d.to);
      } else {
        what = L('Module set updated', 'Set modul dikemaskini');
      }
      return '<div class="rp-row" style="align-items:flex-start"><div><div>' + esc(what) + '</div><div style="font-size:11px;color:var(--text-3)">' + esc(who) + ' · ' + esc(when) + '</div></div></div>';
    }).join('') + '</div>';
    host.innerHTML = html;
  }

  function paintChrome() {
    var box = chrome();
    if (!box) return;
    ensureActive();
    var roles = roleList();
    var chips = roles.map(function (r) {
      var on = same(r, RP.active) ? ' on' : '';
      var lock = isLocked(r) ? ' lock' : '';
      var ico = isLocked(r) ? '<i class="ti ti-lock" style="font-size:11px"></i> ' : '';
      return '<button type="button" class="rp-chip' + on + lock + '" data-role="' + esc(r) + '">' + ico + esc(labelOf(r)) + '</button>';
    }).join('');
    var tpls = TEMPLATES.map(function (t) {
      return '<button type="button" class="btn btn-outline btn-sm" data-tpl="' + esc(t.id) + '">' + esc(bm() ? t.bm : t.en) + '</button>';
    }).join('');
    box.innerHTML =
      '<div style="font-size:11px;font-weight:600;color:var(--text-3);text-transform:uppercase;letter-spacing:.04em;margin-bottom:6px">' + esc(L('Role templates', 'Templat peranan')) + '</div>' +
      '<div class="rp-tpl">' + tpls + '</div>' +
      '<div class="rp-chips">' + chips + '</div>' +
      '<div style="display:flex;gap:6px;flex-wrap:wrap;margin:0 0 12px">' +
      '<button type="button" class="btn btn-outline btn-sm" id="rp-view-as">' + esc(RP.preview ? L('Hide preview', 'Tutup pratonton') : L('View as this role', 'Lihat sebagai peranan ini')) + '</button>' +
      '<button type="button" class="btn btn-outline btn-sm" id="rp-dup">' + esc(L('Duplicate role', 'Salin peranan')) + '</button>' +
      '</div>' +
      '<div id="rp-preview-host"></div>' +
      '<div id="rp-staff-host"></div>' +
      '<div id="rp-audit-host"></div>';
    box.querySelectorAll('[data-role]').forEach(function (b) {
      b.onclick = function () { RP.active = roleKey(b.getAttribute('data-role')); if (typeof _rpRenderList === 'function') _rpRenderList(); };
    });
    var onChip = box.querySelector('.rp-chip.on');
    if (onChip && onChip.scrollIntoView) {
      try { onChip.scrollIntoView({ inline: 'center', block: 'nearest' }); } catch (e) {}
    }
    box.querySelectorAll('[data-tpl]').forEach(function (b) {
      b.onclick = function () {
        var tpl = TEMPLATES.filter(function (t) { return same(t.id, b.getAttribute('data-tpl')); })[0];
        applyTemplate(tpl);
      };
    });
    var va = document.getElementById('rp-view-as');
    if (va) va.onclick = function () { RP.preview = !RP.preview; if (typeof _rpRenderList === 'function') _rpRenderList(); };
    var dup = document.getElementById('rp-dup');
    if (dup) dup.onclick = duplicateRole;
    renderPreview(document.getElementById('rp-preview-host'));
    renderStaff(document.getElementById('rp-staff-host'));
    renderAudit(document.getElementById('rp-audit-host'));
  }

  function renderLocked() {
    var wrap = document.getElementById('role-perms-wrap');
    var locked = document.getElementById('rp-locked');
    if (locked) {
      locked.style.display = '';
      locked.innerHTML = '<strong>' + esc(labelOf(RP.active)) + '</strong>' +
        ' <span style="font-size:10px;padding:2px 7px;border-radius:99px;background:var(--primary-light);color:var(--primary-dark);border:1px solid var(--border);margin-left:6px">' +
        esc(L('Full access', 'Akses penuh')) + '</span>' +
        '<div style="font-size:12px;color:var(--text-3);margin-top:8px">' +
        esc(L('Owner and admin always have full access. This cannot be reduced here.', 'Owner dan admin sentiasa ada akses penuh. Ni tak boleh dikurangkan di sini.')) +
        '</div>';
    }
    if (wrap) { wrap.innerHTML = ''; wrap.style.display = 'none'; }
  }

  function renderEditable() {
    var wrap = document.getElementById('role-perms-wrap');
    var locked = document.getElementById('rp-locked');
    if (locked) locked.style.display = 'none';
    if (!wrap) return;
    wrap.style.display = '';
    if (typeof _rpEnsureStandardRoles === 'function') _rpEnsureStandardRoles();
    var role = RP.active;
    var isStd = (window.RP_STANDARD_ROLES || []).indexOf(role) >= 0;
    var mods = (window._rolePermsState && _rolePermsState[role]) || [];
    var sections = window.RP_SECTIONS || [];
    var tStd = L('Standard', 'Standard');
    var sectionsHtml = sections.map(function (sec) {
      var secLabel = bm() ? sec.bm : sec.en;
      var boxes = (sec.modules || []).map(function (m) {
        var checked = mods.indexOf(m.id) >= 0 ? 'checked' : '';
        var lab = bm() ? m.bm : m.en;
        return '<label><span>' + lab + '</span>' +
          '<input type="checkbox" ' + checked + ' onchange="_rpToggleModule(\'' + jsq(role) + '\',\'' + m.id + '\',this.checked)">' +
          '</label>';
      }).join('');
      return '<div style="margin-bottom:10px">' +
        '<div style="font-size:11px;font-weight:600;color:var(--text-3);text-transform:uppercase;letter-spacing:.04em;margin-bottom:6px">' + secLabel + '</div>' +
        '<div style="display:flex;flex-wrap:wrap;gap:4px 14px">' + boxes + '</div></div>';
    }).join('');
    var count = (mods || []).length;
    wrap.innerHTML = '<div style="border:1px solid var(--border);border-radius:var(--radius-sm);padding:14px;margin-bottom:12px">' +
      '<div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;gap:8px;flex-wrap:wrap">' +
      '<div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap">' +
      '<strong style="font-size:14px">' + esc(labelOf(role)) + '</strong>' +
      (isStd ? '<span style="font-size:10px;padding:2px 7px;border-radius:99px;background:var(--primary-light);color:var(--primary-dark);border:1px solid var(--border)">' + tStd + '</span>' : '') +
      '<span style="font-size:11px;color:var(--text-3)">' + count + ' ' + esc(L('modules', 'modul')) + '</span></div>' +
      '<div style="display:flex;gap:6px;align-items:center">' +
      '<button type="button" class="btn btn-outline btn-sm" style="padding:2px 8px;font-size:11px" onclick="_rpSelectAll(\'' + jsq(role) + '\',true)">' + esc(L('Select all', 'Pilih semua')) + '</button>' +
      '<button type="button" class="btn btn-outline btn-sm" style="padding:2px 8px;font-size:11px" onclick="_rpSelectAll(\'' + jsq(role) + '\',false)">' + esc(L('Clear', 'Kosongkan')) + '</button>' +
      (isStd ? '' : '<button class="btn btn-outline btn-sm" style="padding:2px 8px;color:var(--danger);border-color:var(--danger)" onclick="_rpRemoveRole(\'' + jsq(role) + '\')"><i class="ti ti-trash"></i></button>') +
      '</div></div>' + sectionsHtml + '</div>';
  }

  function loadStaff() {
    if (!window.sb || !APP || !APP.tenant || !APP.tenant.id) { RP.staffOk = false; return Promise.resolve(); }
    return sb.from('user_profiles').select('id,full_name,email,role,is_active,deleted_at')
      .eq('tenant_id', APP.tenant.id).is('deleted_at', null)
      .then(function (r) {
        if (r.error) { RP.staffOk = false; RP.staff = []; return; }
        RP.staff = r.data || [];
        RP.staffOk = true;
      }, function () { RP.staffOk = false; RP.staff = []; });
  }

  function loadAudit() {
    if (!window.sb || !APP || !APP.tenant || !APP.tenant.id) { RP.auditOk = false; return Promise.resolve(); }
    return sb.from('audit_logs').select('id,action,table_name,created_at,user_id,record_id,old_data,new_data')
      .eq('tenant_id', APP.tenant.id)
      .in('table_name', ['user_profiles', 'tenants'])
      .order('created_at', { ascending: false })
      .limit(40)
      .then(function (r) {
        if (r.error) { RP.auditOk = false; RP.audit = []; return; }
        var rows = r.data || [];
        var uids = [];
        rows.forEach(function (a) { if (a.user_id && uids.indexOf(a.user_id) < 0) uids.push(a.user_id); });
        if (!uids.length) { RP.audit = rows; RP.auditOk = true; return; }
        return sb.from('user_profiles').select('id,full_name,role').in('id', uids).then(function (p) {
          var map = {}, pa = {};
          (p.data || []).forEach(function (u) {
            map[u.id] = u.full_name;
            if (roleKey(u.role) === 'platform_admin') pa[u.id] = true;
          });
          RP.audit = rows.filter(function (a) { return !pa[a.user_id]; }).map(function (a) {
            a._name = map[a.user_id] || '';
            return a;
          });
          RP.auditOk = true;
        }, function () { RP.audit = rows; RP.auditOk = true; });
      }, function () { RP.auditOk = false; RP.audit = []; });
  }

  var loadingMeta = false;
  function refreshMeta() {
    if (loadingMeta) return;
    loadingMeta = true;
    Promise.all([loadStaff(), loadAudit()]).then(function () {
      loadingMeta = false;
      var sh = document.getElementById('rp-staff-host');
      var ah = document.getElementById('rp-audit-host');
      if (sh) renderStaff(sh);
      if (ah) renderAudit(ah);
    }, function () { loadingMeta = false; });
  }

  function renderList() {
    if (!document.getElementById('role-perms-wrap')) return;
    if (typeof _rpEnsureStandardRoles === 'function') _rpEnsureStandardRoles();
    ensureActive();
    paintChrome();
    if (isLocked(RP.active)) renderLocked();
    else renderEditable();
    refreshMeta();
  }

  /* ---- wraps ---- */
  var origRender = window._rpRenderList;
  window._rpRenderList = function () {
    renderList();
  };
  if (origRender && origRender._rpBdWrapped) {
    /* sync already wrapped a previous fn; we replaced it, decorate is added again when sync boots after us */
  }

  var origToggle = window._rpToggleModule;
  window._rpToggleModule = function (role, moduleId, checked) {
    if (checked && !confirmSensitive(role, [moduleId])) {
      if (typeof _rpRenderList === 'function') _rpRenderList();
      return;
    }
    if (typeof origToggle === 'function') return origToggle.apply(this, arguments);
    var arr = (window._rolePermsState && _rolePermsState[role]) || [];
    if (checked) { if (arr.indexOf(moduleId) < 0) arr.push(moduleId); }
    else { var i = arr.indexOf(moduleId); if (i > -1) arr.splice(i, 1); }
    if (window._rolePermsState) _rolePermsState[role] = arr;
  };

  var origSelectAll = window._rpSelectAll;
  window._rpSelectAll = function (role, on) {
    if (on) {
      var all = typeof window._rpAllModuleIds === 'function' ? window._rpAllModuleIds() : (window.RP_MODULES || []).map(function (m) { return m.id; });
      var extra = Object.keys(SENSITIVE);
      var ids = all.concat(extra.filter(function (id) { return all.indexOf(id) < 0; }));
      if (!confirmSensitive(role, ids)) return;
    }
    if (typeof origSelectAll === 'function') return origSelectAll.apply(this, arguments);
  };

  var origRemove = window._rpRemoveRole;
  window._rpRemoveRole = function (role) {
    if (typeof origRemove === 'function') origRemove.apply(this, arguments);
    if (same(RP.active, role)) RP.active = 'staff';
    if (typeof _rpRenderList === 'function') _rpRenderList();
  };

  var origAdd = window._rpAddRole;
  window._rpAddRole = function () {
    var input = document.getElementById('rp-new-role');
    var next = input ? roleKey(input.value).replace(/[^a-z0-9 _-]/g, '').replace(/\s+/g, ' ').trim().slice(0, 40) : '';
    if (typeof origAdd === 'function') origAdd.apply(this, arguments);
    if (next && !isLocked(next)) {
      RP.active = next;
      if (typeof _rpRenderList === 'function') _rpRenderList();
    }
  };

  var origSave = window._rpSave;
  window._rpSave = async function () {
    var before = JSON.parse(JSON.stringify(window._rolePermsState || {}));
    if (typeof origSave === 'function') await origSave.apply(this, arguments);
    var msg = document.getElementById('rp-save-msg');
    if (msg && /disimpan|saved/i.test(msg.textContent || '')) {
      if (!isPA() && typeof auditLog === 'function') {
        try { auditLog('update', 'tenants', APP.tenant && APP.tenant.id, { roles: before }, { roles: JSON.parse(JSON.stringify(window._rolePermsState || {})) }); } catch (e) {}
      }
      refreshMeta();
    }
  };

  var origAudit = window.auditLog;
  if (typeof origAudit === 'function' && !origAudit._rpPaWrapped) {
    window.auditLog = function () {
      try { if (isPA()) return; } catch (e) {}
      return origAudit.apply(this, arguments);
    };
    window.auditLog._rpPaWrapped = true;
  }

  function notifyRoleChange(userId, fromRole, toRole, name) {
    if (isPA()) return;
    if (!window.NT || typeof NT.notify !== 'function' || !NT.on) return;
    var fromL = labelOf(fromRole), toL = labelOf(toRole);
    var who = name || L('A team member', 'Seorang ahli pasukan');
    NT.notify({
      users: [userId],
      kind: 'for_you',
      type: 'assigned.role_change',
      category: 'admin',
      title: L('Your role was changed', 'Peranan anda telah ditukar'),
      body: L('New role: ' + toL + '. Close the app fully or sign out and in again to see the new menu.',
        'Peranan baru: ' + toL + '. Tutup app habis atau log keluar, kemudian masuk semula untuk nampak menu baru.'),
      link: { page: 'settings' },
      ref_table: 'user_profiles',
      ref_id: userId
    });
    NT.notify({
      roles: ['owner', 'admin'],
      kind: 'for_you',
      type: 'assigned.role_change',
      category: 'admin',
      title: L('Staff role updated', 'Peranan staf dikemaskini'),
      body: who + ': ' + fromL + ' → ' + toL,
      link: { page: 'admin' },
      ref_table: 'user_profiles',
      ref_id: userId
    });
  }

  var origAdminSave = window._adminSaveUser;
  if (typeof origAdminSave === 'function' && !origAdminSave._rpWrapped) {
    window._adminSaveUser = async function (userId) {
      var sel = document.getElementById('adm-role-' + userId);
      var from = roleKey(sel && sel.getAttribute('data-cur'));
      var to = roleKey(sel && sel.value);
      var name = '';
      try {
        var row = sel && sel.closest('tr');
        if (row) name = (row.querySelector('td') && row.querySelector('td').textContent || '').trim();
      } catch (e) {}
      var origA = window.auditLog;
      if (typeof origA === 'function' && !same(from, to)) {
        window.auditLog = function (action, table, id, oldD, newD) {
          if (table === 'user_profiles' && same(id, userId) && oldD === undefined) {
            return origA.call(this, action, table, id, { role: from }, { role: to });
          }
          return origA.apply(this, arguments);
        };
      }
      try {
        await origAdminSave.apply(this, arguments);
      } finally {
        if (origA) window.auditLog = origA;
      }
      var sel2 = document.getElementById('adm-role-' + userId);
      var now = roleKey(sel2 && sel2.getAttribute('data-cur'));
      if (to && same(now, to) && !same(from, to)) notifyRoleChange(userId, from, to, name);
    };
    window._adminSaveUser._rpWrapped = true;
  }

  /* expose helpers for tests */
  RP.templates = TEMPLATES;
  RP.sensitive = SENSITIVE;
  RP.isLocked = isLocked;
  RP.previewMenu = previewMenu;
  RP.confirmSensitive = confirmSensitive;
})();
