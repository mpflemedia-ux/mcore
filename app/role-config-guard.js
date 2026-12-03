/* Role-config guard (fixes NurBella "Access Denied" 3 Dec 2026).
 *
 * Root cause: in Platform-Admin support mode (pa-core.js / support-tenant.js) only
 * APP.tenant.{id,code,name,plan} are swapped. APP.tenant.config and
 * APP.tenantConfig.roles stay those of the admin's HOME tenant. Settings →
 * Role Permissions then loads that stale map and _rpSave() writes it over the
 * CLIENT tenant's config.roles (merge_tenant_config replaces the whole `roles` key).
 * canAccess() treats any role missing from a non-empty roles map as "no modules",
 * so every custom role (e.g. "operator + helper", "live host") gets Access Denied.
 *
 * 1) Reload tenants.config for the active tenant whenever APP.tenant.id changes.
 * 2) Before _rpSave(): fetch the server's current roles for APP.tenant.id and keep
 *    any role the editor does not have (unless it was removed in this editing
 *    session). If the server read fails the save is aborted (never blind-overwrite).
 */
(function () {
  var loadedFor = null;
  var removed = {};
  function lc(k) { return String(k).toLowerCase(); }
  function norm(r) { var o = {}; Object.keys(r || {}).forEach(function (k) { o[lc(k)] = r[k]; }); return o; }
  function tid() {
    try { var t = window.APP && APP.tenant && APP.tenant.id; return (t && t !== 'null' && t !== 'undefined') ? String(t) : null; } catch (e) { return null; }
  }
  function bm() { try { return APP.language === 'bm'; } catch (e) { return false; } }

  async function fetchCfg(id) {
    var q = await sb.from('tenants').select('config').eq('id', id).maybeSingle();
    if (q.error) throw q.error;
    var cfg = q.data && q.data.config;
    if (typeof cfg === 'string') { try { cfg = JSON.parse(cfg); } catch (e) { cfg = {}; } }
    return cfg || {};
  }

  async function reloadFor(id) {
    try {
      var cfg = await fetchCfg(id);
      if (tid() !== id) return; /* tenant switched again while fetching */
      APP.tenant.config = cfg;
      APP.tenantConfig = APP.tenantConfig || {};
      APP.tenantConfig.roles = norm(cfg.roles);
      loadedFor = id;
      try { if (typeof buildSidebar === 'function') buildSidebar(); } catch (e) {}
    } catch (e) { console.warn('role-config-guard: reload failed', e); }
  }

  function watch() {
    var id = tid();
    if (!id) return;
    if (loadedFor === null) { loadedFor = id; return; } /* first value = normal login load */
    if (id !== loadedFor) { loadedFor = '__pending__'; reloadFor(id).then(function () { if (loadedFor === '__pending__') loadedFor = id; }); }
  }

  function wrap() {
    var rm = window._rpRemoveRole;
    if (typeof rm === 'function' && !rm._rcg) {
      var w = function (role) { removed[lc(role)] = true; return rm.apply(this, arguments); };
      w._rcg = true; window._rpRemoveRole = w;
    }
    var sv = window._rpSave;
    if (typeof sv === 'function' && !sv._rcg) {
      var s = async function () {
        var id = tid();
        var msg = document.getElementById('rp-save-msg');
        if (!id) return;
        var cfg;
        try { cfg = await fetchCfg(id); }
        catch (e) {
          if (msg) { msg.style.color = 'var(--danger)'; msg.textContent = (bm() ? 'Tidak dapat semak peranan semasa; simpan dibatalkan. ' : 'Could not read current roles; save cancelled. ') + (e && e.message || ''); }
          return;
        }
        var server = norm(cfg.roles);
        var st = window._rolePermsState || (window._rolePermsState = {});
        var have = {}; Object.keys(st).forEach(function (k) { have[lc(k)] = 1; });
        Object.keys(server).forEach(function (k) {
          if (!have[k] && !removed[k] && Array.isArray(server[k])) st[k] = server[k].slice();
        });
        removed = {};
        return sv.apply(this, arguments);
      };
      s._rcg = true; window._rpSave = s;
    }
  }

  window._rcg = { reloadFor: reloadFor, watch: watch, wrap: wrap };
  setInterval(function () { try { watch(); wrap(); } catch (e) {} }, 1500);
  try { wrap(); } catch (e) {}
})();
