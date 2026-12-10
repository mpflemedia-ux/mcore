// deno test supabase/functions/push-send/handler_test.ts  (pure, no network)
import { assert, assertEquals } from 'jsr:@std/assert@1';
import { classify, quiet, settingsFor, slaDue } from './core.ts';
import { Deps, flush, handle, processOne, Repo } from './handler.ts';
type Row = Record<string, any>;
const T = 'ten-1', U = 'usr-1', PA = 'pa-1', TP = 'ten-pa';
function world(over: Row = {}) {
  const W: Row = { n: [], log: [], subs: [{ id: 's1', tenant_id: T, user_id: U, endpoint: 'e1', lang: 'bm', fail_count: 0 }], prof: { [U]: { id: U, tenant_id: T, role: 'staff' }, [PA]: { id: PA, tenant_id: TP, role: 'platform_admin' } },
    settings: {}, ts: {}, tg: {}, sr: {}, events: [], pushed: [], tgSent: [], codes: [], read: [], inserted: [], unread: 3, had: {}, marked: [], ...over };
  const SLA_ACTIVE = ['submitted', 'triaged', 'in_progress', 'revision'];
  const db: Repo = {
    notifications: async (ids) => W.n.filter((x: Row) => ids.includes(x.id)),
    recentNotifications: async () => W.n.slice(),
    loggedKeys: async (keys) => W.log.map((l: Row) => l.dedupe_key).filter((k: string) => keys.includes(k)),
    claim: async (row) => { if (row.dedupe_key && W.log.some((l: Row) => l.dedupe_key === row.dedupe_key)) return false; W.log.push({ ...row, created_at: W.now.toISOString() }); return true; },
    updateLog: async (k, p) => { Object.assign(W.log.find((l: Row) => l.dedupe_key === k), p); },
    addLog: async (row) => { W.log.push(row); },
    profile: async (u) => W.prof[u] || null,
    settings: async (t, u) => W.settings[u] ? { settings: W.settings[u] } : null,
    tenantSettings: async (t) => W.ts[t] ? { settings: W.ts[t] } : null,
    subs: async (t, u) => W.subs.filter((s: Row) => s.tenant_id === t && s.user_id === u && !s.deleted_at),
    userSubs: async (u) => W.subs.filter((s: Row) => s.user_id === u && !s.deleted_at),
    hadSub: async (t, u) => !!W.had[u] || W.subs.some((s: Row) => s.user_id === u),
    touchSub: async (id, p) => { Object.assign(W.subs.find((s: Row) => s.id === id), p); },
    telegramChat: async (t, u) => W.tg[t + ':' + u] || W.tg[u] || null,
    markTelegram: async (id) => { W.marked.push(id); const n = W.n.find((x: Row) => x.id === id); if (n && !n.telegram_sent_at) n.telegram_sent_at = W.now.toISOString(); },
    recentPushed: async (u, since, ex) => W.log.filter((l: Row) => l.user_id === u && l.channel === 'push' && ['sent', 'grouped'].includes(l.status) && l.notification_id && l.notification_id !== ex && l.created_at >= since).map((l: Row) => W.n.find((x: Row) => x.id === l.notification_id)).filter(Boolean),
    sr: async (id) => W.sr[id] || null,
    pendingSlaNotifications: async () => W.n.filter((x: Row) => String(x.group_key || '').startsWith('sla:') && !x.read_at),
    markActed: async (id) => { const n = W.n.find((x: Row) => x.id === id); if (n) { n.read_at = W.now.toISOString(); n.acted_at = n.read_at; } },
    markGroupActed: async (gk) => { W.n.filter((x: Row) => x.group_key === gk && !x.read_at).forEach((x: Row) => { x.read_at = W.now.toISOString(); x.acted_at = x.read_at; }); },
    paOpenSrsWithDue: async () => Object.values(W.sr).filter((r: any) => SLA_ACTIVE.includes(r.status) && r.due_at),
    paWaitingClientCount: async () => Object.values(W.sr).filter((r: any) => r.status === 'waiting_client').length,
    paPendingDraftCount: async () => new Set(W.n.filter((x: Row) => x.type === 'sd.ai_draft' && !x.read_at).map((x: Row) => x.group_key)).size,
    latestAiDraft: async (srId) => W.events.filter((e: Row) => e.request_id === srId && e.type === 'internal_note' && e.meta && e.meta.ai_draft).sort((a: Row, b: Row) => (a.created_at < b.created_at ? 1 : -1))[0] || null,
    insertEvent: async (row) => { W.events.push({ created_at: W.now.toISOString(), ...row }); },
    updateSrStatus: async (id, fromStatus, patch) => { const r = W.sr[id]; if (!r || r.status !== fromStatus) return null; Object.assign(r, patch); return r; },
    tenantUsers: async (tid) => Object.values(W.prof).filter((u: any) => u.tenant_id === tid).map((u: any) => ({ id: u.id, language: u.language || 'en' })),
    openSrs: async () => Object.values(W.sr),
    urgentUnpicked: async () => Object.values(W.sr).filter((r: any) => r.priority === 'urgent' && r.status === 'submitted' && !r.assigned_to) as Row[],
    paUsers: async () => [W.prof[PA]],
    insertNotification: async (row) => { const n = { id: 'ins-' + W.inserted.length, ...row }; W.inserted.push(n); W.n.push(n); return n; },
    unreadCount: async () => W.unread,
    allActiveSubs: async () => W.subs.filter((s: Row) => !s.deleted_at),
    markRead: async (id, u) => { W.read.push(id + ':' + u); },
    cleanupSubs: async () => 0,
    tenantName: async () => 'Phion Sdn. Bhd.',
  };
  W.now = new Date('2026-10-22T06:00:00Z'); // 14:00 MYT Thu
  const d: Deps = { now: () => W.now, db, push: async (s, b) => { W.pushed.push({ s: s.id, b }); return W.codes.length ? W.codes.shift() : 201; }, telegram: async (c, t) => { W.tgSent.push(c + '|' + t); return true; },
    sign: async (n, u) => 'sig-' + n + '-' + u, authUser: async (j) => j === 'good' ? U : null, secret: 'S3', fnUrl: 'https://x/functions/v1/push-send' };
  return { W, d };
}
const N = (id: string, x: Row = {}) => ({ id, tenant_id: T, user_id: U, title: 'SR-202610-0025: Delivered', body: 'Offer letter', category: 'service_desk', kind: 'for_you', priority: 0, created_at: '2026-10-22T05:59:00Z', ...x });

