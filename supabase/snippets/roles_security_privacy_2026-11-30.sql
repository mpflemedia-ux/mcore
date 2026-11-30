-- M-Core: Roles & permissions security pack + employee salary/bank/IC privacy (2026-11-30)
-- WRITE-ONLY — run manually in Supabase SQL Editor. Idempotent (safe to re-run). One transaction.
-- RUN ORDER: (1) app commit 7c33cef + sw mcore-shell-v108 is live and phones opened the app once (old cached app cannot read
--            employees after the column revoke); (2) run roles_security_privacy_diag_2026-11-30.sql and review; (3) run THIS file.
-- Builds on 4dcdd2d (user_profiles_guard_role — replaced, same name) and cf9c2ae (audit_role_change — untouched, still logs).
-- platform_admin keeps full access everywhere. New employees columns later? run: select public.employees_secure_refresh();
begin;

-- ═════ 1) No more email-name bypass ('%phion%' / '%mpflemedia%') in 3 RPCs ═════
create or replace function public.merge_tenant_config(p_tenant_id uuid, p_patch jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  caller_tenant_id uuid; caller_role text; result jsonb;
begin
  select tenant_id, lower(coalesce(role, '')) into caller_tenant_id, caller_role
  from public.user_profiles where id = auth.uid() and deleted_at is null;
  if caller_role = 'platform_admin' then
    null; -- any tenant
  elsif caller_tenant_id is null or caller_tenant_id <> p_tenant_id then
    raise exception 'Not authorized to modify this tenant''s config' using errcode = '42501';
  elsif caller_role not in ('owner', 'admin') then
    raise exception 'Only owner/admin can modify tenant config' using errcode = '42501';
  end if;
  if p_patch ? 'books_lock_date' and p_patch->>'books_lock_date' is not null then
    begin
      perform (p_patch->>'books_lock_date')::date;
    exception when others then
      raise exception 'Invalid books_lock_date: % is not a valid date', p_patch->>'books_lock_date' using errcode = '22007';
    end;
  end if;
  update public.tenants set config = coalesce(config, '{}'::jsonb) || p_patch
  where id = p_tenant_id returning config into result;
  return result;
end; $$;
grant execute on function public.merge_tenant_config(uuid, jsonb) to authenticated;

create or replace function public.set_employee_pos_pin(p_employee_id uuid, p_pin text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  caller_tenant_id uuid; caller_role text; emp_tenant_id uuid;
begin
  select tenant_id, lower(coalesce(role, '')) into caller_tenant_id, caller_role
  from public.user_profiles where id = auth.uid() and deleted_at is null;
  if caller_role not in ('owner', 'admin', 'platform_admin') then
    raise exception 'Only owner/admin can set a staff PIN' using errcode = '42501';
  end if;
  select tenant_id into emp_tenant_id from public.employees where id = p_employee_id;
  if emp_tenant_id is null or (caller_role <> 'platform_admin' and emp_tenant_id is distinct from caller_tenant_id) then
    raise exception 'Employee not found in this tenant' using errcode = '42501';
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4,6}$' then
    raise exception 'PIN must be 4-6 digits' using errcode = '22023';
  end if;
  update public.employees set pos_pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf')) where id = p_employee_id;
end; $$;
grant execute on function public.set_employee_pos_pin(uuid, text) to authenticated;

create or replace function public.update_tenant_company_profile(p_tenant_id uuid, p_profile jsonb)
returns public.tenants language plpgsql security definer set search_path = public as $$
declare
  caller_role text; caller_tid uuid; result public.tenants;
begin
  if p_tenant_id is null then raise exception 'tenant id required' using errcode = '22023'; end if;
  if p_profile is null or jsonb_typeof(p_profile) <> 'object' then raise exception 'profile object required' using errcode = '22023'; end if;
  select lower(coalesce(up.role, '')), up.tenant_id into caller_role, caller_tid
  from public.user_profiles up where up.id = auth.uid() and up.deleted_at is null;
  if caller_role = 'platform_admin' then
    null; -- any tenant
  elsif caller_role in ('owner', 'admin') and caller_tid is not null and caller_tid = p_tenant_id then
    null; -- own tenant
  else
    raise exception 'Only owner/admin can update company profile' using errcode = '42501';
  end if;
  update public.tenants set
    name = coalesce(nullif(trim(p_profile->>'name'), ''), name),
    logo_url = case when p_profile ? 'logo_url' then nullif(p_profile->>'logo_url','') else logo_url end,
    payment_qr_url = case when p_profile ? 'payment_qr_url' then nullif(p_profile->>'payment_qr_url','') else payment_qr_url end,
    ssm_no = case when p_profile ? 'ssm_no' then nullif(p_profile->>'ssm_no','') else ssm_no end,
    incorporation_date = case
      when p_profile ? 'incorporation_date' and nullif(p_profile->>'incorporation_date','') is not null then (p_profile->>'incorporation_date')::date
      when p_profile ? 'incorporation_date' then null else incorporation_date end,
    address = case when p_profile ? 'address' then nullif(p_profile->>'address','') else address end,
    address_line2 = case when p_profile ? 'address_line2' then nullif(p_profile->>'address_line2','') else address_line2 end,
    city = case when p_profile ? 'city' then coalesce(p_profile->>'city','') else city end,
    postcode = case when p_profile ? 'postcode' then coalesce(p_profile->>'postcode','') else postcode end,
    state = case when p_profile ? 'state' then coalesce(p_profile->>'state','') else state end,
    country = case when p_profile ? 'country' then nullif(p_profile->>'country','') else country end,
    email = case when p_profile ? 'email' then coalesce(p_profile->>'email','') else email end,
    phone = case when p_profile ? 'phone' then coalesce(p_profile->>'phone','') else phone end,
    fax = case when p_profile ? 'fax' then nullif(p_profile->>'fax','') else fax end,
    website = case when p_profile ? 'website' then nullif(p_profile->>'website','') else website end,
    bank_name = case when p_profile ? 'bank_name' then nullif(p_profile->>'bank_name','') else bank_name end,
    account_number = case when p_profile ? 'account_number' then nullif(p_profile->>'account_number','') else account_number end,
    account_name = case when p_profile ? 'account_name' then nullif(p_profile->>'account_name','') else account_name end,
    sst_gst_no = case when p_profile ? 'sst_gst_no' then nullif(p_profile->>'sst_gst_no','') else sst_gst_no end,
    tax_type = case when p_profile ? 'tax_type' then nullif(p_profile->>'tax_type','') else tax_type end,
    currency = case when p_profile ? 'currency' then coalesce(nullif(p_profile->>'currency',''), 'MYR') else currency end,
    invoice_terms = case when p_profile ? 'invoice_terms' then nullif(p_profile->>'invoice_terms','') else invoice_terms end,
    updated_at = now()
  where id = p_tenant_id
  returning * into result;
  if result.id is null then raise exception 'Tenant not found' using errcode = 'P0002'; end if;
  return result;
end; $$;
grant execute on function public.update_tenant_company_profile(uuid, jsonb) to authenticated;

-- ═════ 2) Invites can never carry owner / platform_admin; expire any open ones ═════
create or replace function public.team_invites_guard_role()
returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  if lower(coalesce(new.role, '')) = 'platform_admin' and auth.uid() is not null and not public.is_platform_admin() then
    raise exception 'Invite role platform_admin not allowed' using errcode = '42501';
  end if;
  if lower(coalesce(new.role, '')) = 'owner' and auth.uid() is not null then
    raise exception 'Invite role owner not allowed — invite as admin, then the owner transfers in Admin → Team' using errcode = '42501';
  end if;
  if lower(coalesce(new.role, '')) = 'admin' and auth.uid() is not null and not public.is_platform_admin()
     and not exists (select 1 from public.user_profiles p where p.id = auth.uid()
                     and lower(coalesce(p.role, '')) in ('owner', 'admin') and p.tenant_id = new.tenant_id) then
    raise exception 'Only the Owner or an Admin can invite an Admin' using errcode = '42501';
  end if;
  return new;
