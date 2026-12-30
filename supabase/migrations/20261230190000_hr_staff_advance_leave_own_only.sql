-- HR Advance + Leave: role 'staff' sees and applies only for their own employee record.
-- Staff = user_profiles.role = 'staff'. Other roles (owner, admin, manager, hr, accountant, platform_admin, ...) unchanged.
-- Employee link (reliable only, never by name): employees.email = login email (auth.users.email), same tenant,
-- and only when exactly one live employee matches. (employees has no user_id column.)
-- Idempotent. No pgcrypto.

-- 1) Employee row of the caller, by email only, unique match, same tenant.
create or replace function public.hr_caller_employee_id()
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tenant uuid;
  v_email text;
  v_id uuid;
  v_n int;
begin
  select up.tenant_id, lower(trim(coalesce(u.email, '')))
    into v_tenant, v_email
  from public.user_profiles up
  join auth.users u on u.id = up.id
  where up.id = auth.uid() and up.deleted_at is null
  limit 1;
  if v_tenant is null or v_email = '' then
    return null;
  end if;
  select count(*), (array_agg(e.id))[1] into v_n, v_id
  from public.employees e
  where e.tenant_id = v_tenant
    and e.deleted_at is null
    and lower(trim(coalesce(e.email, ''))) = v_email;
  if v_n = 1 then return v_id; end if;
  return null;
end;
$$;

revoke all on function public.hr_caller_employee_id() from public, anon;
grant execute on function public.hr_caller_employee_id() to authenticated;

-- 2) my_employee_row: staff no longer fall back to name matching (email only). Other roles unchanged.
create or replace function public.my_employee_row()
returns setof public.employees
language sql
stable
security definer
set search_path = public
as $$
  select e.*
  from public.employees e
  where e.deleted_at is null
    and e.tenant_id = (select tenant_id from public.user_profiles where id = auth.uid())
    and (
      (
        e.email is not null
        and length(trim(e.email)) > 0
        and lower(trim(e.email)) = lower(trim(coalesce(auth.jwt() ->> 'email', '')))
      )
      or (
        not public.sc_caller_is_staff()
        and e.name is not null
        and lower(trim(e.name)) = lower(trim(coalesce(
          (select full_name from public.user_profiles where id = auth.uid()),
          ''
        )))
      )
    )
  limit 5;
$$;

-- 3) cash_advances: staff = own rows, select + insert only.
drop policy if exists cash_advances_staff_own_select on public.cash_advances;
create policy cash_advances_staff_own_select on public.cash_advances
  as restrictive for select to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or employee_id = (select public.hr_caller_employee_id())
  );

drop policy if exists cash_advances_staff_own_insert on public.cash_advances;
create policy cash_advances_staff_own_insert on public.cash_advances
  as restrictive for insert to authenticated
  with check (
    (select not public.sc_caller_is_staff())
    or (
      employee_id = (select public.hr_caller_employee_id())
      and coalesce(status, 'pending') = 'pending'
      and approved_by is null
      and disbursed_at is null
      and coalesce(outstanding_amount, 0) = 0
    )
  );

drop policy if exists cash_advances_staff_no_update on public.cash_advances;
create policy cash_advances_staff_no_update on public.cash_advances
  as restrictive for update to authenticated
  using ((select not public.sc_caller_is_staff()))
  with check ((select not public.sc_caller_is_staff()));

drop policy if exists cash_advances_staff_no_delete on public.cash_advances;
create policy cash_advances_staff_no_delete on public.cash_advances
  as restrictive for delete to authenticated
  using ((select not public.sc_caller_is_staff()));

-- 4) Staff insert on cash_advances is forced to a clean pending request.
create or replace function public.hr_staff_advance_force_pending()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null and public.sc_caller_is_staff() then
    new.status := 'pending';
    new.approved_by := null;
    new.disbursed_at := null;
    new.outstanding_amount := 0;
    new.requested_by := auth.uid();
    new.deleted_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_hr_staff_advance_force_pending on public.cash_advances;
create trigger trg_hr_staff_advance_force_pending
  before insert on public.cash_advances
  for each row execute function public.hr_staff_advance_force_pending();

-- 5) leave_requests: staff = own rows. Update only allowed on own pending rows and only while they stay
--    pending (needed by the half-day follow-up save); approving / rejecting stays blocked by leave__guard.
drop policy if exists leave_requests_staff_own_select on public.leave_requests;
create policy leave_requests_staff_own_select on public.leave_requests
  as restrictive for select to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or employee_id = (select public.hr_caller_employee_id())
  );

drop policy if exists leave_requests_staff_own_insert on public.leave_requests;
create policy leave_requests_staff_own_insert on public.leave_requests
  as restrictive for insert to authenticated
  with check (
    (select not public.sc_caller_is_staff())
    or (
      employee_id = (select public.hr_caller_employee_id())
      and coalesce(status, 'pending') = 'pending'
      and approved_by is null
    )
  );

drop policy if exists leave_requests_staff_own_update on public.leave_requests;
create policy leave_requests_staff_own_update on public.leave_requests
  as restrictive for update to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or (
      employee_id = (select public.hr_caller_employee_id())
      and coalesce(status, 'pending') = 'pending'
    )
  )
  with check (
    (select not public.sc_caller_is_staff())
    or (
      employee_id = (select public.hr_caller_employee_id())
      and coalesce(status, 'pending') = 'pending'
      and approved_by is null
      and deleted_at is null
    )
  );

drop policy if exists leave_requests_staff_no_delete on public.leave_requests;
create policy leave_requests_staff_no_delete on public.leave_requests
  as restrictive for delete to authenticated
  using ((select not public.sc_caller_is_staff()));

-- 6) Staff insert on leave_requests is forced to pending.
create or replace function public.hr_staff_leave_force_pending()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null and public.sc_caller_is_staff() then
    new.status := 'pending';
    new.approved_by := null;
    new.deleted_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_hr_staff_leave_force_pending on public.leave_requests;
create trigger trg_hr_staff_leave_force_pending
  before insert on public.leave_requests
  for each row execute function public.hr_staff_leave_force_pending();
