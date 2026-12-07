-- TEST ONLY (Maju Trading demo tenant) — runs inside a block that is always rolled back; nothing is kept, no push is sent.
-- Exercises the App Lock PIN RPCs as real API roles (authenticated / anon via request.jwt.claims): legacy sha256 PIN
-- upgrade to bcrypt, lockout 5 -> 15 min / 10 -> 1 h + attempts left, session record, change/disable with current PIN,
-- Forgot PIN (fresh vs stale sign-in) + bell, owner/admin reset rules, platform admin with/without an editable
-- support session (+ platform_admin_audit + owner bell), user_pins unreadable by clients.
-- Messages carry assert numbers only: no PINs, hashes, names, emails or ids in the public Actions log.
create or replace function pg_temp.act(p_uid uuid, p_role text, p_sid text default 'sessA', p_amr_age int default 3600) returns void
language plpgsql as $$
begin
  perform set_config('role', 'none', true);
  if p_role is null then return; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_uid, 'role', p_role, 'session_id', p_sid,
    'amr', jsonb_build_array(jsonb_build_object('method', 'password', 'timestamp', extract(epoch from now())::bigint - p_amr_age)))::text, true);
  perform set_config('role', p_role, true);
end $$;

do $$
declare
  tid uuid; o uuid; s uuid; pa uuid; r jsonb; n int; e text; hl text; ok boolean;
