-- App Lock PIN, server-side (phase b). Client pin-lock.js (phase a) is already live and feature-detects these RPCs.
-- * public.user_pins: bcrypt (extensions.crypt / gen_salt('bf'), same as set_employee_pos_pin), never readable by
--   clients (RLS on, no policies, revoked). Lockout: 5 wrong -> 15 min, 10+ -> 1 hour.
-- * user_pin_events: audit trail (set / verify / locked / forgot_clear / admin_reset / disabled / migrated).
-- * user_pin_sessions + pin_session_ok(): server record of a verified sign-in session (for later step-up checks).
--   Honest scope: an app lock after login, not a second factor; data stays protected by login + RLS.
-- * Forgot PIN: needs a password / OTP sign-in within 5 minutes (auth.jwt() amr); always bell + push to the user.
-- * Admin reset: owner (any), admin (not owners), platform admin ONLY in an active editable support session for that
--   tenant; reason required; user_pin_events + log_audit (+ platform_admin_audit for PA); bell + push to the user and
--   the tenant owner(s). No amounts. Deep link {page:'settings', params:{tab:'security'}}.
-- * Migrates the existing permissions.pin_hash (sha256(pin||':'||uid)) into user_pins.legacy_sha256 (upgraded to
--   bcrypt on the first correct PIN) and strips pin_hash from the readable jsonb. Asserts: 5 migrated, 0 left.
-- Public log: counts only.

create table if not exists public.user_pins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id),
  pin_hash text,
  legacy_sha256 text,
  failed_count int not null default 0,
  locked_until timestamptz,
  set_at timestamptz not null default now(),
  set_by uuid,
  deleted_at timestamptz
);
create table if not exists public.user_pin_events (
  id bigserial primary key,
  tenant_id uuid not null,
  user_id uuid not null,
  actor_id uuid,
  event text not null check (event in ('set','verify_ok','verify_fail','locked','forgot_clear','admin_reset','disabled','migrated')),
  reason text,
  created_at timestamptz not null default now()
);
create index if not exists user_pin_events_user_idx on public.user_pin_events (user_id, created_at desc);
create index if not exists user_pin_events_tenant_idx on public.user_pin_events (tenant_id, created_at desc);
create table if not exists public.user_pin_sessions (
  user_id uuid not null,
  tenant_id uuid not null,
  session_id text not null,
  verified_at timestamptz not null default now(),
  primary key (user_id, session_id)
);
alter table public.user_pins enable row level security;
alter table public.user_pin_events enable row level security;
alter table public.user_pin_sessions enable row level security;
revoke all on public.user_pins, public.user_pin_events, public.user_pin_sessions from anon, authenticated;
revoke all on sequence public.user_pin_events_id_seq from anon, authenticated;

-- platform_admin_audit: allow the new action (keep every existing one)
do $$
declare def text;
begin
  select pg_get_constraintdef(oid) into def from pg_constraint where conrelid = 'public.platform_admin_audit'::regclass and conname = 'platform_admin_audit_action_check';
  if def is not null and position('support_pin_reset' in def) = 0 then
    alter table public.platform_admin_audit drop constraint platform_admin_audit_action_check;
    alter table public.platform_admin_audit add constraint platform_admin_audit_action_check check (action = any (array[
      'create_announcement','enter_support_tenant','exit_support_tenant','reactivate_tenant','record_tenant_payment','set_tenant_plan',
      'soft_delete_tenant','support_big_action','support_idle_exit','support_switch_tenant','suspend_tenant','manual_sql','support_pin_reset']::text[]));
  end if;
end $$;

-- ---------- helpers ----------
create or replace function public.pin__attempts_left(c int) returns int language sql immutable as $$
  select case when c < 5 then 5 - c when c < 10 then 10 - c else 1 end;
$$;

-- keep the non-secret display flag in user_profiles.permissions in step (never pin_hash)
create or replace function public.pin__flag(p_user uuid, p_on boolean) returns void language sql security definer set search_path = public as $$
  update public.user_profiles set permissions = (coalesce(permissions, '{}'::jsonb) - 'pin_hash') || jsonb_build_object('pin_enabled', p_on)
  where id = p_user;
$$;

