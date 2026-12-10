// M-Core push-send — request handler with injected I/O (index.ts wires Supabase, Web Push and Telegram; tests use fakes).
import { ch, classify, myt, payload, quiet, roleAllows, Row, same, settingsFor, summary, tx } from './core.ts';
import { escalate, morning, sla } from './jobs.ts';

export interface Repo {
  notifications(ids: string[]): Promise<Row[]>;
  recentNotifications(sinceIso: string, limit: number): Promise<Row[]>;
  loggedKeys(keys: string[]): Promise<string[]>;
  claim(row: Row): Promise<boolean>;
  updateLog(key: string, patch: Row): Promise<void>;
  addLog(row: Row): Promise<void>;
  profile(uid: string): Promise<Row | null>;
  settings(tid: string, uid: string): Promise<Row | null>;
  tenantSettings(tid: string): Promise<Row | null>;
  subs(tid: string, uid: string): Promise<Row[]>;
  userSubs(uid: string): Promise<Row[]>;
  hadSub(tid: string, uid: string): Promise<boolean>;
  touchSub(id: string, patch: Row): Promise<void>;
  telegramChat(tid: string, uid: string): Promise<string | null>;
  markTelegram(id: string): Promise<void>;
  recentPushed(uid: string, sinceIso: string, exceptId: string): Promise<Row[]>;
  sr(id: string): Promise<Row | null>;
  pendingSlaNotifications(): Promise<Row[]>;
  markActed(id: string): Promise<void>;
  markGroupActed(groupKey: string): Promise<void>;
  paOpenSrsWithDue(): Promise<Row[]>;
  paWaitingClientCount(): Promise<number>;
  paPendingDraftCount(): Promise<number>;
  latestAiDraft(srId: string): Promise<Row | null>;
  insertEvent(row: Row): Promise<void>;
  updateSrStatus(id: string, fromStatus: string, patch: Row): Promise<Row | null>;
  tenantUsers(tenantId: string): Promise<Row[]>;
  openSrs(): Promise<Row[]>;
  urgentUnpicked(sinceIso: string): Promise<Row[]>;
  paUsers(): Promise<Row[]>;
  insertNotification(row: Row): Promise<Row | null>;
  unreadCount(tid: string, uid: string): Promise<number>;
  allActiveSubs(): Promise<Row[]>;
  markRead(id: string, uid: string): Promise<void>;
  cleanupSubs(beforeIso: string): Promise<number>;
  tenantName(tid: string): Promise<string>;
}
export interface Deps {
  now(): Date;
  db: Repo;
  push(sub: Row, body: Row, prio: number): Promise<number>;
  telegram(chatId: string, text: string): Promise<boolean>;
  sign(nid: string, uid: string): Promise<string>;
  authUser(jwt: string): Promise<string | null>;
  secret: string;
  fnUrl: string;
}
export const iso = (d: Date) => d.toISOString();
export const ago = (now: Date, ms: number) => new Date(now.getTime() - ms);

/** One push per device: the same browser can hold a subscription row in several tenants. */
export function uniqueEndpoints(subs: Row[]): Row[] {
  const seen = new Set<string>(); const out: Row[] = [];
  for (const s of subs) { const k = String(s.endpoint || s.id); if (seen.has(k)) continue; seen.add(k); out.push(s); }
  return out;
}

