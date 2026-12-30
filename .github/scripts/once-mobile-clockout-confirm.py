import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
old = "  #main :is(#reco-file-input,#reco-pdf-input,#app-scan-input){max-width:100%;min-width:0}\n"
new = old + r"""  /* Attendance clock-out confirmation: date and time on one line, Confirm below */
  #main #att-aco-banner > div:has(> input[id^="att-aco-"]){flex-wrap:wrap;min-width:0;max-width:100%}
  #main #att-aco-banner > div > span{flex:0 0 auto;min-width:0!important;white-space:nowrap}
  #main #att-aco-banner > div > input[id^="att-aco-"]{flex:1 1 0;width:0!important;min-width:0!important;max-width:100%}
  #main #att-aco-banner > div > button{flex:0 0 100%;width:100%;min-width:0;max-width:100%;min-height:40px}
  /* Settings company document scans stay inside the card */
  #main #stg-company div:has(> div > #cp-scan-ssm-input){min-width:0!important;max-width:100%}
  #main #stg-company :is(#cp-scan-ssm-input,#cp-scan-bank-input){width:100%;max-width:100%;min-width:0}
  #main :is(#bf-cutoff-date,#rp-new-role,#bk-hold-mins,#bkd-g,#bkd-r){max-width:100%;min-width:0!important}
"""
if s.count(old) != 1:
    raise SystemExit('unexpected mobile CSS count')
p.write_text(s.replace(old, new), encoding='utf-8')
