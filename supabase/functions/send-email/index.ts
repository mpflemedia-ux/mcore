// Hostinger SMTP from Edge is blocked. Send via Resend HTTPS.
// Secret: RESEND_API_KEY
// Phion tenant only. From: hello@phion.my
// verify_jwt: default ON (keep it ON). Auth checked here too:
//  - service-role bearer (server-to-server) → allowed for the Phion tenant_id
//  - user JWT → caller's user_profiles.tenant_id must equal body.tenant_id AND be the Phion tenant
//  - anon key / anything else → 401/403
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const PHION_ID = 'c40847f5-63c1-49d5-8e28-8eae95f12ed5'

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  })
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ success: false, error: 'POST only' }, 405)
  try {
    const body = await req.json().catch(() => ({})) as Record<string, string>
    const tenantId = String(body.tenant_id || '').trim()
    const to = String(body.to || '').trim()
    const subject = String(body.subject || '').trim()
    const text = String(body.text || '').trim()
    const html = String(body.html || '')
    if (!to || !subject || !text) return json({ success: false, error: 'to, subject, text required' }, 400)
    if (!tenantId) return json({ success: false, error: 'tenant_id required' }, 400)
    if (to.length > 254 || subject.length > 300 || text.length > 50000 || html.length > 200000) {
      return json({ success: false, error: 'payload too large' }, 413)
    }

    const url = Deno.env.get('SUPABASE_URL') || ''
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || ''
    if (!url || !serviceKey) return json({ success: false, error: 'server not configured' }, 503)
    const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim()
    if (!jwt) return json({ success: false, error: 'unauthorized' }, 401)
    const sb = createClient(url, serviceKey, { auth: { persistSession: false } })
    if (jwt !== serviceKey) {
      const { data: u, error: uErr } = await sb.auth.getUser(jwt)
      if (uErr || !u?.user) return json({ success: false, error: 'unauthorized' }, 401)
      const { data: me } = await sb.from('user_profiles').select('tenant_id,deleted_at').eq('id', u.user.id).maybeSingle()
      if (!me || me.deleted_at || String(me.tenant_id) !== tenantId) return json({ success: false, error: 'forbidden' }, 403)
    }
    if (tenantId !== PHION_ID) return json({ success: false, error: 'Email sending is enabled for Phion only' }, 403)
    const { data: tn } = await sb.from('tenants').select('id,deleted_at').eq('id', tenantId).maybeSingle()
    if (!tn || tn.deleted_at) return json({ success: false, error: 'tenant not found' }, 403)

    // Config check only after the caller is authenticated + authorised (anon gets 401, not a config hint)
    const apiKey = Deno.env.get('RESEND_API_KEY') || ''
    if (!apiKey) return json({ success: false, error: 'RESEND_API_KEY not set' }, 503)

    const payload: Record<string, unknown> = {
      from: 'Phion Sdn. Bhd. <hello@phion.my>',
      to: [to],
      subject,
      text,
    }
    if (html) payload.html = html

    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + apiKey,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(payload),
    })
    const data = await res.json().catch(() => ({})) as Record<string, unknown>
    if (!res.ok) {
      const detail = (data.error && (data.error as { message?: string }).message) || data.message || JSON.stringify(data)
      return json({ success: false, error: String(detail) }, 502)
    }
    return json({ success: true, id: data.id || null })
  } catch (e) {
    return json({ success: false, error: (e as Error).message || 'send failed' }, 502)
  }
})