/** Deliver one notification row to its recipient (idempotent via push_log.dedupe_key 'n:<id>'). */
export async function processOne(n: Row, d: Deps): Promise<string> {
  const db = d.db, now = d.now(), key = 'n:' + n.id;
  if (!n || !n.id || !n.user_id) return 'bad';
  const info = classify(n);
  if (info.kind === 'activity') return 'activity'; /* never phone; no log row */
  if (!(await db.claim({ dedupe_key: key, tenant_id: n.tenant_id, user_id: n.user_id, notification_id: n.id, channel: 'push', status: 'pending' }))) return 'dup';
  const done = async (status: string, reason: string | null, channel = 'push') => { await db.updateLog(key, { status, reason, channel }); return status + (reason ? ':' + reason : ''); };
  if (n.deleted_at || n.read_at) return done('skipped', 'read');
  const prof = await db.profile(n.user_id);
  /* Platform alerts (type 'platform.*') to a platform_admin follow the person, not the workspace they last opened:
     any tenant's notification row is accepted and every active subscription of theirs (any tenant) is used.
     Everything else keeps the same-tenant rule. */
  const cross = /^platform\./.test(String(n.type || '')) && !!prof && String(prof.role || '').toLowerCase() === 'platform_admin';
  if (!prof || !n.tenant_id || (!cross && !same(prof.tenant_id, n.tenant_id))) return done('skipped', 'tenant');
  if (n.ref_table === 'service_requests' && n.ref_id) { const sr = await db.sr(String(n.ref_id)); if (sr && sr.priority === 'urgent') info.prio = 2; }
  const s = settingsFor(prof.role, (await db.settings(n.tenant_id, n.user_id))?.settings);
  const pOn = ch(s, info.cat, 'p'), tOn = ch(s, info.cat, 't');
  if (!pOn && !tOn) return done('skipped', 'channel_off');
  if (!roleAllows((await db.tenantSettings(n.tenant_id))?.settings, prof.role, info.cat)) return done('skipped', 'role');
  if (quiet(s, info.prio, now)) return done('skipped', 'quiet');
  const chatFor = async () => (await db.telegramChat(n.tenant_id, n.user_id)) || (cross && !same(prof.tenant_id, n.tenant_id) ? await db.telegramChat(prof.tenant_id, n.user_id) : null);
  const tgText = 'M-Core · ' + n.title + (n.body ? '\n' + n.body : '');
  /* Telegram channel ON: one Telegram per row. The browser (NT.notify) stamps telegram_sent_at on the rows it sends itself;
     rows created anywhere else (DB triggers / RPCs / jobs) arrive unstamped and are sent here once, then stamped. */
  let tg = '';
  if (tOn) {
    if (n.telegram_sent_at) tg = 'tg_client';
    else { const chat = await chatFor(); if (!chat) tg = 'tg_nolink'; else { const ok = await d.telegram(chat, tgText); if (ok) await db.markTelegram(String(n.id)); tg = ok ? 'tg_sent' : 'tg_failed'; } }
  }
  if (!pOn) return done(tg === 'tg_sent' ? 'sent' : 'skipped', 'channel_off:' + tg, 'telegram');
  const tgFallback = async (why: string) => {
    if (tOn) return done(tg === 'tg_sent' ? 'sent' : 'skipped', why + ':' + tg, tg === 'tg_sent' ? 'telegram' : 'push');
    if (why === 'no_sub' && !cross && !(await db.hadSub(n.tenant_id, n.user_id))) return done('skipped', 'no_sub');
    const chat = await chatFor();
    if (!chat) return done(why === 'no_sub' ? 'skipped' : 'failed', why);
    const ok = await d.telegram(chat, tgText);
    return done(ok ? 'sent' : 'failed', why, 'telegram');
  };
  const subs = cross ? uniqueEndpoints(await db.userSubs(n.user_id)) : await db.subs(n.tenant_id, n.user_id);
  if (!subs.length) return tgFallback('no_sub');
  /* Urgent (prio 2: priority>=2, or an urgent SR) never joins a summary: it is pushed on its own (?nt= deep link), and a later
     summary neither counts it nor closes it via `replaces`, so it stays in the tray until tapped. */
  const isUrgent = async (x: Row) => { if (classify(x).prio >= 2) return true; if (x.ref_table === 'service_requests' && x.ref_id) { const sr = await db.sr(String(x.ref_id)); return !!(sr && sr.priority === 'urgent'); } return false; };
  const recent: Row[] = [];
  if (info.prio < 2) for (const x of await db.recentPushed(n.user_id, iso(ago(now, 120000)), n.id)) if (!(await isUrgent(x))) recent.push(x);
  const group = info.prio < 2 && recent.length > 0;
  const rt = await d.sign(n.id, n.user_id);
  let ok = 0, gone = 0;
  for (const sub of subs) {
    const lang = sub.lang || 'en';
    const body = group ? Object.assign(summary([n].concat(recent), lang, n.user_id), { nid: n.id, replaces: recent.map((x) => 'mcore-n-' + x.id), fn: d.fnUrl, rt })
      : payload(n, info, lang, { fn: d.fnUrl, rt });
    let code = 0; try { code = await d.push(sub, body, info.prio); } catch (_e) { code = 0; }
    if (code >= 200 && code < 300) { ok++; await db.touchSub(sub.id, { last_ok_at: iso(now), fail_count: 0 }); }
    else if (code === 404 || code === 410) { gone++; await db.touchSub(sub.id, { deleted_at: iso(now) }); }
    else await db.touchSub(sub.id, { fail_count: (sub.fail_count || 0) + 1 });
  }
  if (!ok) return tgFallback(gone === subs.length ? 'gone' : 'push_failed');
  return done(group ? 'grouped' : 'sent', [group ? 'n=' + (recent.length + 1) : '', tg].filter(Boolean).join(':') || null);
}

