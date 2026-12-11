-- Pelan Percuma bukan percubaan: register_tenant() set is_trial=false / trial_ends_at=null untuk plan 'free'.
-- Pelan lain (laluan postgres/service_role) kekal 14 hari. Hardening PR #1207 kekal.
CREATE OR REPLACE FUNCTION public.register_tenant(p_user_id uuid, p_tenant_name text, p_tenant_code text, p_full_name text, p_entity_type text DEFAULT 'sdn_bhd'::text, p_industry text DEFAULT 'general'::text, p_plan_code text DEFAULT 'free'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
declare
  v_api boolean := coalesce(auth.role(), '') in ('anon', 'authenticated');
  v_uid uuid := auth.uid();
  v_u record; v_plan text; v_plan_id uuid; v_name text; v_code text; v_base text;
  v_tenant_id uuid; v_branch_id uuid; i int := 0;
  v_is_trial boolean; v_trial_ends timestamptz;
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

  -- Free = forever, not a trial. Other plans keep the 14-day trial.
  if v_plan = 'free' then
    v_is_trial := false; v_trial_ends := null;
  else
    v_is_trial := true; v_trial_ends := now() + interval '14 days';
  end if;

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
          left(coalesce(nullif(trim(p_industry), ''), 'general'), 40), v_plan_id, v_is_trial, v_trial_ends)
  returning id into v_tenant_id;

  insert into public.branches (tenant_id, code, name, is_hq)
  values (v_tenant_id, 'HQ', 'Headquarters', true)
  returning id into v_branch_id;

  insert into public.user_profiles (id, tenant_id, branch_id, full_name, role)
  values (p_user_id, v_tenant_id, v_branch_id, left(coalesce(nullif(trim(p_full_name), ''), 'Owner'), 120), 'owner');

  insert into public.audit_logs (tenant_id, user_id, action, table_name, record_id)
  values (v_tenant_id, p_user_id, 'CREATE', 'tenants', v_tenant_id::text);

  return jsonb_build_object('success', true, 'tenant_id', v_tenant_id, 'branch_id', v_branch_id, 'plan', v_plan, 'code', v_code);
end $function$;

-- Data: tenant aktif pelan Percuma yang masih ditanda percubaan
update public.tenants t
   set is_trial = false, trial_ends_at = null
  from public.plans p
 where p.id = t.plan_id and p.code = 'free'
   and t.deleted_at is null
   and (t.is_trial = true or t.trial_ends_at is not null);
