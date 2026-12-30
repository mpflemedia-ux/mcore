import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
old = "  #main #ef-receipt-input{max-width:100%}\n"
new = old + """  /* Bank Reconciliation and applicant form uploads stay inside their cards on phones */
  #main :is(#reco-file-input,#reco-pdf-input,#app-scan-input){max-width:100%;min-width:0}
"""
if s.count(old) != 1:
    raise SystemExit('unexpected mobile upload CSS count')
p.write_text(s.replace(old, new), encoding='utf-8')
