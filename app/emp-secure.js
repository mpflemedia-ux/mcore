/* emp-secure.js — staff salary / bank / IC privacy (v1, 2026-11-30)
 * Once the SQL "roles_security_privacy_2026-11-30" is run, the employees table no longer gives
 * salary/bank/IC columns to the API; HR/finance (and each staff for their OWN row) read them from the
 * view public.employees_secure instead. This shim routes every employees READ (GET/HEAD, incl.
 * `employees(...)` embeds inside other tables' selects) to that view. Writes stay on the table.
 * Before the SQL is run the view does not exist → one probe returns 404 → nothing is rewritten.
 * Must load BEFORE supabase-js createClient (supabase-js captures window.fetch at creation). */
(function () {
  'use strict';
  if (window.__empSecure || typeof window.fetch !== 'function') return;
  var orig = window.fetch.bind(window);
  var VIEW = 'employees_secure';
  var state = null;       // null = unknown, true = view live, false = not installed
  var probing = null;
  var EMBED = /(^|[,(])(?:([A-Za-z_][\w]*):)?employees((?:![A-Za-z_][\w]*)*)\(/g;

  function hdr(init, name) {
    var h = init && init.headers; if (!h) return null;
    if (typeof h.get === 'function') return h.get(name);
    if (Array.isArray(h)) { for (var i = 0; i < h.length; i++) if (String(h[i][0]).toLowerCase() === name) return h[i][1]; return null; }
    for (var k in h) if (k.toLowerCase() === name) return h[k];
    return null;
  }
  function probe(base, init) {
    if (state !== null) return Promise.resolve(state);
    if (probing) return probing;
    var headers = {};
    var a = hdr(init, 'apikey'), b = hdr(init, 'authorization');
    if (a) headers.apikey = a; if (b) headers.Authorization = b;
    probing = orig(base + VIEW + '?select=id&limit=1', { method: 'GET', headers: headers }).then(function (r) {
      if (r.ok) state = true; else if (r.status === 404) state = false; // 401/403/5xx → unknown, ask again later
      probing = null; return state === true;
    }, function () { probing = null; return false; });
    return probing;
  }
  function plan(url, method) {
    if (method !== 'GET' && method !== 'HEAD') return null;
    var u; try { u = new URL(url, location.href); } catch (e) { return null; }
    var i = u.pathname.indexOf('/rest/v1/'); if (i < 0) return null;
    var base = u.origin + u.pathname.slice(0, i + 9);
    var tbl = u.pathname.slice(i + 9), changed = false;
    if (tbl === 'employees') { u.pathname = u.pathname.slice(0, i + 9) + VIEW; changed = true; }
    var sel = u.searchParams.get('select');
    if (sel && sel.indexOf('employees') >= 0) {
      var ns = sel.replace(EMBED, function (m, pre, alias, hints) { return pre + (alias || 'employees') + ':' + VIEW + (hints || '') + '('; });
      if (ns !== sel) { u.searchParams.set('select', ns); changed = true; }
    }
    return changed ? { base: base, url: u.toString(), table: tbl === 'employees' } : null;
  }
  function patched(input, init) {
    try {
      if (state === false || typeof input !== 'string' && !(input instanceof URL)) return orig(input, init);
      var method = String((init && init.method) || 'GET').toUpperCase();
      var p = plan(String(input), method);
      if (!p) return orig(input, init);
      return probe(p.base, init).then(function (live) {
        if (!live) return orig(input, init);
        return orig(p.url, init).then(function (r) {
          if (r.status === 404 && p.table) { state = false; return orig(input, init); }
          if (r.status === 400 || r.status === 404) {   // e.g. relationship not found via view → original request
            return r.clone().json().then(function (j) {
              return (j && /^PGRST2/.test(String(j.code || ''))) ? orig(input, init) : r;
            }, function () { return r; });
          }
          return r;
        });
      });
    } catch (e) { return orig(input, init); }
  }
  window.fetch = patched;
  window.__empSecure = { status: function () { return state; }, reset: function () { state = null; } };
})();
