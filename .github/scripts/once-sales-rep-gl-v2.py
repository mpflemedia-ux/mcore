import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
old = '<script src="./sales-rep-gl.js?v=1"></script>'
new = '<script src="./sales-rep-gl.js?v=2"></script>'
if s.count(old) != 1:
    raise SystemExit('unexpected sales-rep-gl script tag count')
p.write_text(s.replace(old, new), encoding='utf-8')