-- bell + push (notifications row -> push-send tick); language per user; category 'self' (allowed by notifications_category_check)
create or replace function public.pin__notify(p_tenant uuid, p_users uuid[], p_actor uuid, p_type text,
  p_title_en text, p_title_bm text, p_body_en text, p_body_bm text, p_ref uuid) returns int
language plpgsql security definer set search_path = public as $$
declare k int;
begin
  insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, ref_table, ref_id)
  select p_tenant, u.id, p_actor,
    left(case when lower(coalesce(u.language, '')) = 'en' then p_title_en else p_title_bm end, 200),
    left(case when lower(coalesce(u.language, '')) = 'en' then p_body_en else p_body_bm end, 500),
    'self', 'for_you', p_type, 1,
    jsonb_build_object('page', 'settings', 'params', jsonb_build_object('tab', 'security')), 'user_profiles', p_ref
  from public.user_profiles u
  where u.id = any(p_users) and u.deleted_at is null and coalesce(u.is_active, true);
  get diagnostics k = row_count;
  return k;
end $$;

-- ---------- RPCs ----------
create or replace function public.pin_status() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'enabled', coalesce(p.deleted_at is null and (p.pin_hash is not null or p.legacy_sha256 is not null), false),
    'locked_until', case when p.locked_until > now() then p.locked_until end,
    'attempts_left', public.pin__attempts_left(coalesce(p.failed_count, 0)))
  from (select auth.uid() as uid) x left join public.user_pins p on p.user_id = x.uid;
$$;