Deno.test('classify + defaults + quiet (MYT, high priority bypass)', () => {
  assertEquals(classify({ category: 'service_desk', title: 'x' }).cat, 'sd');
  assertEquals(classify({ category: 'sales', title: 'x' }).kind, 'activity');
  assertEquals(classify({ category: 'service_desk', title: 'Pindaan diminta' }).prio, 1);
  const s = settingsFor('staff', { q: { on: 1, from: '22:00', to: '07:00', days: [1, 2, 3, 4, 5], hi: 1 } });
  const late = new Date('2026-10-22T15:30:00Z'); // 23:30 MYT Thu
  assert(quiet(s, 0, late)); assert(!quiet(s, 1, late)); assert(!quiet(s, 0, new Date('2026-10-22T06:00:00Z')));
  assert(quiet(s, 0, new Date('2026-10-23T22:30:00Z')), 'Sat 06:30 MYT continues Fri night window');
  assert(!quiet(s, 0, new Date('2026-10-24T15:30:00Z')), 'Sat 23:30 MYT: Sat not in days');
  assertEquals(settingsFor('owner').m.approval.t, 1); assertEquals(settingsFor('staff').m.approval.t, 0);
});
Deno.test('sent once, dedupe, payload with actions + signed read token', async () => {
  const { W, d } = world(); const n = N('n1'); W.n.push(n);
  assertEquals(await processOne(n, d), 'sent'); assertEquals(await processOne(n, d), 'dup');
  const b = W.pushed[0].b; assertEquals(b.tag, 'mcore-n-n1'); assertEquals(b.url, '/app/?nt=n1'); assertEquals(b.actions[0].title, 'Buka SR'); assertEquals(b.rt, 'sig-n1-usr-1'); assertEquals(b.requireInteraction, false);
});
Deno.test('urgent SR -> prio 2 stays until tapped', async () => {
  const { W, d } = world({ sr: { sr1: { id: 'sr1', priority: 'urgent' } } }); const n = N('n2', { ref_table: 'service_requests', ref_id: 'sr1' });
  await processOne(n, d); assertEquals(W.pushed[0].b.requireInteraction, true); assertEquals(W.pushed[0].b.prio, 2);
});
Deno.test('channel off / role routing / quiet / tenant mismatch / activity', async () => {
  let { W, d } = world({ settings: { [U]: { m: { sd: { p: 0 } } } } }); assertEquals(await processOne(N('a'), d), 'skipped:channel_off');
  ({ W, d } = world({ ts: { [T]: { roles: { staff: ['approval'] } } } })); assertEquals(await processOne(N('b'), d), 'skipped:role');
  ({ W, d } = world({ ts: { [T]: { roles: { finance: ['approval'] } } } })); assertEquals(await processOne(N('b2'), d), 'sent');
  ({ W, d } = world({ settings: { [U]: { q: { on: 1, from: '13:00', to: '15:00', days: [], hi: 1 } } } })); assertEquals(await processOne(N('c'), d), 'skipped:quiet');
  assertEquals(await processOne(N('c2', { priority: 1 }), d), 'sent');
  ({ W, d } = world()); assertEquals(await processOne(N('d', { tenant_id: 'other' }), d), 'skipped:tenant');
  assertEquals(await processOne(N('e', { category: 'sales', kind: null }), d), 'activity'); assertEquals(W.log.length, 1);
});
Deno.test('410 -> soft delete + Telegram fallback; no_sub without opt-in stays quiet', async () => {
  let { W, d } = world({ tg: { [U]: 'chat9' }, codes: [410] });
  assertEquals(await processOne(N('f'), d), 'sent:gone'); assert(W.subs[0].deleted_at); assertEquals(W.tgSent.length, 1); assertEquals(W.log[0].channel, 'telegram');
  ({ W, d } = world({ subs: [], tg: { [U]: 'chat9' } })); assertEquals(await processOne(N('g'), d), 'skipped:no_sub'); assertEquals(W.tgSent.length, 0);
  ({ W, d } = world({ subs: [], tg: { [U]: 'chat9' }, had: { [U]: 1 } })); assertEquals(await processOne(N('h'), d), 'sent:no_sub');
  ({ W, d } = world({ subs: [], tg: { [U]: 'chat9' }, had: { [U]: 1 }, settings: { [U]: { m: { sd: { t: 1 } } } } })); assertEquals(await processOne(N('i'), d), 'sent:no_sub:tg_sent'); assertEquals(W.tgSent.length, 1);
  ({ W, d } = world({ codes: [500] })); assertEquals(await processOne(N('j'), d), 'failed:push_failed'); assertEquals(W.subs[0].fail_count, 1);
});
Deno.test('urgent (prio 2) never grouped, never counted or replaced by a later summary', async () => {
  // (a) prio 2 within 2 min after a normal push -> own push, ?nt= deep link
  let { W, d } = world(); const a = N('u1'), b = N('u2', { priority: 2, title: 'Rider: masalah' }); W.n.push(a, b);
  assertEquals(await processOne(a, d), 'sent'); W.now = new Date(W.now.getTime() + 30000);
  assertEquals(await processOne(b, d), 'sent'); let p = W.pushed[1].b;
  assertEquals(p.tag, 'mcore-n-u2'); assertEquals(p.url, '/app/?nt=u2'); assertEquals(p.requireInteraction, true); assertEquals(p.replaces, undefined);
  // (b) normal within 2 min after the urgent one -> must not close the urgent tag (only u1 is grouped/replaced)
  W.now = new Date(W.now.getTime() + 30000); const c = N('u3', { title: 'Rider: selesai' }); W.n.push(c);
  assertEquals(await processOne(c, d), 'grouped:n=2'); p = W.pushed[2].b;
  assertEquals(p.replaces, ['mcore-n-u1']); assert(!p.replaces.includes('mcore-n-u2'));
  // (b') only an urgent push in the window -> normal push goes out alone, replaces nothing
  ({ W, d } = world()); const e = N('v1', { priority: 2 }), f = N('v2'); W.n.push(e, f);
  assertEquals(await processOne(e, d), 'sent'); W.now = new Date(W.now.getTime() + 30000);
  assertEquals(await processOne(f, d), 'sent'); p = W.pushed[1].b; assertEquals(p.tag, 'mcore-n-v2'); assertEquals(p.url, '/app/?nt=v2'); assertEquals(p.replaces, undefined);
  // urgent SR (raised to prio 2 via service_requests.priority) is treated the same when it is the earlier push
  ({ W, d } = world({ sr: { sr9: { id: 'sr9', priority: 'urgent' } } })); const g = N('w1', { ref_table: 'service_requests', ref_id: 'sr9' }), h = N('w2'); W.n.push(g, h);
  assertEquals(await processOne(g, d), 'sent'); assertEquals(W.pushed[0].b.requireInteraction, true); W.now = new Date(W.now.getTime() + 30000);
  assertEquals(await processOne(h, d), 'sent'); assertEquals(W.pushed[1].b.replaces, undefined);
});
Deno.test('grouping within 2 min -> one summary replacing earlier tags', async () => {
  const { W, d } = world(); const a = N('g1'), b = N('g2', { title: 'SR-202610-0025: new message' }); W.n.push(a, b);
  assertEquals(await processOne(a, d), 'sent'); W.now = new Date(W.now.getTime() + 60000);
  assertEquals(await processOne(b, d), 'grouped:n=2'); const s = W.pushed[1].b;
  assertEquals(s.tag, 'mcore-sum-usr-1'); assert(s.title.includes('2 amaran baharu')); assertEquals(s.replaces, ['mcore-n-g1']);
  W.now = new Date(W.now.getTime() + 180000); const c = N('g3'); W.n.push(c); assertEquals(await processOne(c, d), 'sent');
});
Deno.test('handle: auth, webhook secret, read token, flush, test', async () => {
  const { W, d } = world(); W.n.push(N('w1'), N('w2'));
  assertEquals((await handle({ action: 'flush' }, new Headers(), d)).status, 401);
  assertEquals((await handle({ type: 'INSERT', table: 'notifications', record: { id: 'w1' } }, new Headers(), d)).status, 401);
  assertEquals((await handle({ type: 'INSERT', table: 'notifications', record: { id: 'w1' } }, new Headers({ 'x-push-secret': 'S3' }), d)).body.r, 'sent');
  const f = await handle({ action: 'flush' }, new Headers({ authorization: 'Bearer good' }), d); assertEquals(f.body.r.grouped, 1);
  assertEquals((await handle({ action: 'read', id: 'w1', uid: U, t: 'bad' }, new Headers(), d)).status, 401);
  assertEquals((await handle({ action: 'read', id: 'w1', uid: U, t: 'sig-w1-usr-1' }, new Headers(), d)).status, 200); assertEquals(W.read, ['w1:usr-1']);
  const t = await handle({ action: 'test' }, new Headers({ authorization: 'Bearer good' }), d); assertEquals(t.body.sent, 1); assertEquals(W.log.at(-1).status, 'test');
  assertEquals((await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'no' }), d)).status, 401);
});
Deno.test('tick: SLA 2h + overdue (once), escalation after 30 min (0 = off), morning summary once at 08:00 MYT', async () => {
  const sr = { id: 'sr9', tenant_id: 'cli', ref_no: 'SR-202610-0031', title: 'Letter', status: 'in_progress', priority: 'normal', assigned_to: U, due_at: '2026-10-22T07:30:00Z' };
  const u = { id: 'sr8', tenant_id: 'cli', ref_no: 'SR-202610-0032', title: 'Urgent fix', status: 'submitted', priority: 'urgent', assigned_to: null, created_at: '2026-10-22T05:20:00Z' };
  const { W, d } = world({ sr: { sr9: sr, sr8: u }, tg: { [PA]: 'chatPA' } });
  assertEquals(slaDue(sr, W.now)!.toISOString(), '2026-10-22T07:30:00.000Z');
  let r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), d);
  assertEquals(r.body.sla, 1); assertEquals(W.inserted[0].title, 'SR-202610-0031: SLA tamat dalam 2j'); assertEquals(W.inserted[0].priority, 1); assertEquals(r.body.esc, 1); assert(W.tgSent[0].startsWith('chatPA|M-Core · SR-202610-0032'));
  r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), d); assertEquals(r.body.sla, 0); assertEquals(r.body.esc, 0);
  W.now = new Date('2026-10-22T07:31:00Z'); r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), d); assertEquals(r.body.sla, 1); assertEquals(W.inserted[1].priority, 2);
  const w2 = world({ sr: { sr8: u }, tg: { [PA]: 'c' }, ts: { [TP]: { escalate_min: 0 } } }); assertEquals((await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), w2.d)).body.esc, 0);
  const w3 = world(); w3.W.now = new Date('2026-10-23T00:05:00Z'); // 08:05 MYT
  assertEquals((await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), w3.d)).body.morning, 1); assert(w3.W.pushed.at(-1).b.body.startsWith('3 amaran'));
  assertEquals((await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), w3.d)).body.morning, 0);
  w3.W.now = new Date('2026-10-23T02:05:00Z'); const w4 = world(); w4.W.now = new Date('2026-10-23T02:05:00Z'); assertEquals((await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), w4.d)).body.morning, 0);
});
Deno.test('sla(): stale reminder (SR left SLA-active status) gets marked acted; overdue supersedes the 2h warning', async () => {
  const sr = { id: 'sr10', tenant_id: 'cli', ref_no: 'SR-202610-0040', title: 'Payroll', status: 'in_progress', priority: 'normal', assigned_to: U, due_at: '2026-10-22T07:30:00Z' };
  const { W, d } = world({ sr: { sr10: sr } });
  let r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), d);
  assertEquals(r.body.sla, 1); assertEquals(W.n.filter((x: Row) => x.group_key === 'sla:sr10' && !x.read_at).length, 1);
  sr.status = 'waiting_client'; // SR paused -- the 2h warning no longer applies
  r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), d);
  assertEquals(r.body.sla, 0); assertEquals(W.n.filter((x: Row) => x.group_key === 'sla:sr10' && !x.read_at).length, 0, 'stale sla2 reminder marked acted once SR left SLA_ACTIVE');
  sr.status = 'in_progress'; W.now = new Date('2026-10-22T07:31:00Z');
  r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), d);
  assertEquals(r.body.sla, 1); assertEquals(W.n.filter((x: Row) => x.group_key === 'sla:sr10' && !x.read_at).length, 1, 'only the fresh overdue reminder is left unread');
});
Deno.test('morning(): platform_admin gets the Service Desk ops summary, deep-linked to the board', async () => {
  const subs = [{ id: 'sp', tenant_id: TP, user_id: PA, endpoint: 'ep', lang: 'en', fail_count: 0 }];
  const { W, d } = world({
    subs,
    sr: { s1: { id: 's1', status: 'in_progress', due_at: '2026-10-22T23:00:00Z' }, s2: { id: 's2', status: 'triaged', due_at: '2026-10-23T01:00:00Z' }, s3: { id: 's3', status: 'waiting_client', due_at: null } },
    n: [{ id: 'd1', tenant_id: TP, user_id: PA, title: 'x', category: 'service_desk', kind: 'action', type: 'sd.ai_draft', group_key: 'aid:s1', created_at: '2026-10-22T05:59:00Z' }],
  });
  W.now = new Date('2026-10-23T00:05:00Z'); // 08:05 MYT
  const r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3' }), d);
  assertEquals(r.body.morning, 1);
  const b = W.pushed.at(-1).b; assertEquals(b.url, '/app/?page=admin&view=sd_desk'); assertEquals(b.body, '1 past SLA · 1 near SLA · 1 AI drafts pending · 1 waiting on client');
});
Deno.test('deliver: promotes the latest AI draft and moves the SR to delivered (platform_admin + token gated)', async () => {
  const sr = { id: 'srA', tenant_id: T, ref_no: 'SR-202610-0050', title: 'Payslip batch', status: 'in_progress' };
  const { W, d } = world({ sr: { srA: sr }, events: [{ request_id: 'srA', type: 'internal_note', file_path: 'p/draft.pdf', file_name: 'draft.pdf', meta: { ai_draft: true, version: 1 }, created_at: '2026-10-22T05:00:00Z' }] });
  W.n.push({ id: 'nd1', tenant_id: TP, user_id: PA, title: 'x', category: 'service_desk', kind: 'action', type: 'sd.ai_draft', ref_id: 'srA', group_key: 'aid:srA', created_at: '2026-10-22T05:59:00Z' });
  assertEquals((await handle({ action: 'deliver', id: 'nd1', uid: PA, t: 'bad' }, new Headers(), d)).status, 401);
  assertEquals((await handle({ action: 'deliver', id: 'nd1', uid: U, t: await d.sign('nd1', U) }, new Headers(), d)).body.error, 'forbidden');
  const res = await handle({ action: 'deliver', id: 'nd1', uid: PA, t: await d.sign('nd1', PA) }, new Headers(), d);
  assertEquals(res.body.ok, true); assertEquals(res.body.ref_no, 'SR-202610-0050');
  assertEquals(sr.status, 'delivered'); assert(!!(sr as Row).delivered_at);
  assertEquals(W.events.filter((e: Row) => e.type === 'attachment' && e.meta && e.meta.deliverable).length, 1);
  assertEquals(W.events.filter((e: Row) => e.type === 'status' && e.to_status === 'delivered').length, 1);
  assertEquals(W.inserted.filter((x: Row) => x.type === 'sd.delivered' && x.tenant_id === T).length, 1, 'client tenant notified');
  assertEquals(W.n.find((x: Row) => x.id === 'nd1').acted_at != null, true, 'ai_draft notification marked acted');
  assertEquals((await handle({ action: 'deliver', id: 'nd1', uid: PA, t: await d.sign('nd1', PA) }, new Headers(), d)).body.error, 'bad_status', 'already delivered -- no double-deliver');
});
Deno.test('tick: anonymous public-page message (sd-result bellAdmins row) reaches platform admin', async () => {
  const subs = [{ id: 'sp', tenant_id: TP, user_id: PA, endpoint: 'ep', lang: 'en', fail_count: 0 }];
  const { W, d } = world({ subs });
  W.n.push({ id: 'pm1', tenant_id: TP, user_id: PA, actor_id: null, title: 'SR-000123-1: client sent a message (Mesej dari klien)', body: 'hi', category: 'service_desk', kind: 'for_you', type: 'sd.message', ref_table: 'service_requests', ref_id: 'sr-x', created_at: '2026-10-22T16:44:00Z' });
  const r = await handle({ action: 'tick' }, new Headers({ 'x-push-secret': 'S3\n' }), d);
  assertEquals(r.status, 200); assertEquals(r.body.flush.sent, 1); assertEquals(W.pushed.at(-1).s, 'sp');
  assertEquals((await flush(d, 15)).sent, undefined); /* deduped on next tick */
});