begin
  begin
    select id into tid from public.tenants where name ilike 'maju trading%' and deleted_at is null order by created_at limit 1;
    if tid is null then raise exception 'ASSERT 0 demo tenant missing'; end if;
    select id into o from public.user_profiles where tenant_id = tid and lower(role) = 'owner' and deleted_at is null order by created_at limit 1;
    select id into s from public.user_profiles where tenant_id = tid and lower(role) not in ('owner', 'admin', 'platform_admin') and deleted_at is null order by created_at limit 1;
    select id into pa from public.user_profiles where lower(role) = 'platform_admin' and deleted_at is null order by created_at limit 1;
    if o is null or s is null or pa is null then raise exception 'ASSERT 0b fixtures'; end if;
    if exists (select 1 from public.user_pins where tenant_id = tid) then raise exception 'ASSERT 0c demo tenant already has PINs'; end if;

    -- T1 set PIN (weak rejected), flag synced, no hash in the readable jsonb
    perform pg_temp.act(s, 'authenticated');
    if (public.pin_status()->>'enabled')::boolean then raise exception 'ASSERT 1'; end if;
    if public.pin_set('1234', null)->>'error' is distinct from 'PIN_WEAK' then raise exception 'ASSERT 2'; end if;
    if public.pin_set('1111', null)->>'error' is distinct from 'PIN_WEAK' then raise exception 'ASSERT 3'; end if;
    if not (public.pin_set('2580', null)->>'ok')::boolean then raise exception 'ASSERT 4'; end if;
    if not (public.pin_status()->>'enabled')::boolean then raise exception 'ASSERT 5'; end if;
    if not public.pin_session_ok() then raise exception 'ASSERT 6'; end if;
    perform pg_temp.act(s, 'authenticated', 'sessB');
    if public.pin_session_ok() then raise exception 'ASSERT 7 other session must not be verified'; end if;

    -- T2 hash unreadable as authenticated
    ok := false;
    begin perform 1 from public.user_pins limit 1; exception when insufficient_privilege then ok := true; end;
    if not ok then raise exception 'ASSERT 8 user_pins readable'; end if;
    ok := false;
    begin perform 1 from public.user_pin_events limit 1; exception when insufficient_privilege then ok := true; end;
    if not ok then raise exception 'ASSERT 9 user_pin_events readable'; end if;
    perform pg_temp.act(null, null);
    if (select permissions->>'pin_enabled' from public.user_profiles where id = s) is distinct from 'true' then raise exception 'ASSERT 10'; end if;
    if exists (select 1 from public.user_profiles where permissions ? 'pin_hash') then raise exception 'ASSERT 11 pin_hash in permissions'; end if;
    if (select pin_hash from public.user_pins where user_id = s) !~ '^\$2[abxy]\$' then raise exception 'ASSERT 12 not bcrypt'; end if;

    -- T3 legacy sha256 PIN still logs in and is upgraded to bcrypt
    update public.user_pins set pin_hash = null, legacy_sha256 = encode(extensions.digest('4826:' || s::text, 'sha256'), 'hex') where user_id = s;
    perform pg_temp.act(s, 'authenticated', 'sessC');
    if (public.pin_verify('4827')->>'ok')::boolean then raise exception 'ASSERT 13 wrong legacy accepted'; end if;
    if not (public.pin_verify('4826')->>'ok')::boolean then raise exception 'ASSERT 14 legacy PIN rejected'; end if;
    if not public.pin_session_ok() then raise exception 'ASSERT 15'; end if;
    perform pg_temp.act(null, null);
    select pin_hash, legacy_sha256 into hl, e from public.user_pins where user_id = s;
    if hl !~ '^\$2[abxy]\$' or e is not null then raise exception 'ASSERT 16 not upgraded'; end if;
    if not exists (select 1 from public.user_pin_events where user_id = s and event = 'migrated') then raise exception 'ASSERT 17'; end if;
    if (select failed_count from public.user_pins where user_id = s) <> 0 then raise exception 'ASSERT 18 counter not reset'; end if;
    perform pg_temp.act(s, 'authenticated');
    if not (public.pin_verify('4826')->>'ok')::boolean then raise exception 'ASSERT 19 bcrypt verify'; end if;

    -- T4 lockout: 5 wrong -> 15 min, attempts left counts down
    for n in 1..4 loop
      r := public.pin_verify('0000');
      if (r->>'attempts_left')::int <> 5 - n or (r->>'ok')::boolean then raise exception 'ASSERT 20 attempt %', n; end if;
    end loop;
    r := public.pin_verify('0000');
    if (r->>'attempts_left')::int <> 0 or (r->>'locked_until')::timestamptz not between now() + interval '14 minutes' and now() + interval '16 minutes' then raise exception 'ASSERT 21 lock 15m'; end if;
    if (public.pin_verify('4826')->>'ok')::boolean then raise exception 'ASSERT 22 correct PIN accepted while locked'; end if;
    if (public.pin_status()->>'locked_until') is null then raise exception 'ASSERT 23'; end if;
    perform pg_temp.act(null, null);
    if not exists (select 1 from public.notifications where user_id = s and type = 'self.pin_locked' and category = 'self' and deleted_at is null) then raise exception 'ASSERT 24 lock bell'; end if;
    -- lock expires; 6..9 wrong count down from the 10 limit, 10th -> 1 hour
    update public.user_pins set locked_until = now() - interval '1 second' where user_id = s;
    perform pg_temp.act(s, 'authenticated');
    for n in 6..9 loop
      r := public.pin_verify('0000');
      if (r->>'attempts_left')::int <> 10 - n then raise exception 'ASSERT 25 attempt %', n; end if;
    end loop;
    r := public.pin_verify('0000');
    if (r->>'locked_until')::timestamptz not between now() + interval '59 minutes' and now() + interval '61 minutes' then raise exception 'ASSERT 26 lock 1h'; end if;
    perform pg_temp.act(null, null);
    update public.user_pins set locked_until = null, failed_count = 0 where user_id = s;

    -- T5 change / disable need the current PIN
    perform pg_temp.act(s, 'authenticated');
    if public.pin_set('3691', '1111')->>'error' is distinct from 'PIN_CURRENT_WRONG' then raise exception 'ASSERT 27'; end if;
    if not (public.pin_set('3691', '4826')->>'ok')::boolean then raise exception 'ASSERT 28'; end if;
    if public.pin_disable('4826')->>'error' is distinct from 'PIN_CURRENT_WRONG' then raise exception 'ASSERT 29'; end if;
    if not (public.pin_disable('3691')->>'ok')::boolean then raise exception 'ASSERT 30'; end if;
    if (public.pin_status()->>'enabled')::boolean then raise exception 'ASSERT 30b'; end if;
    if not public.pin_session_ok() then raise exception 'ASSERT 31 no PIN = ok'; end if;

    -- T6 Forgot PIN: stale sign-in refused, fresh one clears + bell to the user
    if not (public.pin_set('3691', null)->>'ok')::boolean then raise exception 'ASSERT 32'; end if;
    perform pg_temp.act(s, 'authenticated', 'sessD', 900);
    if public.pin_forgot_clear()->>'error' is distinct from 'REAUTH_REQUIRED' then raise exception 'ASSERT 33 stale sign-in'; end if;
    perform pg_temp.act(s, 'authenticated', 'sessD', 10);
    if not (public.pin_forgot_clear()->>'ok')::boolean then raise exception 'ASSERT 34'; end if;
    if (public.pin_status()->>'enabled')::boolean then raise exception 'ASSERT 34b'; end if;
    perform pg_temp.act(null, null);
    if not exists (select 1 from public.notifications where user_id = s and type = 'self.pin_cleared' and link->>'page' = 'settings'
                   and link->'params'->>'tab' = 'security' and body !~ 'RM ?[0-9]') then raise exception 'ASSERT 35 forgot bell'; end if;
    if not exists (select 1 from public.user_pin_events where user_id = s and event = 'forgot_clear') then raise exception 'ASSERT 36'; end if;
    if (select permissions->>'pin_enabled' from public.user_profiles where id = s) is distinct from 'false' then raise exception 'ASSERT 37'; end if;

    -- T7 owner resets staff; reason required; self -> Forgot PIN
    perform pg_temp.act(s, 'authenticated');
    perform public.pin_set('3691', null);
    perform pg_temp.act(o, 'authenticated');
    if not (public.pin_set('7193', null)->>'ok')::boolean then raise exception 'ASSERT 38'; end if;
    if (select count(*) from public.pin_team_status(tid)) <> 2 then raise exception 'ASSERT 39 team status'; end if;
    if public.pin_admin_reset(s, 'ab')->>'error' is distinct from 'REASON_REQUIRED' then raise exception 'ASSERT 40'; end if;
    if public.pin_admin_reset(o, 'test self')->>'error' is distinct from 'USE_FORGOT' then raise exception 'ASSERT 41'; end if;
    if not (public.pin_admin_reset(s, 'test owner reset')->>'ok')::boolean then raise exception 'ASSERT 42'; end if;
    if public.pin_admin_reset(s, 'test again')->>'error' is distinct from 'NO_PIN' then raise exception 'ASSERT 43'; end if;
    perform pg_temp.act(null, null);
    if not exists (select 1 from public.notifications where user_id = s and type = 'self.pin_reset' and actor_id = o) then raise exception 'ASSERT 44 user bell'; end if;
    if exists (select 1 from public.notifications where user_id = o and type like 'self.pin_reset%') then raise exception 'ASSERT 45 actor notified'; end if;
    if not exists (select 1 from public.user_pin_events where user_id = s and event = 'admin_reset' and actor_id = o and reason = 'test owner reset') then raise exception 'ASSERT 46'; end if;

    -- T8 non-admin cannot reset / list; admin cannot reset an owner
    perform pg_temp.act(s, 'authenticated');
    if public.pin_admin_reset(o, 'test staff')->>'error' is distinct from 'FORBIDDEN' then raise exception 'ASSERT 47'; end if;
    if (select count(*) from public.pin_team_status(tid)) <> 0 then raise exception 'ASSERT 48'; end if;
    perform pg_temp.act(null, null);
    update public.user_profiles set role = 'admin' where id = s;
    perform pg_temp.act(s, 'authenticated');
    if public.pin_admin_reset(o, 'test admin')->>'error' is distinct from 'FORBIDDEN' then raise exception 'ASSERT 49 admin reset owner'; end if;
    if (select count(*) from public.pin_team_status(tid)) <> 1 then raise exception 'ASSERT 50 admin team status'; end if;
    perform pg_temp.act(null, null);
    update public.user_profiles set role = 'staff' where id = s;
    perform pg_temp.act(s, 'authenticated');
    perform public.pin_set('3691', null);

    -- T9 platform admin: no session / view-only session refused; editable session OK + audit + bells
    perform pg_temp.act(null, null);
    update public.platform_support_sessions set ended_at = now() where actor_id = pa and tenant_id = tid and ended_at is null;  -- rolled back
    perform pg_temp.act(pa, 'authenticated');
    if public.pin_admin_reset(s, 'test support')->>'error' is distinct from 'NO_SUPPORT_SESSION' then raise exception 'ASSERT 51'; end if;
    if (select count(*) from public.pin_team_status(tid)) <> 0 then raise exception 'ASSERT 52'; end if;
    perform pg_temp.act(null, null);
    insert into public.platform_support_sessions (tenant_id, actor_id, view_only) values (tid, pa, true);
    perform pg_temp.act(pa, 'authenticated');
    if public.pin_admin_reset(s, 'test support')->>'error' is distinct from 'NO_SUPPORT_SESSION' then raise exception 'ASSERT 53 view-only'; end if;
    perform pg_temp.act(null, null);
    update public.platform_support_sessions set ended_at = now() where actor_id = pa and tenant_id = tid and ended_at is null;
    insert into public.platform_support_sessions (tenant_id, actor_id, view_only) values (tid, pa, false);
    perform pg_temp.act(pa, 'authenticated');
    if (select count(*) from public.pin_team_status(tid)) <> 2 then raise exception 'ASSERT 54'; end if;
    if public.pin_admin_reset(s, '  ')->>'error' is distinct from 'REASON_REQUIRED' then raise exception 'ASSERT 55'; end if;
    if public.pin_admin_reset(pa, 'test pa')->>'error' is distinct from 'USE_FORGOT' then raise exception 'ASSERT 56'; end if;
    if not (public.pin_admin_reset(s, 'test support reset')->>'ok')::boolean then raise exception 'ASSERT 57'; end if;
    perform pg_temp.act(null, null);
    if not exists (select 1 from public.platform_admin_audit where actor_user_id = pa and action = 'support_pin_reset' and target_tenant_id = tid
                   and details->>'reason' = 'test support reset' and created_at > now() - interval '1 minute') then raise exception 'ASSERT 58 PA audit'; end if;
    if not exists (select 1 from public.notifications where user_id = s and type = 'self.pin_reset' and actor_id = pa) then raise exception 'ASSERT 59 user bell'; end if;
    if not exists (select 1 from public.notifications where user_id = o and type = 'self.pin_reset_staff' and actor_id = pa
                   and tenant_id = tid and link->'params'->>'tab' = 'security') then raise exception 'ASSERT 60 owner bell'; end if;
    -- session ended -> refused again
    update public.platform_support_sessions set ended_at = now() where actor_id = pa and tenant_id = tid and ended_at is null;
    perform pg_temp.act(pa, 'authenticated');
    if public.pin_admin_reset(o, 'test support')->>'error' is distinct from 'NO_SUPPORT_SESSION' then raise exception 'ASSERT 61 ended session'; end if;

    -- T10 anon cannot call the RPCs
    perform pg_temp.act(null, 'anon');
    ok := false;
    begin perform public.pin_status(); exception when insufficient_privilege then ok := true; end;
    if not ok then raise exception 'ASSERT 62 anon'; end if;
    perform pg_temp.act(null, null);

    raise notice 'ALL 64 ASSERTS PASSED';
    raise exception 'TEST_ROLLBACK_OK';
  exception when others then
    if sqlerrm <> 'TEST_ROLLBACK_OK' then raise; end if;
  end;
end $$;
-- prove nothing was kept
select count(*) as leftover from public.user_pins p join public.tenants t on t.id = p.tenant_id where t.name ilike 'maju trading%';