end; $fn$;
drop trigger if exists trg_team_invites_guard_role on public.team_invites;
create trigger trg_team_invites_guard_role before insert or update of role on public.team_invites
  for each row execute function public.team_invites_guard_role();

update public.team_invites set expires_at = now()
where lower(coalesce(role, '')) in ('platform_admin', 'owner') and (expires_at is null or expires_at > now());

-- ═════ 3) user_profiles guard (replaces 4dcdd2d's user_profiles_guard_role, same name) ═════
--  • platform_admin only granted from SQL Editor / service role or by a platform_admin — also on invite join/revive
--  • staff cannot change their own role, tenant or module_override; owner/admin of the same tenant can
--  • only the Owner changes or grants Owner; the last Owner cannot be demoted
--  audit_role_change (AFTER UPDATE) is untouched.
drop trigger if exists trg_user_profiles_guard_pa on public.user_profiles;
drop function if exists public.user_profiles_guard_pa();
create or replace function public.user_profiles_guard_role()
returns trigger language plpgsql security invoker set search_path = public as $fn$
declare
  me public.user_profiles%rowtype;
  me_role text;
  caller_is_api boolean := current_user in ('authenticated', 'anon');
begin
  if lower(coalesce(new.role, '')) = 'platform_admin'
     and (tg_op = 'INSERT' or lower(coalesce(old.role, '')) <> 'platform_admin')
     and auth.uid() is not null and not public.is_platform_admin() then
    raise exception 'Only platform admin can grant platform_admin' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then return new; end if;
  if new.role is not distinct from old.role
     and new.tenant_id is not distinct from old.tenant_id
     and new.module_override is not distinct from old.module_override then
    return new;
  end if;
  -- SQL Editor / service role / trusted SECURITY DEFINER RPCs (invite revive, PA tools)
  if auth.uid() is null or not caller_is_api then return new; end if;
  select * into me from public.user_profiles where id = auth.uid();
  me_role := lower(coalesce(me.role, ''));
  if me_role = 'platform_admin' then return new; end if;
  if new.tenant_id is distinct from old.tenant_id then
    raise exception 'Tenant cannot be changed here' using errcode = '42501';
  end if;
  if me.id is null or me.deleted_at is not null or me.tenant_id is distinct from old.tenant_id
     or me_role not in ('owner', 'admin') then
    raise exception 'Only owner/admin can change roles or module access' using errcode = '42501';
  end if;
  if new.role is distinct from old.role
     and (lower(coalesce(old.role, '')) = 'owner' or lower(coalesce(new.role, '')) = 'owner')
     and me_role <> 'owner' then
    raise exception 'Only the owner can change or grant the Owner role' using errcode = '42501';
  end if;
  if lower(coalesce(old.role, '')) = 'owner' and lower(coalesce(new.role, '')) <> 'owner'
     and not exists (select 1 from public.user_profiles o where o.tenant_id = old.tenant_id and o.id <> old.id
                     and lower(coalesce(o.role, '')) = 'owner' and o.deleted_at is null) then
    raise exception 'The last owner cannot be demoted — make someone else Owner first' using errcode = '42501';
  end if;
  return new;
end; $fn$;
drop trigger if exists trg_user_profiles_guard_role on public.user_profiles;
create trigger trg_user_profiles_guard_role
  before insert or update of role, tenant_id, module_override on public.user_profiles
  for each row execute function public.user_profiles_guard_role();

-- ═════ 4) Server role modules = app canAccess() (built-in defaults when tenant has no Role Permissions saved) ═════
create or replace function public.get_my_role_modules()
returns text[] language plpgsql stable security definer set search_path = public as $fn$
declare
  r text; ov jsonb; tid uuid; roles jsonb; cfg jsonb; mods text[];