/* tolerant compare: Vault/dashboard pastes often carry a trailing newline, spaces or wrapping quotes */
export function cleanSecret(v: string | null | undefined): string { return String(v || '').trim().replace(/^(['"])(.*)\1$/, '$2').trim(); }
export function secretOk(hdr: string | null | undefined, env: string | null | undefined): boolean { const a = cleanSecret(hdr), b = cleanSecret(env); return !!b && a === b; }
export async function flush(d: Deps, minutes = 10): Promise<Row> {
  const rows = await d.db.recentNotifications(iso(ago(d.now(), minutes * 60000)), 100);
  const have = new Set(await d.db.loggedKeys(rows.map((r) => 'n:' + r.id)));
  const out: Row = {};
  for (const r of rows) { if (have.has('n:' + r.id)) continue; const k = (await processOne(r, d)).split(':')[0]; out[k] = (out[k] || 0) + 1; }
  return out;
}

export async function testSend(uid: string, subId: string | null, d: Deps): Promise<Row> {
  const prof = await d.db.profile(uid); if (!prof) return { ok: false, error: 'profile' };
  let subs = await d.db.subs(prof.tenant_id, uid); if (subId) subs = subs.filter((s) => same(s.id, subId));
  const r: Row = { ok: true, subs: subs.length, sent: 0, failed: 0, gone: 0 }, now = d.now();
  for (const sub of subs) {
    const lang = sub.lang || 'en';
    const body = { title: 'M-Core · ' + tx(lang, 'test'), body: tx(lang, 'testB'), tag: 'mcore-test-' + sub.id, url: '/app/?page=notifikasi', prio: 1, vibrate: [200, 100, 200], actions: [{ action: 'open', title: tx(lang, 'open') }] };
    let code = 0; try { code = await d.push(sub, body, 1); } catch (_e) { code = 0; }
    if (code >= 200 && code < 300) { r.sent++; await d.db.touchSub(sub.id, { last_ok_at: iso(now), fail_count: 0 }); }
    else if (code === 404 || code === 410) { r.gone++; await d.db.touchSub(sub.id, { deleted_at: iso(now) }); }
    else { r.failed++; await d.db.touchSub(sub.id, { fail_count: (sub.fail_count || 0) + 1 }); }
    await d.db.addLog({ tenant_id: prof.tenant_id, user_id: uid, subscription_id: sub.id, channel: 'push', status: 'test', reason: 'code=' + code });
  }
  return r;
}

/** Push action 'deliver' (the "Hantar" button on a sd.ai_draft notification): promote the latest
 * AI draft to a client-visible deliverable and move the SR straight to delivered, mirroring
 * app/sd-detail.js's "Send to client" button (attachment event -> SD.setStatus(delivered) -> its
 * own 'status' event + client bell) without needing the app open. Token-gated like action 'read'
 * (same sign(nid,uid) HMAC), plus a platform_admin role check since this mutates the SR. */
export async function deliverDraft(nid: string, uid: string, d: Deps): Promise<Row> {
  const n = (await d.db.notifications([nid]))[0];
  if (!n || n.type !== 'sd.ai_draft' || !n.ref_id) return { ok: false, error: 'not_found' };
  const prof = await d.db.profile(uid);
  if (!prof || String(prof.role || '').toLowerCase() !== 'platform_admin') return { ok: false, error: 'forbidden' };
  const r = await d.db.sr(String(n.ref_id));
  if (!r) return { ok: false, error: 'sr_not_found' };
  if (r.status !== 'in_progress') return { ok: false, error: 'bad_status' };
  const draft = await d.db.latestAiDraft(r.id);
  if (!draft) return { ok: false, error: 'no_draft' };
  const now = iso(d.now());
  await d.db.insertEvent({ tenant_id: r.tenant_id, request_id: r.id, type: 'attachment', file_path: draft.file_path, body: draft.file_name, meta: { name: draft.file_name, deliverable: true } });
  const nr = await d.db.updateSrStatus(r.id, 'in_progress', { status: 'delivered', updated_at: now, delivered_at: now });
  if (!nr) return { ok: false, error: 'conflict' };
  await d.db.insertEvent({ tenant_id: r.tenant_id, request_id: r.id, type: 'status', from_status: 'in_progress', to_status: 'delivered', body: null });
  let notified = 0;
  for (const u of await d.db.tenantUsers(r.tenant_id)) {
    const lang = u.language === 'bm' ? 'bm' : 'en';
    const row = await d.db.insertNotification({ tenant_id: r.tenant_id, user_id: u.id, actor_id: null, title: (r.ref_no || 'SR') + ': ' + (lang === 'bm' ? 'Dihantar' : 'Delivered'), body: String(r.title || '').slice(0, 300), category: 'service_desk', kind: 'action', type: 'sd.delivered', ref_table: 'service_requests', ref_id: String(r.id) });
    if (row) { await processOne(row, d); notified++; }
  }
  await d.db.markActed(n.id);
  return { ok: true, ref_no: r.ref_no, notified };
}

export async function handle(body: Row, headers: Headers, d: Deps): Promise<{ status: number; body: Row }> {
  const trusted = secretOk(headers.get('x-push-secret'), d.secret);
  if (body && body.type === 'INSERT' && body.table === 'notifications' && body.record) {
    if (!trusted) return { status: 401, body: { ok: false, error: 'secret' } };
    const rows = await d.db.notifications([String(body.record.id)]);
    return { status: 200, body: { ok: true, r: rows[0] ? await processOne(rows[0], d) : 'missing' } };
  }
  const a = String((body && body.action) || '');
  if (a === 'tick') {
    if (!trusted) return { status: 401, body: { ok: false, error: 'secret' } };
    const out: Row = { ok: true, flush: await flush(d, 15), sla: await sla(d), esc: await escalate(d), morning: await morning(d) };
    if (myt(d.now()).hm.slice(3) === '17') out.cleaned = await d.db.cleanupSubs(iso(ago(d.now(), 120 * 864e5)));
    return { status: 200, body: out };
  }
  if (a === 'read') {
    const id = String(body.id || ''), uid = String(body.uid || '');
    if (!id || !uid || !body.t || body.t !== (await d.sign(id, uid))) return { status: 401, body: { ok: false, error: 'token' } };
    await d.db.markRead(id, uid); return { status: 200, body: { ok: true } };
  }
  if (a === 'deliver') {
    const id = String(body.id || ''), uid = String(body.uid || '');
    if (!id || !uid || !body.t || body.t !== (await d.sign(id, uid))) return { status: 401, body: { ok: false, error: 'token' } };
    return { status: 200, body: await deliverDraft(id, uid, d) };
  }
  const jwt = (headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  const uid = jwt ? await d.authUser(jwt) : null;
  if (!uid) return { status: 401, body: { ok: false, error: 'auth' } };
  if (a === 'flush') return { status: 200, body: { ok: true, r: await flush(d, 10) } };
  if (a === 'test') return { status: 200, body: await testSend(uid, body.sub_id ? String(body.sub_id) : null, d) };
  return { status: 400, body: { ok: false, error: 'action' } };
}
