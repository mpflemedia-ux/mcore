-- Harden register_tenant (signature unchanged) + signup alert digest + signup rate-limit alert.
-- * API callers (auth.role() anon/authenticated):
--     - with a session, auth.uid() must equal p_user_id;
--     - without one (email confirmation flow), p_user_id must be a real auth user created <= 15 min ago that never signed in;
--     - the user must not already have a profile;
--     - global limit 20 new tenants / 10 min -> {success:false,error:'RATE_LIMIT'} (returned, not raised, so the
--       one platform alert per 10 min to platform admins is kept);
--     - plan is decided by the server: always 'free'.
-- * postgres / service_role (SQL editor, demo reseed) keep p_plan_code.
-- * Name 2-120 chars, code A-Z0-9 (max 10) with up to 5 retries on collision.
-- * Errors: FORBIDDEN, EXPIRED, ALREADY_REGISTERED, INVALID_NAME, CODE_TAKEN (raised); RATE_LIMIT (returned).
-- * signup__notify_admins: from the 6th platform.signup in 10 min a platform admin gets the bell row only (kind activity,
--   no push) plus ONE summary 'platform.signup_digest' per 10 min (pushed once; later signups update its count).
-- Idempotent: create or replace only.

create or replace function public.signup__rate_limit_alert()
returns integer language plpgsql security definer set search_path = public, auth, pg_temp as $$
declare k int;
begin
  insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, ref_table, group_key)
  select pa.tenant_id, pa.id, null,
    case when lower(coalesce(pa.language, '')) = 'en' then 'Sign-up limit reached' else 'Had pendaftaran dicapai' end,
    case when lower(coalesce(pa.language, '')) = 'en'
      then 'Sign-ups are temporarily blocked: 20 new companies in 10 minutes. Check for abuse in Super Admin.'
      else 'Signup sedang disekat sementara: 20 syarikat baru dalam 10 minit. Semak penyalahgunaan di Super Admin.' end,
    'self', 'for_you', 'platform.signup_rate_limit', 2,
    jsonb_build_object('page', 'admin', 'params', jsonb_build_object('view', 'clients')),
    'tenants', 'signup-rate-limit'
  from public.user_profiles pa
  where lower(coalesce(pa.role, '')) = 'platform_admin' and pa.deleted_at is null and coalesce(pa.is_active, true)
    and pa.tenant_id is not null
    and not exists (select 1 from public.notifications n where n.user_id = pa.id and n.type = 'platform.signup_rate_limit'
                      and n.created_at > now() - interval '10 minutes');
  get diagnostics k = row_count;
  return k;
end $$;
revoke all on function public.signup__rate_limit_alert() from public, anon, authenticated;

create or replace function public.register_tenant(p_user_id uuid, p_tenant_name text, p_tenant_code text, p_full_name text,
  p_entity_type text default 'sdn_bhd', p_industry text default 'general', p_plan_code text default 'free')
returns jsonb language plpgsql security definer set search_path = public, auth, pg_temp as $$
declare
  v_api boolean := coalesce(auth.role(), '') in ('anon', 'authenticated');
  v_uid uuid := auth.uid();
  v_u record; v_plan text; v_plan_id uuid; v_name text; v_code text; v_base text;
  v_tenant_id uuid; v_branch_id uuid; i int := 0;
