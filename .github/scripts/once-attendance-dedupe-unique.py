import sys
from pathlib import Path
p=Path(sys.argv[1])
s=p.read_text(encoding='utf-8')
a=s.index("async function _attendanceSaveOnce() {")
b=s.index("async function _attendanceDelete(id) {",a)
f=s[a:b]
def rep(old,new):
 global f
 if f.count(old)!=1: raise SystemExit('unexpected count: '+old[:100])
 f=f.replace(old,new)

start=f.index("  if(oldRow) {\n    const manager = canManageHR()")
end=f.index("    status = payload.status\n  }\n  clockIn = payload.clock_in")
end=end+len("    status = payload.status\n  }\n")
body=f[start:end]
replacement="  const mergeExisting = () => {\n"+body.split("{\n",1)[1][:-len("  }\n")]+"  }\n  if(oldRow) mergeExisting()\n"
f=f[:start]+replacement+f[end:]

rep("""    if(!error) showToast(APP.language==='bm'?'Disimpan (jalankan SQL attendance controls untuk mod penuh)':'Saved (run attendance controls SQL for full modes)', 'info')
  }
""","""    if(!error) showToast(APP.language==='bm'?'Disimpan (jalankan SQL attendance controls untuk mod penuh)':'Saved (run attendance controls SQL for full modes)', 'info')
  }
  // Another device saved this employee/day first: merge into that row instead.
  if(error && String(error.code||'') === '23505' && !isEdit &&
     String(error.message||'').includes('attendance_tenant_employee_date_active_uidx')) {
    const {data: concurrent, error: concurrentError} = await sb.from('attendance').select('*')
      .eq('tenant_id', payload.tenant_id).eq('employee_id', employeeId).eq('date', date)
      .is('deleted_at', null).maybeSingle()
    if(concurrentError) { showToast(_errMsg(concurrentError), 'error'); return }
    if(concurrent) {
      oldRow = concurrent
      mergeExisting()
      clockIn = payload.clock_in
      clockOut = payload.clock_out
      id = concurrent.id
      const {data: updated, error: updateError} = await sb.from('attendance').update(payload)
        .eq('tenant_id', payload.tenant_id).eq('id', id)
        .eq('employee_id', employeeId).eq('date', date).is('deleted_at', null)
        .select('id')
      error = updateError || (updated && updated.length ? null : {
        message: isBm?'Rekod kehadiran tidak dapat dikemas kini. Sila muat semula.':'Attendance record could not be updated. Please refresh.'
      })
    }
  }
""")
s=s[:a]+f+s[b:]
old="navigator.serviceWorker.register('./sw.js?v=22')"
if s.count(old)!=1: raise SystemExit('unexpected sw registration')
s=s.replace(old,"navigator.serviceWorker.register('./sw.js?v=23')")
p.write_text(s,encoding='utf-8')
