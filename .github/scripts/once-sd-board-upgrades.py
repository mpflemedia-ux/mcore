import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
for old, new in [("src=\"./sd-data.js?v=7\"", "src=\"./sd-data.js?v=8\""), ("src=\"./sd-board.js?v=2\"", "src=\"./sd-board.js?v=3\"")]:
    if s.count(old) != 1:
        raise SystemExit('unexpected count for ' + old)
    s = s.replace(old, new)
p.write_text(s, encoding='utf-8')