begin
  if p_user_id is null then raise exception 'FORBIDDEN' using errcode = 'P0001'; end if;
  if v_api then
    if v_uid is not null then
      if v_uid <> p_user_id then raise exception 'FORBIDDEN' using errcode = 'P0001'; end if;
    else
      select id, created_at, last_sign_in_at into v_u from auth.users where id = p_user_id;
      if v_u.id is null then raise exception 'FORBIDDEN' using errcode = 'P0001'; end if;
      if v_u.created_at < now() - interval '15 minutes' or v_u.last_sign_in_at is not null then
        raise exception 'EXPIRED' using errcode = 'P0001';
      end if;
    end if;
    if exists (select 1 from public.user_profiles where id = p_user_id) then
      raise exception 'ALREADY_REGISTERED' using errcode = 'P0001';
    end if;
    if (select count(*) from public.tenants where created_at > now() - interval '10 minutes') >= 20 then
      perform public.signup__rate_limit_alert();
      return jsonb_build_object('success', false, 'error', 'RATE_LIMIT');
    end if;
    v_plan := 'free';
  else
    v_plan := coalesce(nullif(trim(p_plan_code), ''), 'free');
  end if;

  v_name := left(regexp_replace(trim(coalesce(p_tenant_name, '')), '\s+', ' ', 'g'), 120);
  if length(v_name) < 2 then raise exception 'INVALID_NAME' using errcode = 'P0001'; end if;
  select id into v_plan_id from public.plans where code = v_plan and is_active = true;
  if v_plan_id is null then raise exception 'Plan not found: %', v_plan; end if;

  v_base := left(regexp_replace(upper(coalesce(nullif(trim(p_tenant_code), ''), v_name)), '[^A-Z0-9]', '', 'g'), 10);
  if length(v_base) < 3 then v_base := left('MC' || v_base || lpad((floor(random() * 1000))::int::text, 3, '0'), 10); end if;
  v_code := v_base;
  while exists (select 1 from public.tenants where code = v_code) loop
    i := i + 1;
    if i > 5 then raise exception 'CODE_TAKEN' using errcode = 'P0001'; end if;
    v_code := left(v_base, 7) || lpad((floor(random() * 1000))::int::text, 3, '0');
  end loop;

  insert into public.tenants (code, name, entity_type, industry, plan_id, is_trial, trial_ends_at)
  values (v_code, v_name, left(coalesce(nullif(trim(p_entity_type), ''), 'sdn_bhd'), 40),
          left(coalesce(nullif(trim(p_industry), ''), 'general'), 40), v_plan_id, true, now() + interval '14 days')
  returning id into v_tenant_id;

  insert into public.branches (tenant_id, code, name, is_hq)
  values (v_tenant_id, 'HQ', 'Headquarters', true)
  returning id into v_branch_id;

  insert into public.user_profiles (id, tenant_id, branch_id, full_name, role)
  values (p_user_id, v_tenant_id, v_branch_id, left(coalesce(nullif(trim(p_full_name), ''), 'Owner'), 120), 'owner');

  insert into public.audit_logs (tenant_id, user_id, action, table_name, record_id)
  values (v_tenant_id, p_user_id, 'CREATE', 'tenants', v_tenant_id::text);

  return jsonb_build_object('success', true, 'tenant_id', v_tenant_id, 'branch_id', v_branch_id, 'plan', v_plan, 'code', v_code);
end $$;
revoke all on function public.register_tenant(uuid, text, text, text, text, text, text) from public;
grant execute on function public.register_tenant(uuid, text, text, text, text, text, text) to anon, authenticated, service_role;

create or replace function public.signup__notify_admins(p_tenant uuid)
returns integer language plpgsql security definer set search_path = public, auth, pg_temp as $$
declare
  t record; s record; usr record; pa record; v_tail text; v_en text; v_bm text; v_who text; v_en_lang boolean;
  k int := 0; v_recent int; v_dig uuid;
