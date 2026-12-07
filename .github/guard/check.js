// pr-guard static checks. Usage: node .github/guard/check.js <syntax|shrink|symbols>
// Public logs: prints file names, line counts and symbol names only — never file contents.
'use strict';
const fs = require('fs'), path = require('path'), cp = require('child_process'), os = require('os');
const ROOT = path.resolve(__dirname, '../..');
const sh = (cmd) => cp.execSync(cmd, { cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 28 });
let failed = 0;
const fail = (title, msg) => { failed++; console.log(`::error title=${title}::${msg}`); };

function syntax() {
  const app = path.join(ROOT, 'app');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'guard-'));
  let n = 0;
  const check = (file, label, mod) => {
    n++;
    const args = ['--check'].concat(mod ? ['--input-type=module'] : []);
    const r = cp.spawnSync(process.execPath, mod ? args : args.concat([file]), { input: mod ? fs.readFileSync(file) : undefined, encoding: 'utf8' });
    if (r.status !== 0) {
      const m = /:(\d+)\s*\n/.exec(r.stderr || '');
      const kind = ((r.stderr || '').match(/SyntaxError: [^\n]{0,80}/) || ['SyntaxError'])[0];
      fail('Syntax', `${label}${m ? ' line ' + m[1] : ''}: ${kind}`);
    }
  };
  fs.readdirSync(app).filter(f => f.endsWith('.js')).sort().forEach(f => check(path.join(app, f), 'app/' + f, false));
  fs.readdirSync(app).filter(f => f.endsWith('.html')).sort().forEach(f => {
    const html = fs.readFileSync(path.join(app, f), 'utf8');
    const re = /<script(\s[^>]*)?>([\s\S]*?)<\/script\s*>/gi; let m, i = 0;
    while ((m = re.exec(html))) {
      const attrs = m[1] || '';
      if (/\ssrc\s*=/i.test(attrs)) continue;
      const type = ((/\stype\s*=\s*["']?([^"'\s>]+)/i.exec(attrs) || [])[1] || '').toLowerCase();
      if (type && !/^(text\/javascript|application\/javascript|module)$/.test(type)) continue;
      if (!m[2].trim()) continue;
      i++;
      const startLine = html.slice(0, m.index).split('\n').length;
      // pad with newlines so error line numbers match the html file
      const tf = path.join(tmp, `${f}.${i}.js`);
      fs.writeFileSync(tf, '\n'.repeat(startLine - 1) + m[2]);
      check(tf, `app/${f} inline script #${i} (starts line ${startLine})`, type === 'module');
    }
  });
  console.log(`syntax: ${n} script(s) checked, ${failed} error(s)`);
}

function shrink() {
  const base = process.env.GUARD_BASE, head = process.env.GUARD_HEAD || 'HEAD';
  if (!base || /^0+$/.test(base)) { console.log('shrink: no base commit, skipped'); return; }
  const mb = sh(`git merge-base ${base} ${head}`).trim();
  const body = process.env.GUARD_BODY || '';
  const allowed = new Set((body.match(/allow-shrink:\s*\S+/gi) || []).map(s => s.replace(/allow-shrink:\s*/i, '').replace(/^\.?\//, '')));
  const rows = sh(`git diff --numstat ${mb} ${head} -- 'app/*.js' 'app/*.html'`).trim().split('\n').filter(Boolean);
  let n = 0;
  rows.forEach(r => {
    const [add, del, file] = r.split('\t');
    if (add === '-' || !/^app\/[^/]+\.(js|html)$/.test(file)) return;
    n++;
    let before = 0;
    try { before = sh(`git show ${mb}:${file}`).split('\n').length - 1; } catch (e) { return; } // new file
    let after = 0;
    try { after = sh(`git show ${head}:${file}`).split('\n').length - 1; } catch (e) { after = 0; }
    const removed = Number(del);
    if (before > 0 && removed > before * 0.3) {
      if (allowed.has(file) || allowed.has(path.basename(file))) console.log(`shrink: ${file} ${before} -> ${after} lines (${removed} removed) — allowed by allow-shrink`);
      else fail('Shrink guard', `${file}: ${before} -> ${after} lines (${removed} removed, > 30%). If intended, add "allow-shrink: ${file}" to the PR description.`);
    }
  });
  console.log(`shrink: ${n} changed app file(s) checked, ${failed} error(s)`);
}

function symbols() {
  const list = readSymbols();
  list.forEach(s => {
    const fp = path.join(ROOT, s.file);
    if (!fs.existsSync(fp)) return fail('Symbol guard', `${s.name}: ${s.file} is missing`);
    if (!fs.readFileSync(fp, 'utf8').includes(s.def)) fail('Symbol guard', `${s.name}: definition not found in ${s.file}`);
  });
  console.log(`symbols: ${list.length} critical symbol(s) checked, ${failed} error(s)`);
}
function readSymbols() {
  return fs.readFileSync(path.join(__dirname, 'symbols.txt'), 'utf8').split('\n')
    .map(l => l.trim()).filter(l => l && !l.startsWith('#'))
    .map(l => { const p = l.split(' | '); return { name: p[0].trim(), file: (p[1] || '').trim(), def: (p.slice(2).join(' | ') || '').trim() }; });
}
module.exports = { readSymbols };

if (require.main === module) {
  const cmd = process.argv[2];
  ({ syntax, shrink, symbols }[cmd] || (() => { console.log('usage: check.js syntax|shrink|symbols'); process.exit(2); }))();
  process.exit(failed ? 1 : 0);
}
