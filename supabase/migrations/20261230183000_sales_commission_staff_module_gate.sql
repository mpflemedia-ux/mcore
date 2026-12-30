-- Sales Commission staff own-only, part 2: a staff login whose modules do not include
-- Sales Commission (sales_commission or a child key sc_rules / sc_ledger / sc_leaderboard / sc_achievements)
-- sees no commission rows, badges or rules at all. Module list = get_my_role_modules()
-- (module_override, else tenant role config, else defaults), same source the app uses.
-- Idempotent. No pgcrypto.

create or replace function public.sc_caller_has_commission_module()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.get_my_role_modules(), array[]::text[])
    && array['*', 'sales_commission', 'sc_rules', 'sc_ledger', 'sc_leaderboard', 'sc_achievements']::text[];
$$;

revoke all on function public.sc_caller_has_commission_module() from public, anon;
grant execute on function public.sc_caller_has_commission_module() to authenticated;

drop policy if exists sales_commissions_staff_own_select on public.sales_commissions;
create policy sales_commissions_staff_own_select on public.sales_commissions
  as restrictive for select to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or (
      (select public.sc_caller_has_commission_module())
      and sales_person_id = (select public.sc_caller_employee_id())
    )
  );

drop policy if exists sales_achievements_staff_own_select on public.sales_achievements;
create policy sales_achievements_staff_own_select on public.sales_achievements
  as restrictive for select to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or (
      (select public.sc_caller_has_commission_module())
      and sales_person_id = (select public.sc_caller_employee_id())
    )
  );

drop policy if exists sales_commission_rules_staff_module_select on public.sales_commission_rules;
create policy sales_commission_rules_staff_module_select on public.sales_commission_rules
  as restrictive for select to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or (select public.sc_caller_has_commission_module())
  );