begin
  select id, name, code into t from public.tenants where id = p_tenant and deleted_at is null;
  select * into s from public.tenant_signup_sources where tenant_id = p_tenant and deleted_at is null;
  if t.id is null or s.tenant_id is null then return 0; end if;
  select u.email, u.phone into usr
    from public.user_profiles p join auth.users u on u.id = p.id
   where p.tenant_id = p_tenant and lower(coalesce(p.role, '')) = 'owner' and p.deleted_at is null
   order by p.created_at limit 1;

  v_tail := case when s.channel = 'other' then coalesce(' (' || coalesce(s.src, s.utm_source) || ')', '') else '' end
            || coalesce(' / ' || s.utm_campaign, '');
  v_en := case s.channel when 'tiktok' then 'TikTok' when 'instagram' then 'Instagram' when 'facebook' then 'Facebook'
            when 'threads' then 'Threads' when 'direct' then 'Direct' else 'Other' end || v_tail;
  v_bm := case s.channel when 'tiktok' then 'TikTok' when 'instagram' then 'Instagram' when 'facebook' then 'Facebook'
            when 'threads' then 'Threads' when 'direct' then 'Terus' else 'Lain' end || v_tail;
  v_who := concat_ws(' · ', nullif(usr.email, ''), nullif(usr.phone, ''));

  for pa in
    select p.id, p.tenant_id, p.language from public.user_profiles p
     where lower(coalesce(p.role, '')) = 'platform_admin' and p.deleted_at is null and coalesce(p.is_active, true)
       and p.tenant_id is not null
       and not exists (select 1 from public.user_profiles o where o.id = p.id and o.tenant_id = p_tenant and lower(coalesce(o.role, '')) = 'owner')
       and not exists (select 1 from public.notifications n where n.user_id = p.id
                         and n.type = 'platform.signup' and n.ref_id = p_tenant and n.deleted_at is null)
  loop
    v_en_lang := lower(coalesce(pa.language, '')) = 'en';
    select count(*) into v_recent from public.notifications n
     where n.user_id = pa.id and n.type = 'platform.signup' and n.created_at > now() - interval '10 minutes';

    insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, ref_table, ref_id, group_key)
    values (pa.tenant_id, pa.id, null,
      left(case when v_en_lang then 'New signup: ' else 'Signup baru: ' end || coalesce(t.name, t.code, '-'), 200),
      left(concat_ws(' · ', nullif(v_who, ''), case when v_en_lang then 'Source: ' || v_en else 'Sumber: ' || v_bm end), 500),
      'self', case when v_recent >= 5 then 'activity' else 'for_you' end, 'platform.signup', 1,
      jsonb_build_object('page', 'admin', 'params', jsonb_build_object('view', 'tenant', 'id', p_tenant)),
      'tenants', p_tenant, 'signup:' || p_tenant);
    k := k + 1;

    if v_recent >= 5 then
      -- burst: individual pushes stop; one summary per 10 min, its count kept up to date
      select id into v_dig from public.notifications n
       where n.user_id = pa.id and n.type = 'platform.signup_digest' and n.deleted_at is null
         and n.created_at > now() - interval '10 minutes'
       order by n.created_at desc limit 1;
      if v_dig is null then
        insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, ref_table, group_key)
        values (pa.tenant_id, pa.id, null,
          case when v_en_lang then (v_recent + 1) || ' new signups in 10 minutes' else (v_recent + 1) || ' signup baru dalam 10 minit' end,
          case when v_en_lang then 'Individual signup pushes are paused until the 10-minute window ends. Open Super Admin to follow up.'
               else 'Push signup individu dihentikan sehingga tempoh 10 minit tamat. Buka Super Admin untuk susulan.' end,
          'self', 'for_you', 'platform.signup_digest', 1,
          jsonb_build_object('page', 'admin', 'params', jsonb_build_object('view', 'clients')),
          'tenants', 'signup-digest');
      else
        update public.notifications
           set title = case when v_en_lang then (v_recent + 1) || ' new signups in 10 minutes' else (v_recent + 1) || ' signup baru dalam 10 minit' end
         where id = v_dig;
      end if;
    end if;
  end loop;
  return k;
end $$;
revoke all on function public.signup__notify_admins(uuid) from public, anon, authenticated;

do $$
begin
  if position('auth.uid()' in pg_get_functiondef('public.register_tenant(uuid,text,text,text,text,text,text)'::regprocedure)) = 0 then
    raise exception 'ASSERT harden not applied';
  end if;
  if has_function_privilege('public', 'public.signup__rate_limit_alert()', 'execute') then raise exception 'ASSERT alert fn public'; end if;
end $$;