begin
  select lower(trim(coalesce(role, ''))), module_override, tenant_id into r, ov, tid
  from public.user_profiles where id = auth.uid() and deleted_at is null;
  if r is null or r = '' then return array[]::text[]; end if;
  if r in ('owner', 'admin', 'platform_admin') then return array['*']::text[]; end if;
  if ov is not null and jsonb_typeof(ov) = 'array' then
    select coalesce(array_agg(x), array[]::text[]) into mods from jsonb_array_elements_text(ov) t(x);
    return mods;
  end if;
  select case when jsonb_typeof(t.config->'roles') = 'object' then t.config->'roles' else '{}'::jsonb end
    into roles from public.tenants t where t.id = tid;
  roles := coalesce(roles, '{}'::jsonb);
  select e.v into cfg from jsonb_each(roles) e(k, v)
   where lower(e.k) = r or lower(e.k) = replace(r, ' ', '_') limit 1;
  if cfg is not null and jsonb_typeof(cfg) = 'array' then
    select coalesce(array_agg(x), array[]::text[]) into mods from jsonb_array_elements_text(cfg) t(x);
    return mods;
  end if;
  if roles <> '{}'::jsonb then return array[]::text[]; end if; -- tenant has Role Permissions but not this role → nothing
  return case replace(r, ' ', '_')
    when 'manager' then array['crm','sales','pos','sales_commission','sales_academy','inventory','logistics','purchasing','production','hr_attendance','hr_employees','hr_payroll','hr_recruit','accounting','vouchers','reports']
    when 'accountant' then array['accounting','vouchers','reports','purchasing','sales','crm','sales_academy']
    when 'cashier' then array['pos','sales']
    when 'staff' then array['hr_attendance','sales_academy']
    else array[]::text[] end;
