import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
old = """  /* UI-11: single-column forms */
  .form-row{grid-template-columns:1fr}
"""
new = """  /* UI-11: single-column forms */
  .form-row{grid-template-columns:1fr}
  /* Apply Leave uses an inline two-column grid; native date fields otherwise expand its columns */
  #main div:has(> .form-group > #lv-start){grid-template-columns:minmax(0,1fr)!important}
  #main div:has(> .form-group > #lv-start) > .form-group{min-width:0;max-width:100%}
  #main div:has(> .form-group > #lv-start) > .form-group > :is(.form-input,.form-select){min-width:0;max-width:100%}
"""
if s.count(old) != 1:
    raise SystemExit('unexpected mobile form CSS count')
p.write_text(s.replace(old, new), encoding='utf-8')