create or replace function public.pin_verify(p_pin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare r public.user_pins; uid uuid := auth.uid(); ok boolean := false; legacy boolean := false;
        sid text := coalesce(nullif(auth.jwt()->>'session_id', ''), 'no-session'); c int; lk timestamptz;
begin
  if uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from public.user_pins where user_id = uid and deleted_at is null for update;
  if not found or (r.pin_hash is null and r.legacy_sha256 is null) then return jsonb_build_object('ok', true, 'enabled', false); end if;
  if r.locked_until > now() then return jsonb_build_object('ok', false, 'locked_until', r.locked_until, 'attempts_left', 0); end if;
  p_pin := coalesce(p_pin, '');
  if p_pin ~ '^\d{4,8}$' then
    if r.pin_hash is not null then ok := extensions.crypt(p_pin, r.pin_hash) = r.pin_hash;
    elsif r.legacy_sha256 is not null then
      ok := encode(extensions.digest(p_pin || ':' || uid::text, 'sha256'), 'hex') = r.legacy_sha256; legacy := ok;
    end if;
  end if;
  if ok then
    update public.user_pins set failed_count = 0, locked_until = null,
      pin_hash = case when legacy then extensions.crypt(p_pin, extensions.gen_salt('bf')) else pin_hash end,
      legacy_sha256 = case when legacy then null else legacy_sha256 end
    where user_id = uid;
    if legacy then insert into public.user_pin_events (tenant_id, user_id, actor_id, event) values (r.tenant_id, uid, uid, 'migrated'); end if;
    insert into public.user_pin_sessions (user_id, tenant_id, session_id) values (uid, r.tenant_id, sid)
      on conflict (user_id, session_id) do update set verified_at = now();
    delete from public.user_pin_sessions where user_id = uid and verified_at < now() - interval '30 days';
    insert into public.user_pin_events (tenant_id, user_id, actor_id, event) values (r.tenant_id, uid, uid, 'verify_ok');
    return jsonb_build_object('ok', true);
  end if;
  c := r.failed_count + 1;
  lk := case when c >= 10 then now() + interval '1 hour' when c = 5 then now() + interval '15 minutes' end;
  update public.user_pins set failed_count = c, locked_until = lk where user_id = uid;
  insert into public.user_pin_events (tenant_id, user_id, actor_id, event) values (r.tenant_id, uid, uid, case when lk is not null then 'locked' else 'verify_fail' end);
  if lk is not null then
    perform public.pin__notify(r.tenant_id, array[uid], null, 'self.pin_locked',
      'Too many wrong PIN attempts', 'Terlalu banyak cubaan PIN salah',
      'Your app lock PIN is locked for a while. If this was not you, change your password.',
      'PIN kunci aplikasi anda dikunci seketika. Jika bukan anda, tukar kata laluan anda.', uid);
  end if;
  return jsonb_build_object('ok', false, 'attempts_left', case when lk is not null then 0 else public.pin__attempts_left(c) end, 'locked_until', lk);
end $$;

create or replace function public.pin_set(p_new text, p_current text default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := auth.uid(); tid uuid; r public.user_pins; v jsonb;
begin
  if uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select tenant_id into tid from public.user_profiles where id = uid and deleted_at is null;
  if tid is null then return jsonb_build_object('ok', false, 'error', 'FORBIDDEN'); end if;
  p_new := coalesce(p_new, '');
  if p_new !~ '^\d{4,8}$' or p_new ~ '^(\d)\1+$'
     or position(p_new in '0123456789') > 0 or position(p_new in '9876543210') > 0 then
    return jsonb_build_object('ok', false, 'error', 'PIN_WEAK');
  end if;
  select * into r from public.user_pins where user_id = uid and deleted_at is null;
  if found and (r.pin_hash is not null or r.legacy_sha256 is not null) then
    v := public.pin_verify(p_current);           -- counts towards the lockout, never raises
    if not coalesce((v->>'ok')::boolean, false) then
      return v || jsonb_build_object('ok', false, 'error', 'PIN_CURRENT_WRONG');
    end if;
  end if;
  insert into public.user_pins (user_id, tenant_id, pin_hash, set_by)
  values (uid, tid, extensions.crypt(p_new, extensions.gen_salt('bf')), uid)
  on conflict (user_id) do update set tenant_id = excluded.tenant_id, pin_hash = excluded.pin_hash, legacy_sha256 = null,
    failed_count = 0, locked_until = null, set_at = now(), set_by = uid, deleted_at = null;
  insert into public.user_pin_sessions (user_id, tenant_id, session_id)
  values (uid, tid, coalesce(nullif(auth.jwt()->>'session_id', ''), 'no-session')) on conflict (user_id, session_id) do update set verified_at = now();
  perform public.pin__flag(uid, true);
  insert into public.user_pin_events (tenant_id, user_id, actor_id, event) values (tid, uid, uid, 'set');
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.pin_disable(p_current text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); v jsonb; tid uuid;
begin
  if uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select tenant_id into tid from public.user_pins where user_id = uid and deleted_at is null;
  if tid is null then return jsonb_build_object('ok', true, 'enabled', false); end if;
  v := public.pin_verify(p_current);
  if not coalesce((v->>'ok')::boolean, false) then return v || jsonb_build_object('ok', false, 'error', 'PIN_CURRENT_WRONG'); end if;
  update public.user_pins set deleted_at = now(), failed_count = 0, locked_until = null where user_id = uid;
  delete from public.user_pin_sessions where user_id = uid;
  perform public.pin__flag(uid, false);
  insert into public.user_pin_events (tenant_id, user_id, actor_id, event) values (tid, uid, uid, 'disabled');
  return jsonb_build_object('ok', true);
end $$;

-- Forgot PIN: requires a password / OTP sign-in in the last 5 minutes. Always notifies the user.
create or replace function public.pin_forgot_clear() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); fresh boolean; tid uuid;
begin
  if uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select exists (select 1 from jsonb_array_elements(case when jsonb_typeof(auth.jwt()->'amr') = 'array' then auth.jwt()->'amr' else '[]'::jsonb end) a
                 where a->>'method' in ('password', 'otp', 'recovery', 'magiclink')
                   and (a->>'timestamp') ~ '^\d+$' and (a->>'timestamp')::bigint >= extract(epoch from now() - interval '5 minutes')::bigint)
    into fresh;
  if not fresh then return jsonb_build_object('ok', false, 'error', 'REAUTH_REQUIRED'); end if;
  select tenant_id into tid from public.user_pins where user_id = uid and deleted_at is null;
  if tid is null then return jsonb_build_object('ok', true, 'enabled', false); end if;
  update public.user_pins set deleted_at = now(), failed_count = 0, locked_until = null where user_id = uid;
  delete from public.user_pin_sessions where user_id = uid;
  perform public.pin__flag(uid, false);
  insert into public.user_pin_events (tenant_id, user_id, actor_id, event) values (tid, uid, uid, 'forgot_clear');
  perform public.pin__notify(tid, array[uid], null, 'self.pin_cleared',
    'Your app lock PIN was cleared via Forgot PIN', 'PIN kunci aplikasi anda telah dikosongkan melalui Lupa PIN',
    'If this was not you, change your password now.', 'Jika bukan anda, tukar kata laluan anda sekarang.', uid);
  return jsonb_build_object('ok', true);
end $$;

-- Owner / admin of the same tenant (admin cannot reset an owner), or a platform admin in an active, editable support
-- session for that exact tenant. Reason required. Audit + bell/push to the user and the tenant owner(s).
create or replace function public.pin_admin_reset(p_user uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); me public.user_profiles; tgt public.user_profiles; mr text; tr text; pa boolean; owners uuid[];
        rs text := left(trim(coalesce(p_reason, '')), 200); tname text;
begin
  if uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if length(rs) < 3 then return jsonb_build_object('ok', false, 'error', 'REASON_REQUIRED'); end if;
  select * into me from public.user_profiles where id = uid and deleted_at is null;
  select * into tgt from public.user_profiles where id = p_user and deleted_at is null;
  if me.id is null or tgt.id is null then return jsonb_build_object('ok', false, 'error', 'FORBIDDEN'); end if;
  if tgt.id = uid then return jsonb_build_object('ok', false, 'error', 'USE_FORGOT'); end if;
  mr := lower(coalesce(me.role, '')); tr := lower(coalesce(tgt.role, ''));
  pa := mr = 'platform_admin';
  if tr = 'platform_admin' then return jsonb_build_object('ok', false, 'error', 'FORBIDDEN'); end if;
  if pa then
    if not exists (select 1 from public.platform_support_sessions s
                   where s.actor_id = uid and s.tenant_id = tgt.tenant_id and s.ended_at is null
                     and coalesce(s.view_only, false) = false and s.deleted_at is null) then
      return jsonb_build_object('ok', false, 'error', 'NO_SUPPORT_SESSION');
    end if;
  elsif not (me.tenant_id = tgt.tenant_id and mr in ('owner', 'admin') and (tr <> 'owner' or mr = 'owner')) then
    return jsonb_build_object('ok', false, 'error', 'FORBIDDEN');
  end if;
  if not exists (select 1 from public.user_pins where user_id = p_user and deleted_at is null and (pin_hash is not null or legacy_sha256 is not null)) then
    return jsonb_build_object('ok', false, 'error', 'NO_PIN');
  end if;
  update public.user_pins set deleted_at = now(), failed_count = 0, locked_until = null where user_id = p_user;
  delete from public.user_pin_sessions where user_id = p_user;
  perform public.pin__flag(p_user, false);
  insert into public.user_pin_events (tenant_id, user_id, actor_id, event, reason) values (tgt.tenant_id, p_user, uid, 'admin_reset', rs);
  begin
    perform public.log_audit('pin_admin_reset', 'user_profiles', p_user::text, null, jsonb_build_object('reason', rs, 'by_platform_admin', pa));
  exception when others then null;
  end;
  if pa then
    select name into tname from public.tenants where id = tgt.tenant_id;
    insert into public.platform_admin_audit (actor_user_id, actor_email, action, target_tenant_id, target_tenant_name, details)
    values (uid, (select email from auth.users where id = uid), 'support_pin_reset', tgt.tenant_id, tname,
            jsonb_build_object('user_id', p_user, 'reason', rs));
  end if;
  perform public.pin__notify(tgt.tenant_id, array[p_user], uid, 'self.pin_reset',
    'Your app lock PIN was reset', 'PIN kunci aplikasi anda telah diset semula',
    'Sign in and set a new PIN in Settings. Reason: ' || rs, 'Log masuk dan tetapkan PIN baru di Tetapan. Sebab: ' || rs, p_user);
  select coalesce(array_agg(u.id), '{}') into owners from public.user_profiles u
    where u.tenant_id = tgt.tenant_id and lower(coalesce(u.role, '')) = 'owner' and u.deleted_at is null and u.id <> p_user and u.id <> uid;
  if array_length(owners, 1) > 0 then
    perform public.pin__notify(tgt.tenant_id, owners, uid, 'self.pin_reset_staff',
      'App lock PIN reset: ' || coalesce(tgt.full_name, 'a user'), 'PIN kunci aplikasi diset semula: ' || coalesce(tgt.full_name, 'pengguna'),
      case when pa then 'By platform support. Reason: ' else 'Reason: ' end || rs,
      case when pa then 'Oleh sokongan platform. Sebab: ' else 'Sebab: ' end || rs, p_user);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Which users of a tenant have an active PIN (for the Admin -> Team button). Same access rule as pin_admin_reset.
create or replace function public.pin_team_status(p_tenant uuid) returns table (user_id uuid)
language plpgsql stable security definer set search_path = public as $$
declare uid uuid := auth.uid(); me public.user_profiles;
begin
  select * into me from public.user_profiles where id = uid and deleted_at is null;
  if me.id is null then return; end if;
  if lower(coalesce(me.role, '')) = 'platform_admin' then
    if not exists (select 1 from public.platform_support_sessions s where s.actor_id = uid and s.tenant_id = p_tenant
                   and s.ended_at is null and coalesce(s.view_only, false) = false and s.deleted_at is null) then return; end if;
  elsif not (me.tenant_id = p_tenant and lower(coalesce(me.role, '')) in ('owner', 'admin')) then
    return;
  end if;
  return query select p.user_id from public.user_pins p
    where p.tenant_id = p_tenant and p.deleted_at is null and (p.pin_hash is not null or p.legacy_sha256 is not null);
end $$;

create or replace function public.pin_session_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.user_pins where user_id = auth.uid() and deleted_at is null and (pin_hash is not null or legacy_sha256 is not null))
      or exists (select 1 from public.user_pin_sessions where user_id = auth.uid()
                 and session_id = coalesce(nullif(auth.jwt()->>'session_id', ''), 'no-session'));
