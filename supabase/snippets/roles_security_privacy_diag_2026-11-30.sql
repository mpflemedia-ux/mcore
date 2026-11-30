-- M-Core roles & staff-privacy — READ-ONLY diagnostic (2026-11-30). SELECT only; changes nothing.
-- One query → one result table (step, detail). Run BEFORE the fix block and send the result back.
select step, detail from (
  -- A) platform_admin accounts (should be Phion staff only)
  select 1 as o, 'A_PLATFORM_ADMINS' as step, jsonb_build_object('email', u.email, 'tenant_id', p.tenant_id, 'created_at', p.created_at) as detail
  from public.user_profiles p join auth.users u on u.id = p.id
  where lower(coalesce(p.role,'')) = 'platform_admin'
  union all
  -- B) invites carrying owner / platform_admin (fix expires the open ones)
  select 2, 'B_RISKY_INVITES', jsonb_build_object('tenant', t.code, 'role', i.role, 'created_at', i.created_at, 'expires_at', i.expires_at, 'use_count', i.use_count)
  from public.team_invites i left join public.tenants t on t.id = i.tenant_id
  where lower(coalesce(i.role,'')) in ('owner','platform_admin')
  union all
  -- C) non-admin users with phion/mpflemedia emails (they lose the old RPC bypass)
  select 3, 'C_EMAIL_BYPASS_USERS', jsonb_build_object('email', u.email, 'role', p.role, 'tenant', t.code)
  from public.user_profiles p join auth.users u on u.id = p.id left join public.tenants t on t.id = p.tenant_id
  where (u.email ilike '%phion%' or u.email ilike '%mpflemedia%') and lower(coalesce(p.role,'')) not in ('owner','admin','platform_admin')
  union all
  -- D) per-user module_override (check none were self-granted)
  select 4, 'D_MODULE_OVERRIDES', jsonb_build_object('email', u.email, 'role', p.role, 'tenant', t.code, 'override', p.module_override)
  from public.user_profiles p join auth.users u on u.id = p.id left join public.tenants t on t.id = p.tenant_id
  where p.module_override is not null and p.deleted_at is null
  union all
  -- E) tenants with 0 or 2+ owners
  select 5, 'E_OWNER_COUNT', jsonb_build_object('tenant', t.code, 'name', t.name, 'owners', count(p.id) filter (where lower(p.role)='owner' and p.deleted_at is null))
  from public.tenants t left join public.user_profiles p on p.tenant_id = t.id
  group by t.id having count(p.id) filter (where lower(p.role)='owner' and p.deleted_at is null) <> 1
  union all
  -- F) users whose role is missing from their tenant's Role Permissions (no modules)
  select 6, 'F_ROLE_NOT_IN_CONFIG', jsonb_build_object('email', u.email, 'role', p.role, 'tenant', t.code)
  from public.user_profiles p join auth.users u on u.id = p.id join public.tenants t on t.id = p.tenant_id
  where p.deleted_at is null and lower(coalesce(p.role,'')) not in ('owner','admin','platform_admin')
    and jsonb_typeof(t.config->'roles') = 'object' and (t.config->'roles') <> '{}'::jsonb
    and not exists (select 1 from jsonb_object_keys(t.config->'roles') k where lower(k) = lower(p.role) or lower(k) = replace(lower(p.role),' ','_'))
  union all
  -- G) tenants with no Role Permissions saved (server will now use the app's built-in defaults)
  select 7, 'G_NO_ROLES_CONFIG', jsonb_build_object('tenants', count(*))
  from public.tenants t where (t.config->'roles' is null or t.config->'roles' = '{}'::jsonb)
  union all
  -- H) WHO WILL SEE OTHER STAFF'S SALARY/BANK/IC after the fix (role has HR Employees / HR Payroll / Accounting / Vouchers)
  select 8, 'H_SEES_ALL_SALARIES', jsonb_build_object('tenant', t.code, 'role', k.key, 'modules', k.value)
  from public.tenants t, jsonb_each(case when jsonb_typeof(t.config->'roles')='object' then t.config->'roles' else '{}'::jsonb end) k
  where jsonb_typeof(k.value) = 'array' and k.value ?| array['hr_employees','hr_payroll','accounting','vouchers']
  union all
  -- I) users who are NOT HR/finance and have NO employee row with the same email → after the fix they cannot see their own payslip/salary
  select 9, 'I_NO_EMAIL_MATCH', jsonb_build_object('email', u.email, 'name', p.full_name, 'role', p.role, 'tenant', t.code)
  from public.user_profiles p join auth.users u on u.id = p.id join public.tenants t on t.id = p.tenant_id
  where p.deleted_at is null and lower(coalesce(p.role,'')) not in ('owner','admin','platform_admin')
    and not exists (select 1 from public.employees e where e.tenant_id = p.tenant_id and e.deleted_at is null and lower(trim(e.email)) = lower(trim(u.email)))
  union all
  -- J) employees columns: which will be masked (HR/finance or own row only), hidden (PIN) or stay open
  select 10, 'J_EMPLOYEE_COLUMNS', jsonb_build_object('column', c.column_name, 'type', c.data_type,
    'after_fix', case when c.column_name = 'pos_pin_hash' then 'hidden always'
      when c.column_name in ('basic_salary','fixed_allowance_1','fixed_allowance_2','fixed_allowance_3','ic_no','passport_no','dob','address','home_address',
        'emergency_address','epf_no','socso_no','eis_no','tax_no','income_tax_no','pcb_no','zakat_enabled','zakat_amount','epf_exempt','skip_employer_contrib',
        'hourly_rate','daily_rate','bank_name','bank_account_no','bank_account_name')
        or (c.column_name like '%salary%' and c.data_type in ('numeric','integer','bigint','double precision','real')) then 'HR/finance + own row'
      else 'open to tenant' end)
  from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'employees'
  union all
  -- K) non-SECURITY-DEFINER functions that read sensitive employees columns (would fail for app users after the column revoke)
  select 11, 'K_INVOKER_FUNCS_READING_SALARY', jsonb_build_object('function', p.proname)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and not p.prosecdef and p.prokind = 'f'
    and p.prosrc ~* 'employees' and p.prosrc ~* '(basic_salary|bank_account_no|ic_no|epf_no|socso_no|fixed_allowance|zakat_amount|pos_pin_hash)'
  union all
  -- L) views reading public.employees (they would bypass or break with the revoke)
  select 12, 'L_VIEWS_ON_EMPLOYEES', jsonb_build_object('view', v.view_name)
  from information_schema.view_table_usage v
  where v.table_schema = 'public' and v.table_name = 'employees' and v.view_schema = 'public'
  union all
  -- M) live policies on HR/finance tables + user_profiles/team_invites
  select 13, 'M_POLICIES', jsonb_build_object('table', tablename, 'policy', policyname, 'cmd', cmd, 'permissive', permissive, 'using', qual, 'check', with_check)
  from pg_policies
  where schemaname = 'public' and tablename in ('employees','payroll_records','salary_disbursement_batches','user_profiles','team_invites','tenants','audit_logs')
  union all
  -- N) triggers on user_profiles / team_invites / employees
  select 14, 'N_TRIGGERS', jsonb_build_object('table', event_object_table, 'trigger', trigger_name, 'timing', action_timing, 'event', event_manipulation)
  from information_schema.triggers where event_object_schema = 'public' and event_object_table in ('user_profiles','team_invites','employees')
  union all
  -- O) does employees_secure already exist? (expect: none before the fix)
  select 15, 'O_EMPLOYEES_SECURE_EXISTS', jsonb_build_object('exists', to_regclass('public.employees_secure') is not null)
) d order by o, step;