end; $fn$;
revoke all on function public.get_my_role_modules() from public;
grant execute on function public.get_my_role_modules() to authenticated;

-- ═════ 5) Employees: only owner/admin/HR (HR Employees or HR Payroll) can add or edit staff records ═════
-- Module check used below. Own helper (live DB has no has_module()); mirrors app canAccess via get_my_role_modules().
create or replace function public.emp__has_module(p_module text)
returns boolean language plpgsql stable security definer set search_path = public as $fn$
declare mods text[]; m text := lower(trim(coalesce(p_module, '')));
begin
  if m = '' then return false; end if;
  mods := coalesce(public.get_my_role_modules(), array[]::text[]);
  if mods @> array['*']::text[] or m = any(mods) then return true; end if;
  if m like 'hr\_%' and 'hr' = any(mods) then return true; end if;
  return false;
end; $fn$;
revoke all on function public.emp__has_module(text) from public, anon;
grant execute on function public.emp__has_module(text) to authenticated;

drop policy if exists employees_insert_tenant on public.employees;
create policy employees_insert_tenant on public.employees for insert to authenticated
  with check (tenant_id = public.get_my_tenant_id() and (public.emp__has_module('hr_employees') or public.emp__has_module('hr_payroll')));
drop policy if exists employees_update_tenant on public.employees;
create policy employees_update_tenant on public.employees for update to authenticated
  using (tenant_id = public.get_my_tenant_id() and (public.emp__has_module('hr_employees') or public.emp__has_module('hr_payroll')))
  with check (tenant_id = public.get_my_tenant_id() and (public.emp__has_module('hr_employees') or public.emp__has_module('hr_payroll')));

-- ═════ 6) Salary / bank / IC privacy (Phase 2) ═════
-- Can see everyone's salary/bank/IC: owner, admin, platform_admin, or a role with HR Employees, HR Payroll,
-- Accounting or Payment Vouchers (they run payroll / pay staff). Everyone else: only their OWN record
-- (login email = employee email). POS PIN hash: never readable.
create or replace function public.emp__access_level()
returns int language plpgsql stable security definer set search_path = public as $fn$
begin
  if auth.uid() is null then return 0; end if;
  if public.is_platform_admin() or public.emp__has_module('hr_employees') or public.emp__has_module('hr_payroll')
     or public.emp__has_module('accounting') or public.emp__has_module('vouchers') then return 1; end if;
  return 0;
end; $fn$;
create or replace function public.emp__my_email()
returns text language sql stable security definer set search_path = public as $fn$
  select nullif(lower(trim(u.email)), '') from auth.users u where u.id = auth.uid()
$fn$;
create or replace function public.emp__my_ids()
returns uuid[] language sql stable security definer set search_path = public as $fn$
  select coalesce(array_agg(e.id), array[]::uuid[]) from public.employees e
  where e.tenant_id = public.get_my_tenant_id() and e.email is not null
    and lower(trim(e.email)) = public.emp__my_email()
$fn$;
revoke all on function public.emp__access_level(), public.emp__my_email(), public.emp__my_ids() from public, anon;
grant execute on function public.emp__access_level(), public.emp__my_email(), public.emp__my_ids() to authenticated;

-- Rebuilds view employees_secure (same columns as employees, sensitive ones masked) and the column grants.
-- Re-run  select public.employees_secure_refresh();  after adding a new column to employees.
create or replace function public.employees_secure_refresh()
returns text language plpgsql security definer set search_path = public as $fn$
declare
  hr_cols text[] := array['basic_salary','fixed_allowance_1','fixed_allowance_2','fixed_allowance_3','ic_no','passport_no','dob',
    'address','home_address','emergency_address','epf_no','socso_no','eis_no','tax_no','income_tax_no','pcb_no','zakat_enabled','zakat_amount',
    'epf_exempt','skip_employer_contrib','hourly_rate','daily_rate','bank_name','bank_account_no','bank_account_name'];
  never_cols text[] := array['pos_pin_hash'];
  c record; sel text[] := array[]::text[]; safe text[] := array[]::text[];
  own text := '(e.email is not null and lower(trim(e.email)) = (select public.emp__my_email()))';
