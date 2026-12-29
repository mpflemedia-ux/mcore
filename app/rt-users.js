/* rt-users.js — RT Connect accounts share M-Core auth.
   Only signed-in users with no M-Core tenant are checked. Users with a tenant are unchanged. */
(function () {
  if (window.MCoreRTUsers) return;
  var URL_RT = 'https://mpflemedia-ux.github.io/rt-connect/';
  var RT_USER_I18N = {
    bm: {
      rt_user_title: 'Akaun ini untuk RT Connect',
      rt_user_body: 'Akaun anda didaftarkan untuk RT Connect. Buka RT Connect untuk meneruskan.',
      rt_user_open: 'Buka RT Connect',
      rt_user_signout: 'Log Keluar',
      rt_user_signout_error: 'Gagal log keluar. Sila cuba lagi.'
    },
    en: {
      rt_user_title: 'This account is for RT Connect',
      rt_user_body: 'Your account is registered for RT Connect. Open RT Connect to continue.',
      rt_user_open: 'Open RT Connect',
      rt_user_signout: 'Sign Out',
      rt_user_signout_error: 'Could not sign out. Please try again.'
    }
  };
  var activeId = null;

  function same(a, b) { return a != null && b != null && String(a) === String(b); }
  function lang() {
    var l = null;
    try { l = typeof _lsLang === 'function' ? _lsLang() : localStorage.getItem('nexerp_lang'); } catch (e) {}
    if (!l && typeof APP !== 'undefined' && APP) l = APP.language;
    return l === 'en' ? 'en' : 'bm';
  }
  function t(key) {
    var l = lang();
    try {
      if (typeof LANG !== 'undefined') {
        ['en', 'bm'].forEach(function (k) {
          if (LANG[k] && !LANG[k].rtUsers) LANG[k].rtUsers = RT_USER_I18N[k];
        });
        if (LANG[l] && LANG[l].rtUsers && LANG[l].rtUsers[key]) return LANG[l].rtUsers[key];
      }
    } catch (e) {}
    return RT_USER_I18N[l][key];
  }
  // RT Connect clears rt_registration (sets it to null) once the member row exists.
  function hasMeta(user) {
    var m = user && user.user_metadata;
    if (!m || !Object.prototype.hasOwnProperty.call(m, 'rt_registration')) return false;
    var v = m.rt_registration;
    return v != null && v !== false && v !== '';
  }
  async function isRT(user) {
    if (!user || !user.id) return false;
    if (hasMeta(user)) return true;
    try {
      var timer;
      var timeout = new Promise(function (resolve) { timer = setTimeout(function () { resolve(null); }, 5000); });
      var call = Promise.resolve(sb.rpc('rt_get_me'));
      var res;
      try { res = await Promise.race([call, timeout]); } finally { clearTimeout(timer); }
      if (!res || res.error || !res.data) return false;
      var d = res.data;
      return same(d.user_id, user.id) && Array.isArray(d.memberships) && d.memberships.length > 0;
    } catch (e) {
      console.warn('RT account check', e && e.message ? e.message : e);
      return false;
    }
  }
  function clear() {
    activeId = null;
    var el = document.getElementById('rt-user-screen');
    if (el) el.remove();
  }
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text) e.textContent = text;
    return e;
  }
  async function signOut(btn, err) {
    btn.disabled = true;
    err.textContent = '';
    try {
      // Local only: signing out of M-Core must not end the RT Connect session elsewhere.
      var r = await sb.auth.signOut({ scope: 'local' });
      if (r && r.error) throw r.error;
    } catch (e) {
      err.textContent = t('rt_user_signout_error');
      btn.disabled = false;
      return;
    }
    clear();
    try { _pinClearVerified(); } catch (e) {}
    APP.tenant = { id: null, code: null, name: null, plan: null, config: {} };
    APP.user = { id: null, name: null, email: null, role: null, module_override: null, language: APP.language, theme: APP.theme };
    APP.currentPage = null;
    try { _resetSessionLoadGuard(); } catch (e) {}
    showAuthPage();
  }
  function show(userId) {
    if (userId != null) activeId = String(userId);
    if (!document.getElementById('rt-user-style')) {
      var st = document.createElement('style');
      st.id = 'rt-user-style';
      st.textContent =
        '#rt-user-screen{position:fixed;inset:0;z-index:100001;display:flex;align-items:center;justify-content:center;padding:20px 16px;overflow:auto;background:var(--bg);color:var(--text);font-family:var(--font);box-sizing:border-box}' +
        '#rt-user-screen .rtu-card{width:100%;max-width:440px;margin:auto;padding:28px 20px;background:var(--bg-card);border:1px solid var(--border);border-radius:var(--radius-lg);box-shadow:var(--shadow);text-align:center;box-sizing:border-box;overflow-wrap:anywhere}' +
        '#rt-user-screen h1{margin:0 0 12px;font-family:"Space Grotesk",var(--font);font-size:22px;line-height:1.3;color:var(--text)}' +
        '#rt-user-screen p{margin:0 0 24px;font-size:15px;line-height:1.5;color:var(--text-2)}' +
        '#rt-user-screen .rtu-btn{display:flex;align-items:center;justify-content:center;width:100%;min-height:44px;padding:10px 16px;border-radius:var(--radius);font-family:var(--font);font-size:15px;font-weight:600;text-decoration:none;cursor:pointer;box-sizing:border-box}' +
        '#rt-user-screen .rtu-open{background:var(--primary);color:var(--on-primary);border:1px solid var(--primary);margin-bottom:12px}' +
        '#rt-user-screen .rtu-out{background:var(--bg-card);color:var(--text);border:1px solid var(--border-2)}' +
        '#rt-user-screen .rtu-btn:focus-visible{outline:2px solid var(--primary);outline-offset:2px}' +
        '#rt-user-screen .rtu-btn:disabled{opacity:.6;cursor:default}' +
        '#rt-user-screen .rtu-err{margin:12px 0 0;color:var(--text);font-size:14px}' +
        '#rt-user-screen .rtu-err:empty{display:none}' +
        '@media(min-width:768px){#rt-user-screen .rtu-card{padding:36px}}';
      document.head.appendChild(st);
    }
    var old = document.getElementById('rt-user-screen');
    if (old) old.remove();
    var wrap = el('div');
    wrap.id = 'rt-user-screen';
    wrap.setAttribute('role', 'main');
    wrap.setAttribute('lang', lang() === 'en' ? 'en' : 'ms');
    var card = el('div', 'rtu-card');
    var title = el('h1', '', t('rt_user_title'));
    card.appendChild(title);
    card.appendChild(el('p', '', t('rt_user_body')));
    var open = el('a', 'rtu-btn rtu-open', t('rt_user_open'));
    open.href = URL_RT;
    card.appendChild(open);
    var out = el('button', 'rtu-btn rtu-out', t('rt_user_signout'));
    out.type = 'button';
    var err = el('p', 'rtu-err');
    err.setAttribute('role', 'alert');
    out.addEventListener('click', function () { signOut(out, err); });
    card.appendChild(out);
    card.appendChild(err);
    wrap.appendChild(card);
    var auth = document.getElementById('auth-page');
    if (auth) auth.style.display = 'none';
    var shellEl = document.getElementById('shell');
    if (shellEl) shellEl.classList.remove('active');
    var ob = document.getElementById('onboarding-page');
    if (ob) ob.classList.remove('active');
    try { if (typeof _hideIntroAll === 'function') _hideIntroAll(); } catch (e) {}
    document.body.appendChild(wrap);
  }
  // Call only after confirming the user has no M-Core tenant. Returns true when handled.
  async function gate(user) {
    if (!(await isRT(user))) {
      if (activeId) clear();
      return false;
    }
    try {
      var gs = await sb.auth.getSession();
      var cur = gs && gs.data && gs.data.session && gs.data.session.user;
      if (!cur || !same(cur.id, user.id)) return true; // signed out or switched meanwhile
    } catch (e) {}
    show(user.id);
    return true;
  }
  function reshown() {
    if (activeId == null) return false;
    var uid = typeof APP !== 'undefined' && APP && APP.user ? APP.user.id : null;
    if (!same(activeId, uid)) { clear(); return false; }
    if (!document.getElementById('rt-user-screen')) show(activeId);
    return true;
  }
  // Users already classified during this page session.
  var known = {};
  async function profileWithoutTenant(user) {
    try {
      var p = await sb.from('user_profiles').select('id,tenant_id,role').eq('id', user.id).maybeSingle();
      if (!p || p.error) return false;
      return !(p.data && (p.data.tenant_id || String(p.data.role || '').toLowerCase() === 'platform_admin'));
    } catch (e) { return false; }
  }
  async function finish(user) {
    if (!user || !user.id) return false;
    if (same(activeId, user.id)) { show(user.id); return true; }
    if (known[String(user.id)]) return false;
    if (!(await profileWithoutTenant(user))) return false;
    return gate(user);
  }
  async function registration(data, signedInExisting) {
    var u = data && data.user;
    if (!u || (!hasMeta(u) && !signedInExisting)) return false;
    if (!(await profileWithoutTenant(u))) return false;
    if (signedInExisting) return gate(u);
    return hasMeta(u);
  }
  async function checkedGate(user) {
    var handled = await gate(user);
    if (!handled && user && user.id) known[String(user.id)] = true;
    return handled;
  }

  window.MCoreRTUsers = {
    gate: checkedGate,
    show: show,
    clear: clear,
    blocked: reshown,
    finish: finish,
    markTenant: function (user) {
      if (user && user.id != null) known[String(user.id)] = true;
      if (activeId != null) clear();
    },
    registration: registration
  };
})();
