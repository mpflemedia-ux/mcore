import sys
from pathlib import Path
p = Path(sys.argv[1])
data = p.read_bytes()
pins = {
    'pv-cards.js': 8,
    'payslip-cards.js': 6,
    'sd-signatures.js': 3,
    'pv-signatures.js': 8,
    'dk-cards.js': 6,
    'dk-sign.js': 3,
    'settings-roles-ui.js': 3,
}
for name, v in pins.items():
    a = f'src="./{name}?v={v}"'.encode()
    b = f'src="./{name}?v={v + 1}"'.encode()
    if data.count(a) != 1:
        raise SystemExit(f'unexpected script pin count: {name}')
    data = data.replace(a, b)
p.write_bytes(data)
