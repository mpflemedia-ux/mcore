-- TEST ONLY — everything runs inside a block that is always rolled back; nothing is kept, no push is sent.
-- register_tenant hardening as real API roles (anon / authenticated via request.jwt.claims) + privileged path,
-- platform.signup exactly once, invite join does not fire it, signup digest after 5 in 10 min, RATE_LIMIT + one alert.
-- Messages carry assert numbers only: no names, emails or ids in the public Actions log.
create or replace function pg_temp.act(p_uid uuid, p_role text) returns void
language plpgsql as $$
begin
  perform set_config('role', 'none', true);
  if p_role is null then perform set_config('request.jwt.claims', '{}', true); return; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_uid, 'role', p_role)::text, true);
  perform set_config('role', p_role, true);
end $$;

create or replace function pg_temp.mkuser(p_age interval, p_signed_in boolean) returns uuid
language plpgsql as $$
declare u uuid := gen_random_uuid();
begin
  insert into auth.users (id, instance_id, aud, role, email, created_at, updated_at, last_sign_in_at, raw_user_meta_data)
  values (u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          'rt-' || replace(u::text, '-', '') || '@example.invalid', now() - p_age, now() - p_age,
          case when p_signed_in then now() else null end, '{}'::jsonb);
  return u;
end $$;

create or replace function pg_temp.err(p_uid uuid, p_name text, p_code text default 'TESTCO', p_plan text default 'free') returns text
language plpgsql as $$
begin
  perform public.register_tenant(p_uid, p_name, p_code, 'Test Owner', 'sdn_bhd', 'general', p_plan);
  return 'OK';
exception when others then return sqlerrm;
end $$;

do $$
declare
  u0 uuid; u1 uuid; u2 uuid; u3 uuid; u4 uuid; u5 uuid; u6 uuid; ux uuid; t1 uuid; t3 uuid; t4 uuid;
  r jsonb; n int; npa int; c1 text; c3 text; i int; free_id uuid; pa uuid;
