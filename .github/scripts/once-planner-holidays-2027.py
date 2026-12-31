import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')
old = """/** One-shot seed Malaysia public holidays into this tenant planner (RPC; no-op if already seeded). */
async function _plannerEnsureMyHolidays() {
  try {
    if (!APP.tenant?.id || !_planAllowsPlanner()) return
    const key = 'mcore_my_ph_2026_' + APP.tenant.id
    if (localStorage.getItem(key) === '1') return
    const { error } = await sb.rpc('seed_malaysia_public_holidays_2026', { p_tenant_id: APP.tenant.id })
    if (!error) localStorage.setItem(key, '1')
    else console.warn('holiday seed', error.message || error)
  } catch (e) { console.warn('holiday seed', e) }
}"""
new = """/** Seed Malaysia public holidays into this tenant planner from public_holidays (all current/future years; checks once per day). */
async function _plannerEnsureMyHolidays() {
  try {
    if (!APP.tenant?.id || !_planAllowsPlanner()) return
    const key = 'mcore_my_ph_sync_' + APP.tenant.id
    const today = new Date(Date.now() + 8 * 3600000).toISOString().slice(0, 10)
    if (localStorage.getItem(key) === today) return
    const { error } = await sb.rpc('seed_malaysia_public_holidays_2026', { p_tenant_id: APP.tenant.id })
    if (!error) localStorage.setItem(key, today)
    else console.warn('holiday seed', error.message || error)
  } catch (e) { console.warn('holiday seed', e) }
}"""
for a, b in [(old, new), ('src="./pj-ai-import.js?v=2"', 'src="./pj-ai-import.js?v=3"')]:
    if s.count(a) != 1:
        raise SystemExit('unexpected count for ' + a[:80])
    s = s.replace(a, b)
p.write_text(s, encoding='utf-8')