Deno.test('platform.* to platform_admin: pushed to subs in any tenant (one per device); other types keep same-tenant rule', async () => {
  const TX = 'ten-x';
  const subs = [{ id: 'p1', tenant_id: TP, user_id: PA, endpoint: 'dev-A', lang: 'en', fail_count: 0 }, { id: 'p2', tenant_id: 'ten-y', user_id: PA, endpoint: 'dev-A', lang: 'en', fail_count: 0 }, { id: 'p3', tenant_id: 'ten-y', user_id: PA, endpoint: 'dev-B', lang: 'bm', fail_count: 0 }];
  const prof = { [U]: { id: U, tenant_id: T, role: 'staff' }, [PA]: { id: PA, tenant_id: TX, role: 'platform_admin' } };
  const sig = N('ps1', { tenant_id: TX, user_id: PA, category: 'self', kind: 'for_you', type: 'platform.signup', priority: 1, title: 'New signup: X', ref_table: 'tenants' });
  // 1) platform.signup, PA's active tenant has no sub -> pushed to the 2 devices (dev-A once)
  let w = world({ subs: JSON.parse(JSON.stringify(subs)), prof });
  assertEquals(await processOne(sig, w.d), 'sent');
  assertEquals(w.W.pushed.map((x: Row) => x.s).sort(), ['p1', 'p3']);
  // 2) same row but another type -> current rule (no sub in active tenant)
  w = world({ subs: JSON.parse(JSON.stringify(subs)), prof });
  assertEquals(await processOne({ ...sig, id: 'ps2', type: 'assigned.x' }, w.d), 'skipped:no_sub');
  assertEquals(w.W.pushed.length, 0);
  // 3) platform.* row in a tenant that is not the PA's active one -> still delivered
  w = world({ subs: JSON.parse(JSON.stringify(subs)), prof });
  assertEquals(await processOne({ ...sig, id: 'ps3', tenant_id: 'ten-z' }, w.d), 'sent');
  // 4) platform.* to a non-PA in another tenant -> tenant rule
  w = world({ subs: JSON.parse(JSON.stringify(subs)), prof });
  assertEquals(await processOne({ ...sig, id: 'ps4', user_id: U, tenant_id: 'ten-z' }, w.d), 'skipped:tenant');
  // 5) PA with no subscription anywhere -> skipped:no_sub, nothing pushed
  w = world({ subs: [], prof });
  assertEquals(await processOne({ ...sig, id: 'ps5' }, w.d), 'skipped:no_sub');
  assertEquals(w.W.pushed.length, 0);
});

