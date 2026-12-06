// Logged-in UI visual test (run by .github/workflows/ui-visual-test.yml).
// Password is read from stdin only (never stored or printed); the login page is captured BEFORE typing and the field stays masked.
// Output (PNGs + metrics JSON with counts only) is encrypted by the workflow before upload.
const { chromium } = require('playwright');
const fs = require('fs');
const OUT = process.argv[2]; const TAG = process.argv[3] || 'x';
const SCREENS = (process.argv[4] || 'dashboard').split(',');
const VPS = (process.argv[5] || '375x812,390x844,768x1024,1366x768,1440x900').split(',').map(v => v.split('x').map(Number));
const MODES = (process.argv[6] || 'light-en,dark-bm,light-bm,dark-en').split(',');
const ROUTES = {
  dashboard: ['dashboard', {}], crm: ['crm', {}], invoices: ['sales', {}], quotations: ['sales', { view: 'quo' }], invform: ['sales', { view: 'inv-form' }],
  pos: ['pos', {}], payroll: ['hr', { view: 'payroll-run' }], sd: ['hr', { view: 'salary-disbursement' }], settings: ['settings', {}],
};
// Optional follow-up views per screen: [name, function run in the page that returns true when it opened something].
const EXTRA = {
  invoices: [['detail', () => { const r = document.querySelector('#main tbody tr[onclick], #main .dk-card[onclick], #main tbody tr'); if (!r) return false; r.click(); return true; }]],
  crm: [['detail', () => { const r = document.querySelector('#main tbody tr[onclick], #main .dk-card[onclick], #main tbody tr'); if (!r) return false; r.click(); return true; }]],
};
const pw = fs.readFileSync(0, 'utf8').replace(/\n$/, '');
fs.mkdirSync(OUT, { recursive: true });
const metrics = (page) => page.evaluate(() => {
  const de = document.documentElement, W = innerWidth;
  const vis = e => { const r = e.getBoundingClientRect(), c = getComputedStyle(e); return r.width > 0 && r.height > 0 && c.visibility !== 'hidden' && c.display !== 'none' && r.bottom > 0 && r.top < innerHeight * 3; };
  const main = document.getElementById('main') || document.body;
  const ctrls = [...document.querySelectorAll('#main button,#main .btn,#main input,#main select,#header button,#header .header-btn')].filter(vis);
  const small = W <= 768 ? ctrls.filter(e => e.getBoundingClientRect().height < 43.5 && !['checkbox','radio','range'].includes(e.type)) : [];
  const inputs = W <= 768 ? [...document.querySelectorAll('#main input,#main select,#main textarea')].filter(vis).filter(e => !['checkbox','radio','range','hidden'].includes(e.type) && parseFloat(getComputedStyle(e).fontSize) < 16) : [];
  const wrapBtns = [...document.querySelectorAll('#main .btn')].filter(vis).filter(e => { const lh = parseFloat(getComputedStyle(e).lineHeight) || 20; return e.scrollHeight > 2.2 * lh && e.getBoundingClientRect().height > 60; });
  const over = [...main.querySelectorAll('*')].filter(vis).filter(e => e.getBoundingClientRect().right > W + 1 && !e.closest('[style*="overflow-x:auto"],[style*="overflow-x: auto"],.tbl-wrap,.table-wrap,.dk-src,[class*="scroll"]')).length;
  return { hscroll: de.scrollWidth > W + 1 || main.scrollWidth > main.clientWidth + 1, small: small.length, smallEx: small.slice(0,3).map(e => (e.tagName + '.' + String(e.className).split(' ')[0] + ' ' + (e.textContent||'').trim().slice(0,15) + ' ' + Math.round(e.getBoundingClientRect().height))), inputs: inputs.length, wrap: wrapBtns.length, over };
});
(async () => {
  const b = await chromium.launch();
  const res = {};
  for (const mode of MODES) {
    const [th, lg] = mode.split('-');
    for (const [w, h] of VPS) {
      const ctx = await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
      await ctx.addInitScript(([th, lg]) => { try { localStorage.setItem('nexerp_theme', th); localStorage.setItem('nexerp_lang', lg); } catch (e) {} }, [th, lg]);
      const p = await ctx.newPage();
      await p.goto('https://mpflemedia.my/app/?v=' + Date.now(), { waitUntil: 'networkidle', timeout: 60000 }).catch(() => {});
      await p.evaluate(() => { const s = document.getElementById('intro-skip'); if (s) s.click(); const i = document.getElementById('intro-screen'); if (i) i.classList.add('hidden'); });
      await p.waitForTimeout(1200);
      const lk = `login_${w}x${h}_${th}_${lg}`;
      await p.screenshot({ path: `${OUT}/${TAG}_${lk}.png` });
      res[lk] = await metrics(p).catch(e => ({ err: String(e).slice(0, 80) }));
      await p.fill('#login-email', process.env.DEMO_EMAIL || 'demo.owner@mpflemedia.my');
      await p.fill('#login-password', pw);
      await p.evaluate(() => { const e = document.getElementById('login-password'); if (e) e.type = 'password'; });
      await Promise.all([p.waitForFunction(() => window.APP && APP.tenant && APP.tenant.id, null, { timeout: 45000 }).catch(() => {}), p.press('#login-password', 'Enter')]);
      await p.waitForTimeout(4000);
      await p.evaluate(([th, lg]) => { try { if (APP.theme !== th && typeof applyTheme === 'function') applyTheme(th); if (APP.language !== lg && typeof toggleLang === 'function') toggleLang(); } catch (e) {} }, [th, lg]);
      for (const sc of SCREENS) {
        const r = ROUTES[sc]; if (!r) continue;
        await p.evaluate(([pg, pr]) => { try { const m = document.getElementById('mcore-boot'); if (m) m.classList.remove('active'); openPage(pg, pr); } catch (e) {} }, r);
        await p.waitForTimeout(3500);
        const k = `${sc}_${w}x${h}_${th}_${lg}`;
        await p.screenshot({ path: `${OUT}/${TAG}_${k}.png` });
        res[k] = await metrics(p).catch(e => ({ err: String(e).slice(0, 80) }));
        if (sc === 'pos') {
          // Adds items to the in-memory cart only (no checkout, no data written).
          await p.evaluate(() => { const a = document.querySelectorAll('#main .pos-prod'); if (a[0]) a[0].click(); if (a[1]) a[1].click(); });
          await p.waitForTimeout(800);
          await p.screenshot({ path: `${OUT}/${TAG}_${k}_cart.png` });
          res[k + '_cart'] = await metrics(p).catch(e => ({ err: String(e).slice(0, 80) }));
          const opened = await p.evaluate(() => { const s = document.querySelector('.pmb-sum'); if (s && getComputedStyle(s).display !== 'none' && s.offsetParent) { s.click(); return true; } return false; });
          if (opened) { await p.waitForTimeout(600); await p.screenshot({ path: `${OUT}/${TAG}_${k}_sheet.png` }); await p.keyboard.press('Escape'); }
          await p.evaluate(() => { try { _posCart = []; _posRenderCart(); } catch (e) {} });
        }
        if (EXTRA[sc]) { for (const [nm, fn] of EXTRA[sc]) { const ok = await p.evaluate(fn).catch(() => false); if (ok) { await p.waitForTimeout(2500); await p.screenshot({ path: `${OUT}/${TAG}_${k}_${nm}.png` }); res[k + '_' + nm] = await metrics(p).catch(e => ({ err: String(e).slice(0, 80) })); } } }
      }
      await ctx.close();
    }
  }
  fs.writeFileSync(`${OUT}/${TAG}.json`, JSON.stringify(res, null, 1));
  await b.close();
})();
