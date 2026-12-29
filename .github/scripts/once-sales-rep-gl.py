import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
def rep(old, new, count=1):
    global s
    n = s.count(old)
    if n != count:
        raise SystemExit(f'expected {count} got {n}: {old[:80]!r}')
    s = s.replace(old, new)

rep("""    note:'Jualan diiktiraf = paid_amt invois Paid/Partial + jumlah POS selesai (tunai). Selaras Dashboard.',
    pos:'POS (selesai)'
""", """    note:'Jualan diiktiraf = paid_amt invois Paid/Partial + jumlah POS selesai (tunai) + hasil jurnal / bank (akaun hasil 4xxx, tidak termasuk jurnal invois/POS).',
    pos:'POS (selesai)', gl:'Hasil jurnal / bank'
""")
rep("""    note:'Recognised sales = paid_amt on Paid/Partial invoices + completed POS totals (cash). Aligned with Dashboard.',
    pos:'POS (completed)'
""", """    note:'Recognised sales = paid_amt on Paid/Partial invoices + completed POS totals (cash) + journal / bank revenue (4xxx revenue accounts, excluding invoice/POS journals).',
    pos:'POS (completed)', gl:'Journal / bank revenue'
""")
rep("""  if(!invRows.length && !posCount) {""", """  // GL leg — revenue posted straight to revenue accounts by journals (e.g. bank recon), see sales-rep-gl.js
  let glTotal = 0, glCount = 0
  try {
    if(typeof _salesRepGlRevenue === 'function') {
      const gl = await _salesRepGlRevenue(from, to)
      glTotal = Number(gl && gl.total || 0); glCount = Number(gl && gl.count || 0)
    }
  } catch(e) { console.warn('_salesRepLoad GL', e) }

  if(!invRows.length && !posCount && !glCount) {""")
rep("""  const recognised = invRecognised + posTotal
""", """  const recognised = invRecognised + posTotal + glTotal
""")
rep("""(${posCount})</span></div></div>
""", """(${posCount})</span></div></div>
    ${glCount ? `<div class="card" style="padding:20px"><div style="color:var(--text-3);font-size:12px">${t.gl}</div><div style="font-size:22px;font-weight:700">${formatRM(glTotal)} <span style="font-size:12px;color:var(--text-3)">(${glCount})</span></div></div>` : ''}
""")
rep("""<script src="./sd-reopen.js?v=1"></script>
""", """<script src="./sd-reopen.js?v=1"></script>
<script src="./sales-rep-gl.js?v=1"></script>
""")
rep("""  if(!_invCreditColP) _invCreditColP = sb.from('invoices').select('credit_total').limit(1).then(""", """  if(!_invCreditColP) _invCreditColP = sb.from('invoices').select('credit_total').eq('tenant_id',APP.tenant.id).limit(1).then(""")
p.write_text(s, encoding='utf-8')
