// pr-guard headless smoke. Serves the repo root statically, opens app pages in Chromium at 390 and 1280,
// fails on any uncaught page error and checks the critical symbols on index.html (login screen, no credentials).
// Usage: node .github/guard/smoke.js [baseUrl]   (default http://127.0.0.1:8080)
// Public logs: page names, viewport, symbol names and error messages (first 160 chars) only.
'use strict';
const { chromium } = require('playwright');
const { readSymbols } = require('./check.js');
const BASE = (process.argv[2] || 'http://127.0.0.1:8080').replace(/\/$/, '');
const PAGES = ['app/index.html', 'app/public.html', 'app/public-pv.html', 'app/public-sd.html'];
const WIDTHS = [390, 1280];
(async () => {
  const browser = await chromium.launch(); let failed = 0;
  const syms = readSymbols().map(s => s.name);
  for (const pg of PAGES) for (const w of WIDTHS) {
    const ctx = await browser.newContext({ viewport: { width: w, height: 860 }, serviceWorkers: 'block' });
    const page = await ctx.newPage(); const errs = [];
    page.on('pageerror', e => errs.push(String(e && e.message || e).split('\n')[0].slice(0, 160)));
    let loadErr = '';
    const res = await page.goto(`${BASE}/${pg}`, { waitUntil: 'load', timeout: 60000 }).catch(e => { loadErr = String(e.message || e).split('\n')[0].slice(0, 160); return null; });
    if (res && !res.ok()) loadErr = 'HTTP ' + res.status();
    await page.waitForTimeout(pg.endsWith('index.html') ? 6000 : 3000);
    let missing = [];
    if (!loadErr && pg.endsWith('index.html')) {
      missing = await page.evaluate((list) => list.filter(n => {
        try { return (0, eval)('typeof ' + n) !== 'function'; } catch (e) { return true; }
      }), syms);
    }
    const tag = `${pg} @${w}`;
    if (loadErr) { failed++; console.log(`::error title=Smoke load::${tag}: ${loadErr}`); }
    errs.forEach(e => { failed++; console.log(`::error title=Smoke page error::${tag}: ${e}`); });
    missing.forEach(n => { failed++; console.log(`::error title=Smoke symbol::${tag}: ${n} is not a function after load`); });
    console.log(`smoke: ${tag} — ${loadErr ? 'load failed' : 'loaded'}, ${errs.length} page error(s)` + (pg.endsWith('index.html') ? `, ${syms.length - missing.length}/${syms.length} symbols` : ''));
    await ctx.close();
  }
  await browser.close();
  process.exit(failed ? 1 : 0);
})().catch(e => { console.log('::error title=Smoke::' + String(e.message || e).slice(0, 160)); process.exit(1); });