begin
  for c in select column_name, data_type from information_schema.columns
           where table_schema = 'public' and table_name = 'employees' order by ordinal_position loop
    if c.column_name = any(never_cols) then
      sel := sel || format('case when false then e.%1$I end as %1$I', c.column_name);
    elsif c.column_name = any(hr_cols) or (c.column_name ilike '%salary%' and c.data_type in ('numeric','integer','bigint','double precision','real')) then
      sel := sel || format('case when (select public.emp__access_level()) >= 1 or %2$s then e.%1$I end as %1$I', c.column_name, own);
    else
      sel := sel || format('e.%I', c.column_name);
      safe := safe || format('%I', c.column_name);
    end if;
  end loop;
  if array_length(sel, 1) is null then return 'employees table not found'; end if;
  execute 'drop view if exists public.employees_secure';
  execute 'create view public.employees_secure with (security_barrier = true) as select ' || array_to_string(sel, ', ')
       || ' from public.employees e where e.tenant_id = public.get_my_tenant_id() or public.is_platform_admin()';
  execute 'revoke all on public.employees_secure from public, anon';
  execute 'grant select on public.employees_secure to authenticated';
  execute 'grant select on public.employees_secure to service_role';
  -- API: plain table keeps every non-sensitive column; sensitive ones only via the view (or SECURITY DEFINER RPCs)
  execute 'revoke select on public.employees from anon, authenticated';
  execute 'grant select (' || array_to_string(safe, ', ') || ') on public.employees to authenticated';
  perform pg_notify('pgrst', 'reload schema');
  return 'employees_secure: ' || array_length(sel, 1) || ' columns, ' || (array_length(sel, 1) - array_length(safe, 1)) || ' masked';
end; $fn$;
revoke all on function public.employees_secure_refresh() from public, anon, authenticated;
select public.employees_secure_refresh();

-- payroll_records: HR/finance roles see all; everyone else only their own payslips (login email = employee email)
do $$
begin
  if exists (select 1 from information_schema.columns where table_schema='public' and table_name='payroll_records' and column_name='employee_id') then
    execute 'alter table public.payroll_records enable row level security';
    execute 'drop policy if exists payroll_records_hr_or_self on public.payroll_records';
    execute 'create policy payroll_records_hr_or_self on public.payroll_records as restrictive for select to authenticated using ('
         || '(select public.emp__access_level()) >= 1 or employee_id in (select unnest(public.emp__my_ids())))';
  end if;
end $$;

-- ═════ 7) System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage, pr_url)
select v.title, v.descr, v.mod, 'completed', 'https://github.com/mpflemedia-ux/mcore/commit/7c33cef9ce2d199a8c52d1571d3131028e941e68'
from (values
  ('Security: roles & permissions hardening',
   'Removed email-name bypass from merge_tenant_config / set_employee_pos_pin / update_tenant_company_profile (platform_admin role keeps access). Invites can no longer carry owner/platform_admin (open ones expired). platform_admin can only be granted by SQL Editor or a platform_admin (incl. invite join/revive). Staff cannot change own role/tenant/module_override; only Owner changes/grants Owner; last owner protected. Server role modules use the same defaults as the app. Employees add/edit limited to owner/admin/HR modules.',
   'admin'),
  ('Security: employee salary / bank / IC privacy',
   'employees_secure view masks salary, allowances, IC, EPF/SOCSO, zakat, address/DOB and bank details — visible only to owner/admin/platform_admin and roles with HR Employees, HR Payroll, Accounting or Payment Vouchers; staff always see their own record (login email = employee email); POS PIN hash never readable. Plain-table SELECT on those columns revoked from the API. App reads employees through the view automatically (emp-secure.js) and falls back if the SQL is not run yet. payroll_records: HR/finance see all, staff only their own.',
   'hr'),
  ('Dashboard + Role Permissions polish',
   'P&L, sales trend, health, top customers and finance KPI cards only for Owner/Admin or roles with Reports/Accounting. Payroll KPI only for HR payroll. HR invite-to-team lists custom roles. Select all ticks child modules + Planner. Role names escaped/sanitised. Data backup and fraud scan check owner/admin. Role Permissions editor reads the real module list (fix for cf9c2ae).',
   'admin')
) as v(title, descr, mod)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.title);

commit;
