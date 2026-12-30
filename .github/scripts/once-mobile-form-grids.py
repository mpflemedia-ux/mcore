import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
old = """  #main div:has(> .form-group > #lv-start) > .form-group > :is(.form-input,.form-select){min-width:0;max-width:100%}
"""
selectors = [
 "#main div:has(> .form-group > input[type=date]#att-date)",
 "#main div:has(> #os-from)",
 "#main div:has(> div > #os-depart)",
 "#main div:has(> .form-group > #bf-bill-date)",
 "#main div:has(> .form-group > #sd-s)",
 "#main div:has(> .form-group > #fa-purchase-date)",
 "#main div:has(> .form-group > #jf-date)",
 "#main div:has(> .form-group > #ef-date)",
 "#main div:has(> .form-group > #inv-recur-next)",
 "#main #pce-drafts div:has(> .form-group > .pcd-date)",
 "#main #stg-company div:has(> .form-group > :is(#cp-name,#cp-address1,#cp-email,#cp-bank-name,#cp-sst-gst,#cp-currency))",
"#main #stg-company #hrp-statno .hrp-grid",
 "#pub-apply-root div:has(> .form-group > #pub-dob)",
]
g = ":is(\n      " + ",\n      ".join(selectors) + "\n    )"
block = """  /* Mobile forms whose date, time or select fields overflow or squeeze neighbouring fields */
  GRID{grid-template-columns:minmax(0,1fr)!important}
  G > :is(div,input,select,textarea){min-width:0!important;max-width:100%}
  G :is(.form-input,.form-select){min-width:0!important;max-width:100%}
  #main #ef-receipt-input{max-width:100%}
"""
lines=block.splitlines(True)
out=[]
for line in lines:
 if line.startswith("  G "):
   line="  "+g+" "+line[4:]
 else:
   line=line.replace("GRID",g)
 out.append(line)
block=''.join(out)
if s.count(old)!=1:
 raise SystemExit('unexpected mobile form CSS count')
p.write_text(s.replace(old,old+block),encoding='utf-8')
