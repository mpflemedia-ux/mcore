import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
a = 'src="./sd-mobile-cards.js?v=4"'
b = 'src="./sd-mobile-cards.js?v=5"'
if s.count(a) != 1:
    raise SystemExit('unexpected script pin count')
p.write_text(s.replace(a, b), encoding='utf-8')