Deno.test('Telegram ON: client-stamped row is not resent; server-created row is sent once and stamped', async () => {
  const tgOn = { [U]: { m: { sd: { t: 1 } } } };
  /* 1. row the browser already sent (NT.notify stamped telegram_sent_at) -> push only, no Telegram */
  let { W, d } = world({ tg: { [U]: 'chat9' }, settings: tgOn });
  const a = N('t1', { telegram_sent_at: '2026-10-22T05:59:01Z' }); W.n.push(a);
  assertEquals(await processOne(a, d), 'sent:tg_client'); assertEquals(W.tgSent.length, 0); assertEquals(W.pushed.length, 1);
  /* 2. server-created row (trigger/RPC) -> Telegram once + push, row stamped; a replay (webhook + tick flush) is a dup */
  ({ W, d } = world({ tg: { [U]: 'chat9' }, settings: tgOn }));
  const b = N('t2'); W.n.push(b);
  assertEquals(await processOne(b, d), 'sent:tg_sent'); assertEquals(W.tgSent, ['chat9|M-Core · SR-202610-0025: Delivered\nOffer letter']); assertEquals(W.marked, ['t2']); assertEquals(W.pushed.length, 1);
  assertEquals(await processOne(b, d), 'dup'); assertEquals(await flush(d), {}); assertEquals(W.tgSent.length, 1);
  /* 3. no push subscription, server row -> Telegram still goes out once */
  ({ W, d } = world({ subs: [], tg: { [U]: 'chat9' }, settings: tgOn }));
  assertEquals(await processOne(N('t3'), d), 'sent:no_sub:tg_sent'); assertEquals(W.tgSent.length, 1); assertEquals(W.log[0].channel, 'telegram');
  /* 4. push channel off, Telegram on -> Telegram only */
  ({ W, d } = world({ tg: { [U]: 'chat9' }, settings: { [U]: { m: { sd: { t: 1, p: 0 } } } } }));
  assertEquals(await processOne(N('t4'), d), 'sent:channel_off:tg_sent'); assertEquals(W.pushed.length, 0); assertEquals(W.tgSent.length, 1);
  /* 5. Telegram on but not linked -> push unchanged, no stamp */
  ({ W, d } = world({ settings: tgOn }));
  assertEquals(await processOne(N('t5'), d), 'sent:tg_nolink'); assertEquals(W.marked.length, 0);
  /* 6. platform admin, alert row in another tenant: chat looked up in the PA's own tenant */
  ({ W, d } = world({ subs: [], tg: { [TP + ':' + PA]: 'chatPA' }, settings: { [PA]: { m: { assigned: { t: 1 } } } } })); /* platform.* classifies as 'assigned' */
  const r6 = await processOne(N('t6', { user_id: PA, tenant_id: T, type: 'platform.signup', category: 'platform', title: 'Pendaftaran baharu' }), d);
  assertEquals(r6, 'sent:no_sub:tg_sent'); assertEquals(W.tgSent[0], 'chatPA|M-Core · Pendaftaran baharu\nOffer letter');
});
Deno.test('Telegram OFF unchanged; quiet hours block Telegram too', async () => {
  let { W, d } = world({ tg: { [U]: 'chat9' } });
  assertEquals(await processOne(N('o1'), d), 'sent'); assertEquals(W.tgSent.length, 0); assertEquals(W.marked.length, 0);
  ({ W, d } = world({ subs: [], tg: { [U]: 'chat9' } })); assertEquals(await processOne(N('o2'), d), 'skipped:no_sub'); assertEquals(W.tgSent.length, 0);
  ({ W, d } = world({ tg: { [U]: 'chat9' }, settings: { [U]: { m: { sd: { t: 1 } }, q: { on: 1, from: '22:00', to: '07:00', days: [1, 2, 3, 4, 5, 6, 7], hi: 1 } } } }));
  W.now = new Date('2026-10-22T15:30:00Z'); // 23:30 MYT
  assertEquals(await processOne(N('q1'), d), 'skipped:quiet'); assertEquals(W.tgSent.length, 0); assertEquals(W.pushed.length, 0);
});
