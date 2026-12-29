import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text(encoding='utf-8')

def rep(old, new):
    global s
    if s.count(old) != 1:
        raise SystemExit('unexpected count %d for: %s' % (s.count(old), old[:120]))
    s = s.replace(old, new)

rep('<script src="./emp-secure.js?v=1"></script>',
    '<script src="./emp-secure.js?v=1"></script>\n<script src="./rt-users.js?v=1"></script>')

rep("""    // New user — no profile yet: try invite join, else onboarding (new tenant)
    if(!profile){
      APP.user.name = user.user_metadata?.full_name || user.email.split('@')[0]
""",
"""    // New user — no profile yet: try invite join, else onboarding (new tenant)
    if(!profile){
      if(window.MCoreRTUsers && await window.MCoreRTUsers.gate(user)) return
      APP.user.name = user.user_metadata?.full_name || user.email.split('@')[0]
""")

rep("""    // Suspended tenant (platform_admin -> suspend_tenant RPC, sets is_active""",
"""    if(window.MCoreRTUsers) {
      if(APP.tenant.id) window.MCoreRTUsers.markTenant(user)
      else if(!isPlatformAdmin() && await window.MCoreRTUsers.gate(user)) return
    }
    // Suspended tenant (platform_admin -> suspend_tenant RPC, sets is_active""")

rep("""function showOnboarding() {  if (window._mcoreAuthBlocked) {
    try { showAuthPage() } catch (e) {}
    return
  }
""",
"""function showOnboarding() {  if (window._mcoreAuthBlocked) {
    try { showAuthPage() } catch (e) {}
    return
  }
  if(window.MCoreRTUsers && window.MCoreRTUsers.blocked()) return
""")

rep("""function showAuthPage() {
  try { if (typeof hideOnboarding""",
"""function showAuthPage() {
  if(window.MCoreRTUsers) window.MCoreRTUsers.clear()
  try { if (typeof hideOnboarding""")

rep("""function showShell() {
  _lsSet('nexerp_intro_done', '1')""",
"""function showShell() {
  if(window.MCoreRTUsers && window.MCoreRTUsers.blocked()) return
  _lsSet('nexerp_intro_done', '1')""")

rep("""    const { data: { user } } = await sb.auth.getUser()
    if(!user) throw new Error(L==='bm'?'Sesi tamat. Sila log masuk semula.':'Session expired. Please sign in again.')
    APP.user.id = user.id
""",
"""    const { data: { user } } = await sb.auth.getUser()
    if(!user) throw new Error(L==='bm'?'Sesi tamat. Sila log masuk semula.':'Session expired. Please sign in again.')
    if(window.MCoreRTUsers && await window.MCoreRTUsers.finish(user)) {
      if(btn) { btn.disabled = false }
      return
    }
    APP.user.id = user.id
""")

rep("""    if(!data.user) throw new Error(bmR ? 'Akaun tidak dapat dicipta.' : 'User creation failed.')

    if(inviteToken) {""",
"""    if(!data.user) throw new Error(bmR ? 'Akaun tidak dapat dicipta.' : 'User creation failed.')

    if(window.MCoreRTUsers && data.user.user_metadata && data.user.user_metadata.rt_registration && await window.MCoreRTUsers.registration(data, false)) {
      btn.innerHTML=regLbl; btn.disabled=false
      if(data.session) window.MCoreRTUsers.show(data.user.id)
      return
    }

    if(inviteToken) {""")

rep("""      const {data: joinData, error: joinErr} = await sb.rpc('join_tenant_by_invite', {
        p_token: inviteToken,
        p_full_name: name
      })""",
"""      if(window.MCoreRTUsers && session.user && await window.MCoreRTUsers.registration({user:session.user, session:session}, true)) {
        btn.innerHTML=regLbl; btn.disabled=false
        return
      }
      const {data: joinData, error: joinErr} = await sb.rpc('join_tenant_by_invite', {
        p_token: inviteToken,
        p_full_name: name
      })""")

p.write_text(s, encoding='utf-8')