$$;

revoke all on function public.pin__attempts_left(int), public.pin__flag(uuid, boolean),
  public.pin__notify(uuid, uuid[], uuid, text, text, text, text, text, uuid) from public, anon, authenticated;
revoke all on function public.pin_status(), public.pin_verify(text), public.pin_set(text, text), public.pin_disable(text),
  public.pin_forgot_clear(), public.pin_admin_reset(uuid, text), public.pin_team_status(uuid), public.pin_session_ok() from public, anon;
grant execute on function public.pin_status(), public.pin_verify(text), public.pin_set(text, text), public.pin_disable(text),
  public.pin_forgot_clear(), public.pin_admin_reset(uuid, text), public.pin_team_status(uuid), public.pin_session_ok() to authenticated;

-- ---------- migrate existing hashes, strip them from the readable jsonb (asserted) ----------
do $$
declare n_before int; n_ins int; n_left int;
begin
  select count(*) into n_before from public.user_profiles
    where (permissions->>'pin_enabled') = 'true' and coalesce(permissions->>'pin_hash', '') <> '' and tenant_id is not null;
  if n_before <> 5 and not exists (select 1 from public.user_pins) then raise exception 'ASSERT 1 expected 5 legacy PINs, found %', n_before; end if;
  insert into public.user_pins (user_id, tenant_id, legacy_sha256, set_by)
  select p.id, p.tenant_id, p.permissions->>'pin_hash', p.id from public.user_profiles p
  where (p.permissions->>'pin_enabled') = 'true' and coalesce(p.permissions->>'pin_hash', '') <> '' and p.tenant_id is not null
    and exists (select 1 from auth.users u where u.id = p.id)
  on conflict (user_id) do nothing;
  get diagnostics n_ins = row_count;
  if n_ins <> n_before then raise exception 'ASSERT 2 migrated % of %', n_ins, n_before; end if;
  insert into public.user_pin_events (tenant_id, user_id, actor_id, event, reason)
  select tenant_id, user_id, null, 'migrated', 'legacy sha256 moved server-side' from public.user_pins where legacy_sha256 is not null;
  update public.user_profiles set permissions = permissions - 'pin_hash' where permissions ? 'pin_hash';
  select count(*) into n_left from public.user_profiles where permissions ? 'pin_hash';
  if n_left <> 0 then raise exception 'ASSERT 3 pin_hash left %', n_left; end if;
  if (select count(*) from public.user_pins where legacy_sha256 is not null and deleted_at is null) <> n_ins then raise exception 'ASSERT 4 user_pins count'; end if;
  raise notice 'PIN migration: % migrated, % pin_hash left — ALL 4 ASSERTS PASSED', n_ins, n_left;
end $$;

notify pgrst, 'reload schema';
