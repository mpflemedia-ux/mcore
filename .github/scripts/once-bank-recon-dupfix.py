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

# 1a. fingerprint occurrence suffix helper
rep("""function _brFingerprint(date, amount, desc) {
  return [date, Number(amount).toFixed(2), _brNorm(desc).slice(0,40)].join('|')
}
""",
"""function _brFingerprint(date, amount, desc) {
  return [date, Number(amount).toFixed(2), _brNorm(desc).slice(0,40)].join('|')
}
// Occurrence-aware fingerprint: the 1st line with a given base fingerprint
// keeps the original format (so rows stored before this change still
// dedupe), the 2nd, 3rd... identical line in the same import gets
// "|#2", "|#3"... appended. occ is a Map base -> count seen so far in
// THIS file, counted in file order, so re-importing the same statement
// produces the same fingerprints and still creates no duplicates.
function _brFingerprintOcc(base, occ) {
  const n = (occ.get(base) || 0) + 1
  occ.set(base, n)
  return n === 1 ? base : base + '|#' + n
}
""")

# 1b. CSV parser: quote-aware split + occurrence fingerprints
rep("""  const firstCols = lines[0].split(/,|\\t/).map(x => x.trim())
""", """  const firstCols = _recoSplitCsvLine(lines[0])
""")
rep("""  const existingFp = new Set((_recoTxns||[]).map(t => t.fingerprint).filter(Boolean))
  dataLines.forEach(line => {
    const cols = line.split(/,|\\t/).map(x => x.trim())
""", """  const existingFp = new Set((_recoTxns||[]).map(t => t.fingerprint).filter(Boolean))
  const occFp = new Map()
  dataLines.forEach(line => {
    const cols = _recoSplitCsvLine(line)
""")
rep("""    const fp = _brFingerprint(date, amount, description)
    if (existingFp.has(fp)) return
""", """    const fp = _brFingerprintOcc(_brFingerprint(date, amount, description), occFp)
    if (existingFp.has(fp)) return
""")
rep("""function _recoParseCsvText(text) {
""", """// Quote-aware split on comma/tab: a quoted description such as
// "ABC, SDN BHD" stays ONE column (the old naive split broke it into two,
// shifting the amount column and flipping the sign). "" inside quotes is
// a literal quote. Lines without quotes split exactly as before.
function _recoSplitCsvLine(line) {
  const s = String(line == null ? '' : line)
  if (s.indexOf('"') === -1) return s.split(/,|\\t/).map(x => x.trim())
  const cols = []
  let cur = '', inQ = false
  for (let i = 0; i < s.length; i++) {
    const c = s[i]
    if (inQ) {
      if (c === '"') {
        if (s[i+1] === '"') { cur += '"'; i++ } else inQ = false
      } else cur += c
    } else if (c === '"' && cur.trim() === '') {
      inQ = true
    } else if (c === ',' || c === '\\t') {
      cols.push(cur.trim()); cur = ''
    } else cur += c
  }
  cols.push(cur.trim())
  return cols
}

function _recoParseCsvText(text) {
""")

# 2. Maybank amounts under RM1 without leading zero
rep("""  const amtRe = /([\\d,]+\\.\\d{2})([+-])/
""", """  const amtRe = /(\\d[\\d,]*\\.\\d{2}|\\.\\d{2})([+-])/
""")

# 1c. Maybank text parser dedupe: include the description (with its
# reference lines) so genuine repeats that return to the same balance
# (payment + reversal cycles) are kept, while a literally repeated
# extraction line (same details) is still dropped.
rep("""    const fp = `${t.date}|${t.type}|${t.amount}|${t._balance}`
""", """    const fp = `${t.date}|${t.type}|${t.amount}|${t._balance}|${String(t.desc||'').replace(/\\s+/g,' ').trim().toUpperCase()}`
""")

# 3. reversal-aware footer tally (Maybank fast path)
rep("""          _recoRenderPdfTally(isBm, sumDebit, sumCredit, footer?.totalOut ?? null, footer?.totalIn ?? null, false, scanId)
          const stmtMeta = _recoStatementMeta(bank, textLines, fastRows)
""", """          const ft = bank === 'MAYBANK'
            ? _recoMaybankFooterForTally(fastRows, footer, sumDebit, sumCredit)
            : { totalOut: footer?.totalOut ?? null, totalIn: footer?.totalIn ?? null }
          _recoRenderPdfTally(isBm, sumDebit, sumCredit, ft.totalOut, ft.totalIn, false, scanId)
          const stmtMeta = _recoStatementMeta(bank, textLines, fastRows)
""")
rep("""// Ryt Bank (YTL Digital Bank Berhad) statement parser. Layout confirmed
""", """// Maybank leaves "TRANSFER FR A/C REV" reversals (and the payments they
// reverse) out of the printed TOTAL CREDIT / TOTAL DEBIT footer, e.g. Sep
// 2025: RM2,573.10 on both sides. When the parsed sums do NOT match the
// footer directly, but DO match once the reversal rows are added back to
// both printed totals, compare against footer + reversals. Otherwise the
// printed footer is used unchanged, so a real mismatch is still flagged.
function _recoMaybankFooterForTally(rows, footer, sumDebit, sumCredit) {
  const out = { totalOut: footer?.totalOut ?? null, totalIn: footer?.totalIn ?? null }
  if (out.totalOut == null || out.totalIn == null) return out
  let rev = 0
  ;(rows || []).forEach(r => {
    if (/^TRANSFER FR A\\/C REV\\b/i.test(String(r.description || '').trim())) {
      rev += Math.abs(Number(r.credit != null ? r.credit : r.debit) || 0)
    }
  })
  rev = Math.round(rev * 100) / 100
  if (!(rev > 0)) return out
  const TOL = RECO_PDF_TALLY_TOLERANCE
  const direct = Math.abs(sumDebit - out.totalOut) <= TOL && Math.abs(sumCredit - out.totalIn) <= TOL
  const adjusted = Math.abs(sumDebit - (out.totalOut + rev)) <= TOL && Math.abs(sumCredit - (out.totalIn + rev)) <= TOL
  if (!direct && adjusted) {
    out.totalOut = Math.round((out.totalOut + rev) * 100) / 100
    out.totalIn = Math.round((out.totalIn + rev) * 100) / 100
  }
  return out
}

// Ryt Bank (YTL Digital Bank Berhad) statement parser. Layout confirmed
""")
p.write_text(s, encoding='utf-8')
print('patched')
