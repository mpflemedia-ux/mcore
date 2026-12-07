/* M-Core App Lock PIN (server-side). window.PINL
   PIN lives in public.user_pins (bcrypt, never readable by clients) and is set/verified only through RPCs:
   pin_status, pin_verify, pin_set, pin_disable, pin_forgot_clear, pin_admin_reset, pin_team_status, pin_session_ok.
   It is an app lock (UX lock after login on this device), not a second factor: data stays protected by login + RLS.
   Feature-detect: while the RPCs are not deployed (PGRST202 / 42883) every function falls back to the legacy
   index.html flow (permissions.pin_hash), so this file can ship before the SQL.
   Lockout 5 wrong -> 15 min, 10 -> 1 hour (server). "Lupa PIN?" = re-enter password (fresh sign-in, server checks
   auth.jwt() amr <= 5 min) -> PIN cleared (bell + push to the user) -> set a new PIN or continue without.
   Owner/admin (admin cannot reset an owner) and a platform admin in an active, editable support session reset a
   user's PIN from Admin -> Team with a reason (audit + bell/push to the user and the tenant owner(s)). */
(function () {
  if (window.PINL) return;
  var P = window.PINL = { has: null, st: null };
  var legacy = {
    gate: window._requirePinGate, verify: window.doVerifyPin, save: window._settingsSavePin,
    settings: window.renderSettings, team: window.renderAdminTeam, items: window._obcItems
  };
  function bm() { return typeof _pinBm === 'function' ? _pinBm() : (typeof APP === 'undefined' || APP.language !== 'en'); }
  function L(en, ms) { return bm() ? ms : en; }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return '&#' + c.charCodeAt(0) + ';'; }); }
  function toast(m, k) { try { showToast(m, k || 'success'); } catch (e) {} }
  function errText(e) { try { return typeof _errMsg === 'function' ? _errMsg(e) : String(e && e.message || e); } catch (x) { return String(e); } }
  function missing(err) { var m = String((err && (err.code || '')) + ' ' + (err && err.message || '')); return /PGRST202|42883|Could not find the function|does not exist/i.test(m); }
  function inSupport() { try { return typeof _pinInSupport === 'function' && _pinInSupport(); } catch (e) { return false; } }
  function supportEditable() { try { return inSupport() && !(window.PAE && PAE.viewOnly && PAE.viewOnly()); } catch (e) { return false; } }
  function hhmm(ts) {
    var d = new Date(ts); if (isNaN(d)) return '';
    var h = d.getHours(), m = String(d.getMinutes()).padStart(2, '0'), ap = h >= 12 ? 'PM' : 'AM'; h = h % 12 || 12;
    return h + ':' + m + ' ' + ap;
  }

  /* ---------- RPC layer (feature-detected) ---------- */
  P.rpc = async function (fn, args) {
    if (P.has === false) return { missing: true };
    var r;
    try { r = await sb.rpc(fn, args || {}); } catch (e) { return { error: e }; }
    if (r.error && missing(r.error)) { P.has = false; return { missing: true }; }
    if (!r.error) P.has = true;
    return r;
  };
  P.status = async function () {
    var r = await P.rpc('pin_status');
    if (r.missing || r.error) return null;
    P.st = r.data || { enabled: false };
    try { if (APP.user) { APP.user.permissions = Object.assign({}, APP.user.permissions || {}, { pin_enabled: !!P.st.enabled }); } } catch (e) {}
    return P.st;
  };
  P.verify = function (pin) { return P.rpc('pin_verify', { p_pin: String(pin || '') }); };
  P.set = function (pin, cur) { return P.rpc('pin_set', { p_new: String(pin || ''), p_current: cur == null ? null : String(cur) }); };
  P.disable = function (cur) { return P.rpc('pin_disable', { p_current: String(cur || '') }); };
  P.forgotClear = function () { return P.rpc('pin_forgot_clear'); };
  P.adminReset = function (uid, reason) { return P.rpc('pin_admin_reset', { p_user: uid, p_reason: String(reason || '') }); };
  P.teamStatus = function (tid) { return P.rpc('pin_team_status', { p_tenant: tid }); };
  P.sessionOk = function () { return P.rpc('pin_session_ok'); };

  function errMsg(code, d) {
    d = d || {};
    if (code === 'PIN_WEAK') return L('Choose a 4–8 digit PIN that is not a simple sequence (e.g. 1234, 0000).', 'Pilih PIN 4–8 digit yang bukan urutan mudah (cth. 1234, 0000).');
    if (code === 'PIN_CURRENT_WRONG' || code === 'PIN_WRONG') {
      if (d.locked_until) return L('Too many attempts. Try again after ' + hhmm(d.locked_until) + '.', 'Terlalu banyak cubaan. Cuba lagi selepas ' + hhmm(d.locked_until) + '.');
      return L('Incorrect PIN', 'PIN salah') + (d.attempts_left != null ? L(' — ' + d.attempts_left + ' attempt(s) left.', ' — baki ' + d.attempts_left + ' cubaan.') : '.');
    }
    if (code === 'LOCKED') return L('Too many attempts. Try again after ' + hhmm(d.locked_until) + '.', 'Terlalu banyak cubaan. Cuba lagi selepas ' + hhmm(d.locked_until) + '.');
    if (code === 'REAUTH_REQUIRED') return L('Please confirm your password again.', 'Sila sahkan kata laluan anda semula.');
    if (code === 'REASON_REQUIRED') return L('A reason is required (at least 3 characters).', 'Sebab diperlukan (sekurang-kurangnya 3 aksara).');
    if (code === 'NO_SUPPORT_SESSION') return L('Platform admins can reset a PIN only in an active, editable support session for this tenant.', 'Platform admin hanya boleh set semula PIN dalam sesi Support aktif (bukan lihat sahaja) untuk tenant ini.');
    if (code === 'FORBIDDEN') return L('You are not allowed to reset this user\'s PIN.', 'Anda tidak dibenarkan set semula PIN pengguna ini.');
    if (code === 'NO_PIN') return L('This user has no app lock PIN.', 'Pengguna ini tiada PIN kunci aplikasi.');
    if (code === 'USE_FORGOT') return L('Use "Forgot PIN?" for your own account.', 'Guna "Lupa PIN?" untuk akaun anda sendiri.');
    return L('Could not complete. Please try again.', 'Tidak dapat diselesaikan. Sila cuba lagi.');
  }

  /* ---------- PIN login screen ---------- */
  function css() {
    if ($('pinl-css')) return;
    var s = document.createElement('style'); s.id = 'pinl-css';
    s.textContent = '.pinl-link{display:block;width:100%;margin-top:10px;background:none;border:0;color:var(--primary);font:inherit;font-size:13px;font-weight:600;cursor:pointer;min-height:44px;white-space:nowrap}' +
      '.pinl-link:hover{text-decoration:underline}' +
      '.pinl-panel{display:none}.pinl-panel.on{display:block}' +
      '.pinl-lock{display:flex;gap:8px;align-items:flex-start;font-size:13px;line-height:1.45;color:var(--text);background:var(--bg);border:1px solid var(--border);border-left:3px solid var(--warning);border-radius:var(--radius-sm);padding:10px 12px;margin-bottom:12px}' +
      '.pinl-lock i{color:var(--warning);font-size:16px;flex:0 0 auto}' +
      '.pinl-st{display:inline-flex;align-items:center;gap:6px;font-size:12px;font-weight:600;padding:3px 10px;border-radius:999px;border:1px solid var(--border);background:var(--bg);color:var(--text-2)}' +
      '.pinl-st.on{color:var(--success);border-color:var(--success)}.pinl-st.lk{color:var(--warning);border-color:var(--warning)}' +
      '.pinl-btns{display:flex;flex-wrap:wrap;gap:8px}.pinl-btns .btn{white-space:nowrap}';
    document.head.appendChild(s);
  }
  function ensureScreen() {
    css();
    var fp = $('form-pin'); if (!fp) return null;
    if (!$('pinl-main')) {
      // wrap the legacy PIN controls in a panel and add Forgot PIN + new PIN panels
      var main = document.createElement('div'); main.id = 'pinl-main'; main.className = 'pinl-panel on';
      while (fp.firstChild) main.appendChild(fp.firstChild);
      fp.appendChild(main);
      var err = $('pin-error'); if (err) fp.insertBefore(err, main);
      main.insertAdjacentHTML('afterbegin', '<div id="pinl-lockbox"></div>');
      main.insertAdjacentHTML('beforeend', '<button type="button" class="pinl-link" id="pinl-forgot-link"></button>');
      fp.insertAdjacentHTML('beforeend',
        '<div id="pinl-forgot" class="pinl-panel">' +
          '<p style="font-size:14px;font-weight:600;margin-bottom:4px" id="pinl-f-title"></p>' +
          '<p style="font-size:13px;color:var(--text-3);margin-bottom:12px" id="pinl-f-hint"></p>' +
          '<div class="form-group"><label class="form-label" for="pinl-pass" id="pinl-pass-l"></label>' +
          '<input type="password" id="pinl-pass" class="form-input" autocomplete="current-password"></div>' +
          '<button class="btn btn-primary" style="width:100%;margin-top:8px;white-space:nowrap" id="pinl-f-go"></button>' +
          '<button class="btn btn-outline" style="width:100%;margin-top:8px;white-space:nowrap" id="pinl-f-back"></button>' +
        '</div>' +
        '<div id="pinl-new" class="pinl-panel">' +
          '<p style="font-size:14px;font-weight:600;margin-bottom:4px" id="pinl-n-title"></p>' +
          '<p style="font-size:13px;color:var(--text-3);margin-bottom:12px" id="pinl-n-hint"></p>' +
          '<div class="form-group"><label class="form-label" for="pinl-n1" id="pinl-n1-l"></label>' +
          '<input type="password" id="pinl-n1" class="form-input" inputmode="numeric" maxlength="8" placeholder="••••••" autocomplete="off"></div>' +
          '<div class="form-group"><label class="form-label" for="pinl-n2" id="pinl-n2-l"></label>' +
          '<input type="password" id="pinl-n2" class="form-input" inputmode="numeric" maxlength="8" placeholder="••••••" autocomplete="off"></div>' +
          '<button class="btn btn-primary" style="width:100%;margin-top:8px;white-space:nowrap" id="pinl-n-go"></button>' +
          '<button class="btn btn-outline" style="width:100%;margin-top:8px;white-space:nowrap" id="pinl-n-skip"></button>' +
        '</div>');
      $('pinl-forgot-link').onclick = showForgot;
      $('pinl-f-back').onclick = function () { P.forgotBusy = false; panel('main'); };
      $('pinl-f-go').onclick = doForgot;
      $('pinl-n-go').onclick = doNewPin;
      $('pinl-n-skip').onclick = function () { finish(); };
      $('pinl-pass').addEventListener('keydown', function (e) { if (e.key === 'Enter') doForgot(); });
      $('pinl-n2').addEventListener('keydown', function (e) { if (e.key === 'Enter') doNewPin(); });
      var pi = $('pin-input'); if (pi) pi.addEventListener('keydown', function (e) { if (e.key === 'Enter') window.doVerifyPin(); });
    }
    applyLang();
    return fp;
  }
  function applyLang() {
    var set = function (id, t) { var el = $(id); if (el) el.textContent = t; };
    set('pin-hint', L('Enter your app lock PIN', 'Masukkan PIN kunci aplikasi anda'));
    set('btn-pin', L('Verify PIN', 'Sahkan PIN'));
    set('btn-pin-cancel', L('Cancel', 'Batal'));
    set('pinl-forgot-link', L('Forgot PIN?', 'Lupa PIN?'));
    set('pinl-f-title', L('Forgot PIN?', 'Lupa PIN?'));
    set('pinl-f-hint', L('Confirm your password. Your PIN will be cleared and you can set a new one. You will get a notification.', 'Sahkan kata laluan anda. PIN akan dikosongkan dan anda boleh tetapkan PIN baru. Anda akan terima notifikasi.'));
    set('pinl-pass-l', L('Password', 'Kata laluan'));
    set('pinl-f-go', L('Confirm & set new PIN', 'Sahkan & set PIN baru'));
    set('pinl-f-back', L('Back', 'Kembali'));
    set('pinl-n-title', L('Set a new PIN', 'Tetapkan PIN baru'));
    set('pinl-n-hint', L('4–8 digits. Not a simple sequence like 1234.', '4–8 digit. Bukan urutan mudah seperti 1234.'));
    set('pinl-n1-l', L('New PIN', 'PIN baru'));
    set('pinl-n2-l', L('Confirm PIN', 'Sahkan PIN'));
    set('pinl-n-go', L('Save PIN', 'Simpan PIN'));
    set('pinl-n-skip', L('Continue without PIN', 'Teruskan tanpa PIN'));
  }
  P.applyLang = applyLang;
  var legacyApply = window._pinApplyLang;
  window._pinApplyLang = function () { if (typeof legacyApply === 'function') legacyApply(); if ($('pinl-main')) applyLang(); };
  function panel(which) {
    ['main', 'forgot', 'new'].forEach(function (k) { var el = $('pinl-' + k); if (el) el.classList.toggle('on', k === which); });
    showErr('');
    var f = which === 'main' ? $('pin-input') : which === 'forgot' ? $('pinl-pass') : $('pinl-n1');
    if (f) setTimeout(function () { try { f.focus(); } catch (e) {} }, 30);
  }
  function showErr(m) { var e = $('pin-error'); if (!e) return; e.textContent = m || ''; e.classList.toggle('show', !!m); }
  function lockBox(st) {
    var b = $('pinl-lockbox'); if (!b) return;
    var locked = st && st.locked_until && new Date(st.locked_until) > new Date();
    b.innerHTML = locked ? '<div class="pinl-lock" role="status"><i class="ti ti-lock"></i><span>' +
      esc(L('Too many attempts. Try again after ' + hhmm(st.locked_until) + ', or use "Forgot PIN?".', 'Terlalu banyak cubaan. Cuba lagi selepas ' + hhmm(st.locked_until) + ', atau guna "Lupa PIN?".')) + '</span></div>' : '';
    var btn = $('btn-pin'); if (btn) btn.disabled = !!locked;
  }
  function showScreen(user, st) {
    document.getElementById('shell').classList.remove('active');
    document.getElementById('auth-page').style.display = 'flex';
    ['form-login', 'form-register', 'form-forgot', 'form-reset', 'form-reset-otp'].forEach(function (id) { var el = $(id); if (el) el.style.display = 'none'; });
    var tabs = document.querySelector('.auth-tabs'); if (tabs) tabs.style.display = 'none';
    var fp = ensureScreen(); if (fp) fp.style.display = 'block';
    panel('main'); lockBox(st);
    var pi = $('pin-input'); if (pi) pi.value = '';
    window._pendingPinUser = user;
  }
  async function finish() {
    try { _pinMarkVerified(); } catch (e) {}
    P.forgotBusy = false;
    var user = window._pendingPinUser || (await sb.auth.getUser()).data.user;
    window._pendingPinUser = null; window._pendingPinProfile = null;
    var fp = $('form-pin'); if (fp) fp.style.display = 'none';
    var tabs = document.querySelector('.auth-tabs'); if (tabs) tabs.style.display = '';
    await loadUserSession(user, { skipPin: true });
  }

  window._requirePinGate = async function (user) {
    if (P.forgotBusy) return true; // forgot-PIN re-auth fires SIGNED_IN: keep the PIN screen as it is
    var st = await P.status();
    if (!st) return legacy.gate ? legacy.gate.apply(this, arguments) : false;
    if (!st.enabled) return false;
    if (_pinIsVerified()) return false;
    try { var pr = await sb.from('user_profiles').select('language').eq('id', user.id).maybeSingle(); window._pendingPinProfile = pr.data || null; } catch (e) {}
    showScreen(user, st);
    return true;
  };

  window.doVerifyPin = async function () {
    if (P.has === false) return legacy.verify && legacy.verify.apply(this, arguments);
    var btn = $('btn-pin'), pin = String(($('pin-input') || {}).value || '').trim();
    showErr('');
    if (!/^\d{4,8}$/.test(pin)) { showErr(L('PIN must be 4–8 digits.', 'PIN mesti 4–8 digit.')); return; }
    if (btn) { btn.disabled = true; btn.innerHTML = '<div class="spinner"></div>'; }
    var r = await P.verify(pin);
    if (btn) { btn.disabled = false; btn.textContent = L('Verify PIN', 'Sahkan PIN'); }
    if (r.missing) return legacy.verify && legacy.verify.apply(this, arguments);
    if (r.error) { showErr(errText(r.error)); return; }
    var d = r.data || {};
    if (d.ok) { P.st = { enabled: true }; return finish(); }
    var pi = $('pin-input'); if (pi) { pi.value = ''; pi.focus(); }
    lockBox(d);
    showErr(d.locked_until ? '' : errMsg('PIN_WRONG', d));
  };

  function showForgot() { P.forgotBusy = true; var p = $('pinl-pass'); if (p) p.value = ''; panel('forgot'); }
  async function doForgot() {
    var btn = $('pinl-f-go'), pass = String(($('pinl-pass') || {}).value || '');
    if (!pass) { showErr(L('Enter your password.', 'Masukkan kata laluan anda.')); return; }
    showErr(''); if (btn) { btn.disabled = true; btn.innerHTML = '<div class="spinner"></div>'; }
    try {
      var u = window._pendingPinUser || (await sb.auth.getUser()).data.user;
      var a = await sb.auth.signInWithPassword({ email: u.email, password: pass });
      if (a.error) throw a.error;
      if (a.data && a.data.user) window._pendingPinUser = a.data.user;
      var r = await P.forgotClear();
      if (r.error) throw r.error;
      var d = r.data || {};
      if (!d.ok) { showErr(errMsg(d.error, d)); return; }
      P.st = { enabled: false };
      var n1 = $('pinl-n1'), n2 = $('pinl-n2'); if (n1) n1.value = ''; if (n2) n2.value = '';
      panel('new');
      toast(L('PIN cleared. Set a new PIN or continue without.', 'PIN dikosongkan. Tetapkan PIN baru atau teruskan tanpa PIN.'), 'success');
    } catch (e) {
      showErr(/invalid login|invalid_credentials/i.test(String(e && e.message)) ? L('Incorrect password.', 'Kata laluan salah.') : errText(e));
    } finally { if (btn) { btn.disabled = false; btn.textContent = L('Confirm & set new PIN', 'Sahkan & set PIN baru'); } }
  }
  async function doNewPin() {
    var a = String(($('pinl-n1') || {}).value || '').trim(), b = String(($('pinl-n2') || {}).value || '').trim();
    if (!/^\d{4,8}$/.test(a)) { showErr(L('PIN must be 4–8 digits.', 'PIN mesti 4–8 digit.')); return; }
    if (a !== b) { showErr(L('PINs do not match.', 'PIN tidak sama.')); return; }
    var btn = $('pinl-n-go'); if (btn) btn.disabled = true;
    var r = await P.set(a, null);
    if (btn) btn.disabled = false;
    if (r.error) { showErr(errText(r.error)); return; }
    var d = r.data || {};
    if (!d.ok) { showErr(errMsg(d.error, d)); return; }
    P.st = { enabled: true };
    toast(L('New PIN saved.', 'PIN baru disimpan.'), 'success');
    finish();
  }

  /* ---------- Settings → App Lock PIN card ---------- */
  function cardHtml(st) {
    var on = !!(st && st.enabled), locked = st && st.locked_until && new Date(st.locked_until) > new Date();
    var badge = '<span class="pinl-st ' + (locked ? 'lk' : on ? 'on' : '') + '"><i class="ti ti-' + (locked ? 'lock' : on ? 'shield-check' : 'shield-off') + '"></i>' +
      esc(locked ? L('Locked until ' + hhmm(st.locked_until), 'Dikunci hingga ' + hhmm(st.locked_until)) : on ? L('Active', 'Aktif') : L('Not active', 'Tidak aktif')) + '</span>';
    var note = inSupport() ? '<div role="note" class="pinl-lock"><i class="ti ti-user-shield"></i><span>' +
      esc(L('This is YOUR own (Platform Admin) PIN, not this tenant\'s account. To reset a tenant user\'s PIN use Admin → Team.', 'Ini PIN akaun anda sendiri (Platform Admin), bukan akaun tenant ini. Untuk set semula PIN pengguna tenant, guna Admin → Pasukan.')) + '</span></div>' : '';
    return '<div class="card-header"><div class="card-title">' + esc(L('App Lock PIN', 'PIN Kunci Aplikasi')) + '</div>' + badge + '</div>' +
      '<div style="padding:16px">' +
      '<p style="font-size:12.5px;color:var(--text-3);margin-bottom:12px;line-height:1.5">' + esc(L(
        'Locks the app on this device after you sign in: you are asked for a 4–8 digit PIN. It is not a replacement for your password and not a second factor. Stored securely on the server; 5 wrong tries lock it for 15 minutes.',
        'Mengunci aplikasi pada peranti ini selepas anda log masuk: anda diminta PIN 4–8 digit. Ia bukan pengganti kata laluan dan bukan faktor kedua. Disimpan dengan selamat di server; 5 cubaan salah mengunci selama 15 minit.')) + '</p>' + note +
      (on ? '<div class="form-group"><label class="form-label" for="pinl-cur">' + esc(L('Current PIN', 'PIN semasa')) + '</label>' +
        '<input type="password" id="pinl-cur" class="form-input" inputmode="numeric" maxlength="8" placeholder="••••••" autocomplete="off"></div>' : '') +
      '<div class="form-group"><label class="form-label" for="pin-new">' + esc(on ? L('New PIN', 'PIN baru') : L('PIN', 'PIN')) + '</label>' +
      '<input type="password" id="pin-new" class="form-input" inputmode="numeric" maxlength="8" placeholder="••••••" autocomplete="off"></div>' +
      '<div class="form-group"><label class="form-label" for="pin-confirm">' + esc(L('Confirm PIN', 'Sahkan PIN')) + '</label>' +
      '<input type="password" id="pin-confirm" class="form-input" inputmode="numeric" maxlength="8" placeholder="••••••" autocomplete="off"></div>' +
      '<div class="pinl-btns"><button type="button" class="btn btn-primary btn-sm" data-pinl="save"><i class="ti ti-lock"></i> ' + esc(on ? L('Change PIN', 'Tukar PIN') : L('Turn on PIN', 'Aktifkan PIN')) + '</button>' +
      (on ? '<button type="button" class="btn btn-outline btn-sm" data-pinl="off"><i class="ti ti-lock-open"></i> ' + esc(L('Turn off PIN', 'Lumpuhkan PIN')) + '</button>' : '') + '</div>' +
      '</div>';
  }
  async function paintCard() {
    var card = $('stg-pin'); if (!card) return;
    var st = await P.status();
    if (!st) return; // RPCs not deployed: legacy card stays
    css(); card.innerHTML = cardHtml(st);
    card.querySelector('.card-header').style.cssText = 'display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap';
    card.onclick = async function (e) {
      var b = e.target.closest('[data-pinl]'); if (!b) return;
      var k = b.getAttribute('data-pinl');
      var cur = String(($('pinl-cur') || {}).value || '').trim();
      if (k === 'off') {
        if (!/^\d{4,8}$/.test(cur)) { toast(L('Enter your current PIN.', 'Masukkan PIN semasa.'), 'error'); return; }
        b.disabled = true; var r0 = await P.disable(cur); b.disabled = false;
        if (r0.error) { toast(errText(r0.error), 'error'); return; }
        if (!(r0.data || {}).ok) { toast(errMsg((r0.data || {}).error, r0.data), 'error'); return paintCard(); }
        try { _pinClearVerified(); } catch (x) {}
        toast(L('PIN turned off.', 'PIN dilumpuhkan.'), 'success'); return paintCard();
      }
      return window._settingsSavePin();
    };
  }
  window._settingsSavePin = async function () {
    if (P.has === false || !$('stg-pin') || !$('stg-pin').querySelector('[data-pinl]')) return legacy.save && legacy.save.apply(this, arguments);
    var on = !!(P.st && P.st.enabled);
    var cur = String(($('pinl-cur') || {}).value || '').trim();
    var a = String(($('pin-new') || {}).value || '').trim(), b = String(($('pin-confirm') || {}).value || '').trim();
    if (on && !/^\d{4,8}$/.test(cur)) { toast(L('Enter your current PIN.', 'Masukkan PIN semasa.'), 'error'); return; }
    if (!/^\d{4,8}$/.test(a)) { toast(L('PIN must be 4–8 digits.', 'PIN mesti 4–8 digit.'), 'error'); return; }
    if (a !== b) { toast(L('PINs do not match.', 'PIN tidak sama.'), 'error'); return; }
    var r = await P.set(a, on ? cur : null);
    if (r.missing) return legacy.save && legacy.save.apply(this, arguments);
    if (r.error) { toast(errText(r.error), 'error'); return; }
    var d = r.data || {};
    if (!d.ok) { toast(errMsg(d.error, d), 'error'); if (d.locked_until) paintCard(); return; }
    try { _pinMarkVerified(); } catch (x) {}
    toast(inSupport() ? L('Your own Platform Admin PIN was saved (not this tenant\'s account).', 'PIN akaun Platform Admin anda disimpan (bukan akaun tenant ini).') : L('PIN saved.', 'PIN disimpan.'), 'success');
    paintCard();
  };
  if (typeof legacy.settings === 'function') {
    window.renderSettings = async function (params) {
      var r = await legacy.settings.apply(this, arguments);
      await paintCard();
      if (params && params.tab === 'security') { var c = $('stg-pin'); if (c) setTimeout(function () { c.scrollIntoView({ behavior: 'smooth', block: 'center' }); }, 120); }
      return r;
    };
  }

  /* ---------- onboarding checklist item driven by pin_status() ---------- */
  if (typeof legacy.items === 'function') {
    window._obcItems = function () {
      var items = legacy.items.apply(this, arguments);
      return items.map(function (it) {
        if (it.key !== 'security_pin') return it;
        return Object.assign({}, it, { en: 'Set up your app lock PIN', bm: 'Tetapkan PIN kunci aplikasi anda',
          done: P.st ? !!P.st.enabled : it.done, onclick: "openPage('settings',{tab:'security'})" });
      });
    };
  }

  /* ---------- Admin → Team: "Reset PIN" ---------- */
  async function teamButtons() {
    var wrap = $('admin-team-wrap'); if (!wrap || !APP.tenant) return;
    var role = String((APP.user && APP.user.role) || '').toLowerCase();
    var pa = role === 'platform_admin';
    if (!(role === 'owner' || role === 'admin' || (pa && supportEditable()))) return;
    var r = await P.teamStatus(APP.tenant.id);
    if (r.missing || r.error) return;
    var set = {}; (r.data || []).forEach(function (x) { set[String(x.user_id || x)] = 1; });
    css();
    wrap.querySelectorAll('button[data-uid]').forEach(function (rm) {
      var uid = rm.getAttribute('data-uid'), trole = String(rm.getAttribute('data-role') || '').toLowerCase();
      var cell = rm.parentElement; if (!cell || cell.querySelector('[data-pinreset]')) return;
      if (!set[String(uid)]) return;
      if (trole === 'platform_admin') return;
      if (trole === 'owner' && role === 'admin') return;
      var b = document.createElement('button'); b.type = 'button'; b.className = 'btn btn-outline btn-sm';
      b.style.cssText = 'margin-left:6px;white-space:nowrap'; b.setAttribute('data-pinreset', uid); b.setAttribute('data-name', rm.getAttribute('data-name') || '');
      b.title = L('Reset this user\'s app lock PIN', 'Set semula PIN kunci aplikasi pengguna ini');
      b.setAttribute('aria-label', b.title);
      b.innerHTML = '<i class="ti ti-lock-open"></i>';
      cell.appendChild(b);
    });
    if (!wrap._pinlBound) {
      wrap._pinlBound = true;
      wrap.addEventListener('click', async function (e) {
        var b = e.target.closest('[data-pinreset]'); if (!b) return;
        var nm = b.getAttribute('data-name') || L('this user', 'pengguna ini');
        var reason = await _promptSheet(L('The app lock PIN of ' + nm + ' will be cleared. They will be notified, and so will the owner(s). Reason (required):',
          'PIN kunci aplikasi ' + nm + ' akan dikosongkan. Pengguna ini dan owner akan dimaklumkan. Sebab (wajib):'), '',
          { title: L('Reset PIN?', 'Set semula PIN?'), ok: L('Reset PIN', 'Set semula PIN'), danger: true });
        if (reason === null) return;
        if (String(reason).trim().length < 3) { toast(errMsg('REASON_REQUIRED'), 'error'); return; }
        var rr = await P.adminReset(b.getAttribute('data-pinreset'), String(reason).trim());
        if (rr.error) { toast(errText(rr.error), 'error'); return; }
        if (!(rr.data || {}).ok) { toast(errMsg((rr.data || {}).error), 'error'); return; }
        toast(L('PIN reset. The user can sign in and set a new PIN.', 'PIN diset semula. Pengguna boleh log masuk dan tetapkan PIN baru.'), 'success');
        b.remove();
      });
    }
  }
  if (typeof legacy.team === 'function') {
    var teamWrapped = function () {
      var r = legacy.team.apply(this, arguments);
      Promise.resolve(r).then(function () { setTimeout(teamButtons, 50); });
      return r;
    };
    teamWrapped._colFit = !!legacy.team._colFit;
    window.renderAdminTeam = teamWrapped;
  }
})();
