/* M-Core business controls (audit Phase 1) — segregation of duties in the app.
   Before an approval that could post a journal (expense claim, payment voucher, cash advance), ask the DB (sod_check):
   - not an approver role → stop with the reason;
   - approving your own record in a multi-user company → stop, or for the owner: a short reason sheet → sod_overrides row
     (DB audits it and rings the other approvers), then the normal approval runs. Solo companies are exempt (DB decides).
   The DB triggers stay the real guard; this only stops early so no journal is posted for an approval the DB would refuse.
   Feature-detect: no sod_check RPC → original behaviour. v1 */
(function () {
  if (window.BCX) return;
  var BCX = window.BCX = {};
  function bm() { return (window.APP && APP.language) !== 'en'; }
  function L(en, ms) { return bm() ? ms : en; }
  function esc(v) { return String(v == null ? '' : v).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function toast(m, t) { if (typeof showToast === 'function') showToast(m, t || 'error'); }

  (function css() {
    if (document.getElementById('bcx-css')) return;
    var st = document.createElement('style'); st.id = 'bcx-css';
    st.textContent = '.bcx-bg{position:fixed;inset:0;background:rgba(0,0,0,.45);z-index:10050;display:flex;align-items:center;justify-content:center;padding:16px}' +
      '.bcx-sh{background:var(--bg-card);color:var(--text);border:1px solid var(--border);border-radius:var(--radius-lg);box-shadow:var(--shadow-lg);width:100%;max-width:460px;padding:20px;box-sizing:border-box}' +
      '.bcx-ti{font-weight:700;font-size:16px;margin:0 0 6px}.bcx-sub{font-size:14px;color:var(--text-2);margin:0 0 12px;line-height:1.45}' +
      '.bcx-lb{display:block;font-size:13px;font-weight:600;margin:0 0 6px}.bcx-er{display:none;color:var(--danger);font-size:13px;margin-top:6px}' +
      '.bcx-acts{display:flex;flex-wrap:wrap;gap:10px;margin-top:16px}.bcx-acts .btn{flex:1 1 140px;min-height:44px;white-space:nowrap;justify-content:center}' +
      '@media (max-width:600px){.bcx-bg{align-items:flex-end;padding:0}.bcx-sh{max-width:none;border-radius:var(--radius-lg) var(--radius-lg) 0 0;padding-bottom:calc(20px + env(safe-area-inset-bottom))}}';
    document.head.appendChild(st);
  })();

  var DOC = {
    expense_claims: ['expense claim', 'tuntutan belanja'],
    payment_vouchers: ['payment voucher', 'baucar bayaran'],
    cash_advances: ['cash advance', 'pendahuluan tunai']
  };

  function reasonSheet(table) {
    return new Promise(function (res) {
      var d = DOC[table] || ['record', 'rekod'];
      var bg = document.createElement('div'); bg.className = 'bcx-bg';
      bg.innerHTML = '<div class="bcx-sh" role="dialog" aria-modal="true" aria-labelledby="bcx-ti">' +
        '<div class="bcx-ti" id="bcx-ti">' + esc(L('Approve your own ' + d[0] + '?', 'Luluskan ' + d[1] + ' anda sendiri?')) + '</div>' +
        '<p class="bcx-sub">' + esc(L('Another person normally approves this. As owner you can approve it yourself with a reason. The other approvers are notified and it is kept in the audit log.',
          'Biasanya orang lain yang meluluskan. Sebagai owner, anda boleh luluskan sendiri dengan sebab. Pelulus lain akan dimaklumkan dan ia direkod dalam log audit.')) + '</p>' +
        '<label class="bcx-lb" for="bcx-why">' + esc(L('Reason', 'Sebab')) + '</label>' +
        '<textarea id="bcx-why" class="form-input" rows="3" maxlength="500" data-no-titlecase="1" style="width:100%;box-sizing:border-box" placeholder="' +
        esc(L('e.g. Paid from my own card while the accountant is on leave', 'Contoh: Dibayar guna kad saya semasa akauntan bercuti')) + '"></textarea>' +
        '<div class="bcx-er" role="alert">' + esc(L('Write at least 3 characters.', 'Tulis sekurang-kurangnya 3 aksara.')) + '</div>' +
        '<div class="bcx-acts"><button type="button" class="btn btn-outline" data-n>' + esc(L('Cancel', 'Batal')) + '</button>' +
        '<button type="button" class="btn btn-primary" data-y>' + esc(L('Approve with reason', 'Lulus dengan sebab')) + '</button></div></div>';
      document.body.appendChild(bg);
      var ta = bg.querySelector('textarea'), done = function (v) { document.removeEventListener('keydown', onKey); bg.remove(); res(v); };
      function onKey(e) { if (e.key === 'Escape') done(null); }
      document.addEventListener('keydown', onKey);
      bg.querySelector('[data-n]').onclick = function () { done(null); };
      bg.onclick = function (e) { if (e.target === bg) done(null); };
      bg.querySelector('[data-y]').onclick = function () {
        var v = ta.value.trim(); if (v.length < 3) { bg.querySelector('.bcx-er').style.display = 'block'; ta.focus(); return; }
        done(v.slice(0, 500));
      };
      setTimeout(function () { ta.focus(); }, 30);
    });
  }

  /* resolves true = go on with the approval, false = stop */
  BCX.guard = async function (table, id) {
    try {
      var r = await sb.rpc('sod_check', { p_table: table, p_id: id || null });
      if (r.error) return true;               // RPC not installed → DB triggers still decide
      var d = r.data || {};
      if (d.ok) return true;
      if (d.code === 'APPROVER_ROLE_REQUIRED') { toast(_errMsg({ message: 'APPROVER_ROLE_REQUIRED' })); return false; }
      if (d.code !== 'SOD_SELF_APPROVE') return true;
      if (!d.can_override) { toast(_errMsg({ message: 'SOD_SELF_APPROVE' })); return false; }
      var why = await reasonSheet(table);
      if (!why) return false;
      var ins = await sb.from('sod_overrides').insert({ tenant_id: APP.tenant.id, table_name: table, record_id: id || null, reason: why });
      if (ins.error) { toast(_errMsg(ins.error)); return false; }
      return true;
    } catch (e) { return true; }
  };

  var DONE = ['approved', 'paid'];
  function wrap(name, decide) {
    var orig = window[name];
    if (typeof orig !== 'function' || orig._bcx) return false;
    var w = async function () {
      var args = arguments, chk = null;
      try { chk = await decide.apply(null, args); } catch (e) { chk = null; }
      if (chk && !(await BCX.guard(chk.table, chk.id))) return;
      return orig.apply(this, args);
    };
    w._bcx = true; window[name] = w; return true;
  }
  function install() {
    wrap('_expSave', async function (id) {
      var st = (document.getElementById('ef-status') || {}).value;
      if (DONE.indexOf(st) < 0) return null;
      if (id) {
        var cur = await sb.from('expense_claims').select('status').eq('id', id).eq('tenant_id', APP.tenant.id).maybeSingle();
        if (cur.data && DONE.indexOf(cur.data.status) >= 0) return null;
      }
      return { table: 'expense_claims', id: id || null };
    });
    wrap('_pvSetStatus', function (id, status) { return status === 'approved' ? { table: 'payment_vouchers', id: id } : null; });
    wrap('_advSetStatus', function (id, status) { return status === 'approved' ? { table: 'cash_advances', id: id } : null; });
  }
  /* pv-core.js re-wraps _pvSetStatus on load; install after every script has run */
  if (document.readyState === 'complete') setTimeout(install, 0); else window.addEventListener('load', function () { setTimeout(install, 0); });
})();
