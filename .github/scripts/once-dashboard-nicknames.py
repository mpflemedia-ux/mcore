import sys
from pathlib import Path
p = Path(sys.argv[1])
data = p.read_bytes()
changes = [['<td title="${_aiEscapeHtml(e.name||\'\')}" style="font-size:12px;color:var(--db-text2);white-space:nowrap;padding-right:10px;position:sticky;left:0;background:var(--db-card);max-width:170px;overflow:hidden;text-overflow:ellipsis">', '<td data-nick-employee="${_aiEscapeHtml(e.id)}" title="${_aiEscapeHtml(e.name||\'\')}" style="font-size:12px;color:var(--db-text2);white-space:nowrap;padding-right:10px;position:sticky;left:0;background:var(--db-card);max-width:170px;overflow:hidden;text-overflow:ellipsis">'], ['<div style="font-weight:600;font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${_aiEscapeHtml(name)}</div>', '<div data-nick-employee="${_aiEscapeHtml(a.employee_id)}" style="font-weight:600;font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${_aiEscapeHtml(name)}</div>'], ['<td>${_aiEscapeHtml(a.employees?.name||\'-\')}</td>\n    <td><span style="color:${statusColor(a.status)};font-weight:600">', '<td data-nick-employee="${_aiEscapeHtml(a.employee_id)}">${_aiEscapeHtml(a.employees?.name||\'-\')}</td>\n    <td><span style="color:${statusColor(a.status)};font-weight:600">'], ['src="./employee-nickname.js?v=4"', 'src="./employee-nickname.js?v=5"']]
for a, b in changes:
    a, b = a.encode('utf-8'), b.encode('utf-8')
    if data.count(a) != 1:
        raise SystemExit('unexpected index.html match count: ' + a.decode('utf-8'))
    data = data.replace(a, b)
p.write_bytes(data)