begin
  begin
    select id into free_id from public.plans where code = 'free' and is_active;
    if free_id is null or not exists (select 1 from public.plans where code = 'pro' and is_active) then raise exception 'ASSERT 0 plans'; end if;
    select count(*) into npa from public.user_profiles where lower(role) = 'platform_admin' and deleted_at is null and coalesce(is_active, true) and tenant_id is not null;
    select id into pa from public.user_profiles where lower(role) = 'platform_admin' and deleted_at is null and coalesce(is_active, true) and tenant_id is not null order by created_at limit 1;
    if npa < 1 then raise exception 'ASSERT 0b no platform admin'; end if;
    if exists (select 1 from public.notifications where type like 'platform.signup%' and created_at > now() - interval '10 minutes' and deleted_at is null) then
      raise exception 'ASSERT 0c live signups in the last 10 min, rerun later';
    end if;
    if (select count(*) from public.tenants where created_at > now() - interval '10 minutes') > 5 then raise exception 'ASSERT 0d recent tenants'; end if;

    -- grants
    if not has_function_privilege('anon', 'public.register_tenant(uuid,text,text,text,text,text,text)', 'execute') then raise exception 'ASSERT 1'; end if;
    if has_function_privilege('anon', 'public.signup__rate_limit_alert()', 'execute') then raise exception 'ASSERT 2'; end if;
    if has_function_privilege('authenticated', 'public.signup__notify_admins(uuid)', 'execute') then raise exception 'ASSERT 3'; end if;

    -- N1 anon + random non-existing user id
    perform pg_temp.act(null, 'anon');
    if pg_temp.err(gen_random_uuid(), 'Test Co') <> 'FORBIDDEN' then raise exception 'ASSERT 4 anon random id'; end if;
    -- N2 anon + existing user created 20 min ago (never signed in)
    perform pg_temp.act(null, null); u0 := pg_temp.mkuser(interval '20 minutes', false);
    perform pg_temp.act(null, 'anon');
    if pg_temp.err(u0, 'Test Co') <> 'EXPIRED' then raise exception 'ASSERT 5 anon old user'; end if;
    -- N3 anon + fresh user that already signed in
    perform pg_temp.act(null, null); ux := pg_temp.mkuser(interval '1 minute', true);
    perform pg_temp.act(null, 'anon');
    if pg_temp.err(ux, 'Test Co') <> 'EXPIRED' then raise exception 'ASSERT 6 anon signed-in user'; end if;
    -- N4 anon + an existing real user with a profile (oldest platform admin)
    if pg_temp.err(pa, 'Test Co') not in ('EXPIRED', 'ALREADY_REGISTERED') then raise exception 'ASSERT 7 anon existing user'; end if;
    -- N5 authenticated as someone else
    perform pg_temp.act(null, null); u1 := pg_temp.mkuser(interval '1 minute', false);
    perform pg_temp.act(ux, 'authenticated');
    if pg_temp.err(u1, 'Test Co') <> 'FORBIDDEN' then raise exception 'ASSERT 8 uid mismatch'; end if;
    -- N6 name too short
    perform pg_temp.act(null, 'anon');
    if pg_temp.err(u1, ' A ') <> 'INVALID_NAME' then raise exception 'ASSERT 9 name'; end if;
    perform pg_temp.act(null, null);
    if exists (select 1 from public.user_profiles where id in (u0, u1, ux)) then raise exception 'ASSERT 10 rejected call wrote a profile'; end if;

    -- P1 anon + fresh user asking for 'unlimited' -> created on free, platform.signup once per admin
    perform pg_temp.act(null, 'anon');
    r := public.register_tenant(u1, '  Test   Harden Co ', 'th co!', 'Test Owner', 'sdn_bhd', 'general', 'unlimited');
    perform pg_temp.act(null, null);
    t1 := (r->>'tenant_id')::uuid;
    if not coalesce((r->>'success')::boolean, false) or r->>'plan' <> 'free' then raise exception 'ASSERT 11 anon create'; end if;
    select code into c1 from public.tenants where id = t1;
    if (select plan_id from public.tenants where id = t1) <> free_id then raise exception 'ASSERT 12 plan not free'; end if;
    if (select name from public.tenants where id = t1) <> 'Test Harden Co' then raise exception 'ASSERT 13 name clean'; end if;
    if c1 !~ '^[A-Z0-9]{3,10}$' then raise exception 'ASSERT 14 code clean'; end if;
    if (select role from public.user_profiles where id = u1) <> 'owner' then raise exception 'ASSERT 15 owner'; end if;
    if not exists (select 1 from public.tenant_signup_sources where tenant_id = t1) then raise exception 'ASSERT 16 source row'; end if;
    select count(*) into n from public.notifications where type = 'platform.signup' and ref_id = t1 and deleted_at is null;
    if n <> npa then raise exception 'ASSERT 17 signup alert count % vs %', n, npa; end if;
    if exists (select 1 from public.notifications where type = 'platform.signup' and ref_id = t1 and kind <> 'for_you') then raise exception 'ASSERT 18 kind'; end if;
    -- N7 same user again -> ALREADY_REGISTERED, still one alert
    perform pg_temp.act(null, 'anon');
    if pg_temp.err(u1, 'Test Co') <> 'ALREADY_REGISTERED' then raise exception 'ASSERT 19 re-register'; end if;
    perform pg_temp.act(u1, 'authenticated');
    if pg_temp.err(u1, 'Test Co') <> 'ALREADY_REGISTERED' then raise exception 'ASSERT 20 re-register auth'; end if;
    perform pg_temp.act(null, null);
    if (select count(*) from public.notifications where type = 'platform.signup' and ref_id = t1) <> npa then raise exception 'ASSERT 21 dup alert'; end if;

    -- P2 authenticated own id (signup without email confirmation / onboarding fallback)
    u2 := pg_temp.mkuser(interval '1 minute', true);
    perform pg_temp.act(u2, 'authenticated');
    r := public.register_tenant(u2, 'Test Auth Co', 'TAUTH', 'Test Owner', 'sdn_bhd', 'general', 'pro');
    perform pg_temp.act(null, null);
    if not coalesce((r->>'success')::boolean, false) or r->>'plan' <> 'free' then raise exception 'ASSERT 22 auth create'; end if;

    -- P3 code collision -> new code with a numeric suffix
    u3 := pg_temp.mkuser(interval '1 minute', false);
    perform pg_temp.act(null, 'anon');
    r := public.register_tenant(u3, 'Test Clash Co', c1, 'Test Owner');
    perform pg_temp.act(null, null);
    t3 := (r->>'tenant_id')::uuid;
    select code into c3 from public.tenants where id = t3;
    if c3 = c1 or c3 !~ '^[A-Z0-9]{3,10}$' or position(left(c1, 7) in c3) <> 1 then raise exception 'ASSERT 23 code retry'; end if;

    -- P4 privileged (postgres: SQL editor / demo reseed) keeps the requested plan
    u4 := pg_temp.mkuser(interval '2 days', true);
    r := public.register_tenant(u4, 'Test Priv Co', 'TPRIV', 'Test Owner', 'sdn_bhd', 'general', 'pro');
    t4 := (r->>'tenant_id')::uuid;
    if r->>'plan' <> 'pro' or (select p.code from public.tenants t join public.plans p on p.id = t.plan_id where t.id = t4) <> 'pro' then raise exception 'ASSERT 24 privileged plan'; end if;

    -- P5 invite join (staff and owner role) does not fire platform.signup / source row
    insert into public.team_invites (tenant_id, token, role, max_uses) values (t1, 'rt-invite-staff-test', 'staff', 5), (t1, 'rt-invite-owner-test', 'owner', 5);
    u5 := pg_temp.mkuser(interval '1 minute', true);
    u6 := pg_temp.mkuser(interval '1 minute', true);
    perform pg_temp.act(u5, 'authenticated');
    perform public.join_tenant_by_invite('rt-invite-staff-test', 'Test Staff');
    perform pg_temp.act(u6, 'authenticated');
    perform public.join_tenant_by_invite('rt-invite-owner-test', 'Test Second Owner');
    perform pg_temp.act(null, null);
    if (select count(*) from public.user_profiles where tenant_id = t1) <> 3 then raise exception 'ASSERT 25 invite joins'; end if;
    if (select count(*) from public.notifications where type = 'platform.signup' and ref_id = t1) <> npa then raise exception 'ASSERT 26 invite fired signup'; end if;
    if (select count(*) from public.tenant_signup_sources where tenant_id = t1) <> 1 then raise exception 'ASSERT 27 invite source row'; end if;

    -- P6 digest: 4 signups so far; 5th individual push, 6th+ bell only + ONE summary with live count
    select count(*) into n from public.notifications where user_id = pa and type = 'platform.signup' and created_at > now() - interval '10 minutes';
    if n <> 4 then raise exception 'ASSERT 28 baseline %', n; end if;
    for i in 1..3 loop
      ux := pg_temp.mkuser(interval '1 minute', false);
      perform pg_temp.act(null, 'anon');
      r := public.register_tenant(ux, 'Test Burst Co ' || i, 'TBURST', 'Test Owner');
      perform pg_temp.act(null, null);
      if not coalesce((r->>'success')::boolean, false) then raise exception 'ASSERT 29 burst %', i; end if;
    end loop;
    if (select count(*) from public.notifications where user_id = pa and type = 'platform.signup' and created_at > now() - interval '10 minutes') <> 7 then raise exception 'ASSERT 30'; end if;
    if (select count(*) from public.notifications where user_id = pa and type = 'platform.signup' and created_at > now() - interval '10 minutes' and kind = 'for_you') <> 5 then raise exception 'ASSERT 31 first five pushed'; end if;
    if (select count(*) from public.notifications where user_id = pa and type = 'platform.signup' and created_at > now() - interval '10 minutes' and kind = 'activity') <> 2 then raise exception 'ASSERT 32 rest bell only'; end if;
    if (select count(*) from public.notifications where user_id = pa and type = 'platform.signup_digest' and created_at > now() - interval '10 minutes') <> 1 then raise exception 'ASSERT 33 one digest'; end if;
    if (select title from public.notifications where user_id = pa and type = 'platform.signup_digest' and created_at > now() - interval '10 minutes') !~ '^7 ' then raise exception 'ASSERT 34 digest count'; end if;
    if (select link->'params'->>'view' from public.notifications where user_id = pa and type = 'platform.signup_digest' and created_at > now() - interval '10 minutes') <> 'clients' then raise exception 'ASSERT 35 digest link'; end if;

    -- P7 rate limit: 20 tenants in 10 min -> RATE_LIMIT returned, no tenant, ONE alert per admin per 10 min
    select count(*) into n from public.tenants where created_at > now() - interval '10 minutes';
    insert into public.tenants (code, name, plan_id) select 'RTL' || lpad(g::text, 4, '0') || substr(md5(random()::text), 1, 3), 'Test RL ' || g, free_id from generate_series(1, greatest(0, 20 - n)) g;
    ux := pg_temp.mkuser(interval '1 minute', false);
    perform pg_temp.act(null, 'anon');
    r := public.register_tenant(ux, 'Test Limit Co', 'TLIM', 'Test Owner');
    if r->>'error' is distinct from 'RATE_LIMIT' or coalesce((r->>'success')::boolean, true) then raise exception 'ASSERT 36 rate limit'; end if;
    r := public.register_tenant(ux, 'Test Limit Co', 'TLIM', 'Test Owner');
    if r->>'error' is distinct from 'RATE_LIMIT' then raise exception 'ASSERT 37 rate limit again'; end if;
    perform pg_temp.act(null, null);
    if exists (select 1 from public.user_profiles where id = ux) then raise exception 'ASSERT 38 limited call wrote a profile'; end if;
    select count(*) into n from public.notifications where type = 'platform.signup_rate_limit';
    if n <> npa then raise exception 'ASSERT 39 rate alert count % vs %', n, npa; end if;
    if (select priority from public.notifications where user_id = pa and type = 'platform.signup_rate_limit') <> 2 then raise exception 'ASSERT 40 alert prio'; end if;
    -- privileged path is not rate limited
    u0 := pg_temp.mkuser(interval '1 minute', false);
    r := public.register_tenant(u0, 'Test Priv Limit Co', 'TPL', 'Test Owner', 'sdn_bhd', 'general', 'free');
    if not coalesce((r->>'success')::boolean, false) then raise exception 'ASSERT 41 privileged limited'; end if;

    raise notice 'ALL 41 ASSERTS PASSED';
    raise exception 'TEST_ROLLBACK_OK';
  exception when others then
    if sqlerrm <> 'TEST_ROLLBACK_OK' then raise; end if;
  end;
end $$;
-- prove nothing was kept
select count(*) as leftover from public.tenants where name like 'Test % Co%' and created_at > now() - interval '1 hour';
