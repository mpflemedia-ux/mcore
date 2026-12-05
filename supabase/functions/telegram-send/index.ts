// NexERP — Telegram Bot send
// Secret: TELEGRAM_BOT_TOKEN (SUPABASE_URL + SUPABASE_SERVICE_ROLE_KEY are injected by Supabase)
// verify_jwt: default ON (keep it ON — callers always send a JWT: user session or service role).
//
// Callers:
//  - Server-to-server (sd-result, pj-report): Authorization: Bearer <service role> →
//      { chat_id, text } OR { tenant_id, subject_type, subject_id, text }  (unchanged)
//  - App users (sb.functions.invoke): Authorization: Bearer <user JWT> →
//      { tenant_id, subject_type, subject_id, text } only. Raw chat_id is refused.
//      tenant_id must be the caller's own tenant, unless the caller is platform_admin,
//      or the subject is a platform_admin user (onboarding "SEGERA" alerts to the platform team).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  })
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ success: false, error: 'POST only' }, 405)

  const token = Deno.env.get('TELEGRAM_BOT_TOKEN') || ''
  if (!token) return json({ success: false, error: 'TELEGRAM_BOT_TOKEN not set' }, 503)
  const url = Deno.env.get('SUPABASE_URL') || ''
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || ''
  if (!url || !serviceKey) return json({ success: false, error: 'server not configured' }, 503)

  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim()
  if (!jwt) return json({ success: false, error: 'unauthorized' }, 401)
  const isService = jwt === serviceKey
  const sb = createClient(url, serviceKey, { auth: { persistSession: false } })

  try {
    const body = await req.json().catch(() => ({})) as Record<string, unknown>
    const text = String(body.text || '').slice(0, 3500)
    if (!text) return json({ success: false, error: 'text required' }, 400)
    const tenantId = String(body.tenant_id || '').trim()
    const subjectType = String(body.subject_type || '').trim()
    const subjectId = String(body.subject_id || '').trim()
    let chatId = ''

    if (isService) {
      chatId = String(body.chat_id || '').trim()
    } else {
      const { data: u, error: uErr } = await sb.auth.getUser(jwt)
      if (uErr || !u?.user) return json({ success: false, error: 'unauthorized' }, 401)
      if (body.chat_id) return json({ success: false, error: 'chat_id not allowed' }, 403)
      if (!tenantId || !subjectType || !subjectId) return json({ success: false, error: 'tenant_id, subject_type, subject_id required' }, 400)
      const { data: me } = await sb.from('user_profiles').select('tenant_id,role,deleted_at').eq('id', u.user.id).maybeSingle()
      if (!me || me.deleted_at) return json({ success: false, error: 'forbidden' }, 403)
      const meIsPa = String(me.role || '').toLowerCase() === 'platform_admin'
      let allowed = meIsPa || String(me.tenant_id) === tenantId
      if (!allowed && subjectType === 'user') {
        const { data: target } = await sb.from('user_profiles').select('tenant_id,role').eq('id', subjectId).maybeSingle()
        allowed = !!target && String(target.tenant_id) === tenantId && String(target.role || '').toLowerCase() === 'platform_admin'
      }
      if (!allowed) return json({ success: false, error: 'forbidden' }, 403)
    }

    if (!chatId && tenantId && subjectType && subjectId) {
      const { data } = await sb.from('telegram_links').select('chat_id')
        .eq('tenant_id', tenantId)
        .eq('subject_type', subjectType)
        .eq('subject_id', subjectId)
        .maybeSingle()
      chatId = data?.chat_id || ''
    }
    if (!chatId) return json({ success: false, error: 'no chat_id' }, 400)

    const res = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chatId,
        text,
        disable_web_page_preview: true,
      }),
    })
    const data = await res.json().catch(() => ({}))
    if (!res.ok || !(data as { ok?: boolean }).ok) {
      return json({ success: false, error: (data as { description?: string }).description || 'send failed' }, 502)
    }
    return json({ success: true })
  } catch (e) {
    return json({ success: false, error: (e as Error).message || 'error' }, 500)
  }
})
