import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')

def rep(old, new):
    global s
    n = s.count(old)
    if n != 1:
        raise SystemExit('unexpected count %d for: %r' % (n, old[:120]))
    s = s.replace(old, new)

helpers = r"""// Prefer attendance with recorded clock times when legacy duplicates exist.
function _attClockScore(a) {
  return (a && a.clock_in ? 2 : 0) + (a && a.clock_out ? 1 : 0)
}
function _attPreferRow(prev, a, latest) {
  if(!prev) return a
  const n = _attClockScore(a), o = _attClockScore(prev)
  if(n !== o) return n > o ? a : prev
  if(latest) {
    const tNew = String(a.created_at || a.clock_in || '')
    const tOld = String(prev.created_at || prev.clock_in || '')
    if(tNew >= tOld) return a
  }
  return prev
}
function _attDailyRows(rows) {
  const out = [], index = new Map()
  for(const a of (rows || [])) {
    if(!a || !a.employee_id || !a.date) { out.push(a); continue }
    const k = String(a.tenant_id || APP.tenant.id) + '|' + String(a.employee_id) + '|' + String(a.date)
    if(!index.has(k)) { index.set(k, out.length); out.push(a); continue }
    const i = index.get(k)
    out[i] = _attPreferRow(out[i], a)
  }
  return out
}

async function _dbLoadPeople() {"""
rep("async function _dbLoadPeople() {", helpers)

rep(r"""      const prev = byEmp[k]
      if(!prev) { byEmp[k] = a; return }
      const tNew = String(a.created_at || a.clock_in || '')
      const tOld = String(prev.created_at || prev.clock_in || '')
      if(tNew >= tOld) byEmp[k] = a""",
r"""      byEmp[k] = _attPreferRow(byEmp[k], a, true)""")

rep(r"""    const byEmp = {}
    ;(att||[]).forEach(a => {
      if(!byEmp[a.employee_id]) byEmp[a.employee_id] = {}""",
r"""    const byEmp = {}
    _attDailyRows(att||[]).forEach(a => {
      if(!byEmp[a.employee_id]) byEmp[a.employee_id] = {}""")

rep("let rows = (_attendanceRecords || []).slice()\n  if(f.status", "let rows = _attDailyRows(_attendanceRecords || [])\n  if(f.status")

rep("""async function _attendanceSave() {
  const isBm = APP.language==='bm'
  try {
  const id = document.getElementById('att-edit-id').value""",
"""let _attSavePending = null
function _attendanceSave() {
  // Ignore repeated taps while a save is already in progress.
  if(_attSavePending) return _attSavePending
  const run = () => _attendanceSaveOnce()
  _attSavePending = (async () => {
    try {
      if(navigator.locks && navigator.locks.request) {
        return await navigator.locks.request('mcore-attendance-save-' + String(APP.tenant?.id || ''), run)
      }
      return await run()
    } finally {
      _attSavePending = null
    }
  })()
  return _attSavePending
}
async function _attendanceSaveOnce() {
  const isBm = APP.language==='bm'
  try {
  let id = document.getElementById('att-edit-id').value
  const isEdit = !!id""")

start_marker = "  // Same employee+date → update (avoid silent unique failure / \"not reflecting\")\n"
end_marker = "  let error\n  if(id) {\n    ({error} = await sb.from('attendance').update(payload)"
assert s.count(start_marker)==1 and s.count(end_marker)==1
a=s.index(start_marker); b=s.index(end_marker)
assert a<b

new = r"""  // Same tenant+employee+date → update the existing attendance. If lookup fails, do not insert.
  let oldRow = null
  {
    const { data: existingRows, error: lookupError } = await sb.from('attendance').select('*')
      .eq('tenant_id', APP.tenant.id).eq('employee_id', employeeId).eq('date', date)
      .is('deleted_at', null)
    if(lookupError) { showToast(_errMsg(lookupError), 'error'); return }
    let target = null
    for(const row of (existingRows || [])) target = _attPreferRow(target, row)
    if(isEdit) {
      const edited = (existingRows || []).find(row => String(row.id) === String(id))
      if(edited) {
        oldRow = target
      } else {
        const {data: previous, error: previousError} = await sb.from('attendance').select('*')
          .eq('id',id).eq('tenant_id',APP.tenant.id).is('deleted_at',null).maybeSingle()
        if(previousError) { showToast(_errMsg(previousError), 'error'); return }
        if(!previous) {
          showToast(isBm?'Rekod kehadiran tidak dijumpai. Sila muat semula.':'Attendance record not found. Please refresh.', 'error')
          return
        }
        if(target) {
          showToast(isBm?'Pekerja ini sudah ada rekod kehadiran pada tarikh tersebut.':'This employee already has an attendance record for that date.', 'error')
          return
        }
        oldRow = previous
      }
      id = oldRow.id
    } else if(target) {
      oldRow = target
      id = target.id
    }
  }
  if(oldRow) {
    const manager = canManageHR()
    const submittedIn = payload.clock_in
    const submittedOut = payload.clock_out
    // Blank fields must not erase recorded clock times. Staff cannot replace their first clock-in.
    payload.clock_in = (!manager && oldRow.clock_in) ? oldRow.clock_in : (submittedIn || oldRow.clock_in || null)
    payload.clock_out = submittedOut || oldRow.clock_out || null
    if(!submittedOut && oldRow.clock_out) payload.clock_out_auto = !!oldRow.clock_out_auto
    if(!isEdit) payload.notes = payload.notes || oldRow.notes || null
    payload.office_code_entered = payload.office_code_entered || oldRow.office_code_entered || null
    if(payload.geo_lat == null || payload.geo_lng == null) {
      payload.geo_lat = oldRow.geo_lat ?? null
      payload.geo_lng = oldRow.geo_lng ?? null
    }
    const chosen = statusEl ? statusEl.value : 'present'
    const preserveStatus = !manager
      ? !(submittedIn && !oldRow.clock_in)
      : (!isEdit && !submittedIn && chosen === 'present')
    if(preserveStatus) {
      payload.status = oldRow.status
      payload.is_late = !!oldRow.is_late
    } else {
      payload.is_late = _attComputeLate(payload.clock_in, policy, workMode, shiftStartOverride)
      payload.status = chosen
      if(payload.is_late && payload.status === 'present') payload.status = 'late'
    }
    status = payload.status
  }
  let changedClockIn = payload.clock_in, changedClockOut = payload.clock_out
"""
# Avoid unused variables: use clockIn/clockOut below.
new = new.replace("  let changedClockIn = payload.clock_in, changedClockOut = payload.clock_out\n", "  clockIn = payload.clock_in\n  clockOut = payload.clock_out\n")
s = s[:a] + new + s[b:]

summary = "(_attendanceRecords||[]).forEach(r => { attByKey[r.employee_id + '|' + r.date] = r })"
assert s.count(summary) == 2
s = s.replace(summary, "_attDailyRows(_attendanceRecords||[]).forEach(r => { attByKey[r.employee_id + '|' + r.date] = r })")
rep("navigator.serviceWorker.register('./sw.js?v=21')", "navigator.serviceWorker.register('./sw.js?v=22')")
p.write_text(s,encoding='utf-8')
