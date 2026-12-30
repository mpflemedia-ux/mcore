-- Sales Commission: role 'staff' sees only their own commission data, and cannot write commission rules.
-- Staff = user_profiles.role = 'staff' (module_override does not change the role).
-- Sales person link: employees has no user_id column. The app links a login to an employee by
-- employees.email = login email (same tenant), falling back to employees.name = user_profiles.full_name.
-- Same rule here. Idempotent. No pgcrypto.

-- 1) Is the caller a staff-role user?
create or replace function public.sc_caller_is_staff()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_profiles up
    where up.id = auth.uid()
      and up.deleted_at is null
      and lower(coalesce(up.role, '')) = 'staff'
  );
$$;

-- 2) Employee row of the caller (email first, then exact full name; only when the match is unique).
create or replace function public.sc_caller_employee_id()
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tenant uuid;
  v_email text;
  v_name text;
  v_id uuid;
  v_n int;
begin
  select up.tenant_id, lower(trim(coalesce(u.email, ''))), lower(trim(coalesce(up.full_name, '')))
    into v_tenant, v_email, v_name
  from public.user_profiles up
  join auth.users u on u.id = up.id
  where up.id = auth.uid() and up.deleted_at is null
  limit 1;
  if v_tenant is null then
    return null;
  end if;
  if v_email <> '' then
    select count(*), (array_agg(e.id))[1] into v_n, v_id
    from public.employees e
    where e.tenant_id = v_tenant
      and e.deleted_at is null
      and lower(trim(coalesce(e.email, ''))) = v_email;
    if v_n = 1 then return v_id; end if;
    if v_n > 1 then return null; end if;
  end if;
  if v_name <> '' then
    select count(*), (array_agg(e.id))[1] into v_n, v_id
    from public.employees e
    where e.tenant_id = v_tenant
      and e.deleted_at is null
      and lower(trim(coalesce(e.name, ''))) = v_name;
    if v_n = 1 then return v_id; end if;
  end if;
  return null;
end;
$$;

revoke all on function public.sc_caller_is_staff() from public, anon;
revoke all on function public.sc_caller_employee_id() from public, anon;
grant execute on function public.sc_caller_is_staff() to authenticated;
grant execute on function public.sc_caller_employee_id() to authenticated;

-- 3) Restrictive SELECT: staff only see rows whose sales person is themselves.
--    Other roles (owner, admin, platform_admin, manager, ...) are unchanged.
drop policy if exists sales_commissions_staff_own_select on public.sales_commissions;
create policy sales_commissions_staff_own_select on public.sales_commissions
  as restrictive for select to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or sales_person_id = (select public.sc_caller_employee_id())
  );

drop policy if exists sales_achievements_staff_own_select on public.sales_achievements;
create policy sales_achievements_staff_own_select on public.sales_achievements
  as restrictive for select to authenticated
  using (
    (select not public.sc_caller_is_staff())
    or sales_person_id = (select public.sc_caller_employee_id())
  );

-- 4) Staff cannot insert / update / delete commission rows or badges directly.
--    Invoice / POS capture done by a staff login goes through sc_capture_commission_for_sale() below.
drop policy if exists sales_commissions_staff_no_insert on public.sales_commissions;
create policy sales_commissions_staff_no_insert on public.sales_commissions
  as restrictive for insert to authenticated
  with check ((select not public.sc_caller_is_staff()));

drop policy if exists sales_commissions_staff_no_update on public.sales_commissions;
create policy sales_commissions_staff_no_update on public.sales_commissions
  as restrictive for update to authenticated
  using ((select not public.sc_caller_is_staff()))
  with check ((select not public.sc_caller_is_staff()));

drop policy if exists sales_commissions_staff_no_delete on public.sales_commissions;
create policy sales_commissions_staff_no_delete on public.sales_commissions
  as restrictive for delete to authenticated
  using ((select not public.sc_caller_is_staff()));

drop policy if exists sales_achievements_staff_no_insert on public.sales_achievements;
create policy sales_achievements_staff_no_insert on public.sales_achievements
  as restrictive for insert to authenticated
  with check ((select not public.sc_caller_is_staff()));

drop policy if exists sales_achievements_staff_no_update on public.sales_achievements;
create policy sales_achievements_staff_no_update on public.sales_achievements
  as restrictive for update to authenticated
  using ((select not public.sc_caller_is_staff()))
  with check ((select not public.sc_caller_is_staff()));

drop policy if exists sales_achievements_staff_no_delete on public.sales_achievements;
create policy sales_achievements_staff_no_delete on public.sales_achievements
  as restrictive for delete to authenticated
  using ((select not public.sc_caller_is_staff()));

-- 5) Staff cannot write commission rules (read stays tenant-wide: capture needs the rates).
drop policy if exists sales_commission_rules_staff_no_insert on public.sales_commission_rules;
create policy sales_commission_rules_staff_no_insert on public.sales_commission_rules
  as restrictive for insert to authenticated
  with check ((select not public.sc_caller_is_staff()));

drop policy if exists sales_commission_rules_staff_no_update on public.sales_commission_rules;
create policy sales_commission_rules_staff_no_update on public.sales_commission_rules
  as restrictive for update to authenticated
  using ((select not public.sc_caller_is_staff()))
  with check ((select not public.sc_caller_is_staff()));

drop policy if exists sales_commission_rules_staff_no_delete on public.sales_commission_rules;
create policy sales_commission_rules_staff_no_delete on public.sales_commission_rules
  as restrictive for delete to authenticated
  using ((select not public.sc_caller_is_staff()));

-- 6) Server-side commission capture, same logic as _commissionCaptureForSale() + _checkAchievements().
--    Used for staff logins (e.g. NURBEL82 staff have POS), whose direct writes are blocked above.
create or replace function public.sc_capture_commission_for_sale(p_source_type text, p_source_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tenant uuid;
  v_sp uuid;
  v_channel text;
  v_status text;
  v_month int;
  v_year int;
  v_pmonth int;
  v_pyear int;
  v_tiers jsonb;
  v_bronze numeric;
  v_silver numeric;
  v_gold numeric;
  v_platinum numeric;
  v_total numeric;
  v_sales int;
  v_streak boolean;
  v_i int;
  v_m int;
  v_y int;
  v_badge text;
  v_badges text[] := '{}';
begin
  if auth.uid() is null or p_source_id is null then return; end if;
  if p_source_type not in ('invoice', 'pos') then return; end if;

  select up.tenant_id into v_tenant
  from public.user_profiles up
  where up.id = auth.uid() and up.deleted_at is null
  limit 1;
  if v_tenant is null then return; end if;

  if p_source_type = 'invoice' then
    select i.sales_person_id, coalesce(i.channel, 'retail'), i.status
      into v_sp, v_channel, v_status
    from public.invoices i
    where i.id = p_source_id and i.tenant_id = v_tenant and i.deleted_at is null;
    if v_status is distinct from 'paid' then return; end if;
  else
    select p.sales_person_id, coalesce(p.channel, 'retail'), p.status
      into v_sp, v_channel, v_status
    from public.pos_transactions p
    where p.id = p_source_id and p.tenant_id = v_tenant;
  end if;
  if v_sp is null then return; end if;

  -- Probation: no commission unless allowed (same as employee-probation.js wrapper).
  if exists (
    select 1 from public.employees e
    where e.id = v_sp and e.tenant_id = v_tenant
      and e.employment_status = 'probation'
      and not coalesce(e.allow_sales_commission_during_probation, false)
  ) then
    return;
  end if;

  -- Clear this sale's prior rows (invoice items are re-created on every edit).
  update public.sales_commissions
     set deleted_at = now()
   where tenant_id = v_tenant
     and source_type = p_source_type
     and source_id = p_source_id
     and deleted_at is null;

  v_month := extract(month from (now() at time zone 'Asia/Kuala_Lumpur'))::int;
  v_year := extract(year from (now() at time zone 'Asia/Kuala_Lumpur'))::int;
  if v_month = 12 then v_pmonth := 1; v_pyear := v_year + 1;
  else v_pmonth := v_month + 1; v_pyear := v_year; end if;

  insert into public.sales_commissions (
    tenant_id, sales_person_id, source_type, source_id, source_item_id, product_id, channel,
    sale_amount, rate_applied, commission_amount, earned_month, earned_year, payout_month, payout_year, status
  )
  select v_tenant, v_sp, p_source_type, p_source_id, it.id, it.product_id, v_channel,
         coalesce(it.line_total, 0), r.rate_percent,
         round(coalesce(it.line_total, 0) * r.rate_percent / 100, 2),
         v_month, v_year, v_pmonth, v_pyear, 'confirmed'
  from (
    select ii.id, ii.product_id, ii.line_total
    from public.invoice_items ii
    where p_source_type = 'invoice' and ii.invoice_id = p_source_id and ii.tenant_id = v_tenant
    union all
    select pi.id, pi.product_id, pi.line_total
    from public.pos_transaction_items pi
    where p_source_type = 'pos' and pi.txn_id = p_source_id and pi.tenant_id = v_tenant
  ) it
  cross join lateral (
    select rr.rate_percent
    from public.sales_commission_rules rr
    where rr.tenant_id = v_tenant and rr.channel = v_channel and rr.deleted_at is null
      and (
        (rr.sales_person_id = v_sp and rr.product_id = it.product_id)
        or (rr.sales_person_id = v_sp and rr.product_id is null)
        or (rr.sales_person_id is null and rr.product_id = it.product_id)
        or (rr.sales_person_id is null and rr.product_id is null)
      )
    order by case
      when rr.sales_person_id = v_sp and rr.product_id = it.product_id then 1
      when rr.sales_person_id = v_sp and rr.product_id is null then 2
      when rr.sales_person_id is null and rr.product_id = it.product_id then 3
      else 4 end
    limit 1
  ) r;

  -- Achievements for the earned month (same thresholds as _scTiers / _checkAchievements).
  select t.config -> 'commission_tiers' into v_tiers from public.tenants t where t.id = v_tenant;
  v_bronze := coalesce((v_tiers ->> 'bronze')::numeric, 0);
  v_silver := coalesce((v_tiers ->> 'silver')::numeric, 500);
  v_gold := coalesce((v_tiers ->> 'gold')::numeric, 1500);
  v_platinum := coalesce((v_tiers ->> 'platinum')::numeric, 3000);

  select coalesce(sum(sc.commission_amount), 0), count(distinct sc.source_type || ':' || sc.source_id)
    into v_total, v_sales
  from public.sales_commissions sc
  where sc.tenant_id = v_tenant and sc.sales_person_id = v_sp
    and sc.earned_month = v_month and sc.earned_year = v_year
    and sc.status = 'confirmed' and sc.deleted_at is null;

  if v_total >= v_bronze then v_badges := array_append(v_badges, 'bronze'); end if;
  if v_total >= v_silver then v_badges := array_append(v_badges, 'silver'); end if;
  if v_total >= v_gold then v_badges := array_append(v_badges, 'gold'); end if;
  if v_total >= v_platinum then v_badges := array_append(v_badges, 'platinum'); end if;
  if v_sales = 1 then v_badges := array_append(v_badges, 'first_sale_of_month'); end if;
  if v_total >= v_gold then
    v_streak := true;
    for v_i in 1..2 loop
      v_m := v_month - v_i; v_y := v_year;
      while v_m < 1 loop v_m := v_m + 12; v_y := v_y - 1; end loop;
      if coalesce((
        select sum(sc.commission_amount) from public.sales_commissions sc
        where sc.tenant_id = v_tenant and sc.sales_person_id = v_sp
          and sc.earned_month = v_m and sc.earned_year = v_y
          and sc.status = 'confirmed' and sc.deleted_at is null
      ), 0) < v_gold then
        v_streak := false;
      end if;
    end loop;
    if v_streak then v_badges := array_append(v_badges, 'streak_gold_3mo'); end if;
  end if;

  foreach v_badge in array v_badges loop
    if not exists (
      select 1 from public.sales_achievements a
      where a.tenant_id = v_tenant and a.sales_person_id = v_sp
        and a.badge_key = v_badge and a.period_month = v_month and a.period_year = v_year
        and a.deleted_at is null
    ) then
      insert into public.sales_achievements (tenant_id, sales_person_id, badge_key, period_month, period_year)
      values (v_tenant, v_sp, v_badge, v_month, v_year);
    end if;
  end loop;
end;
$$;

revoke all on function public.sc_capture_commission_for_sale(text, uuid) from public, anon;
grant execute on function public.sc_capture_commission_for_sale(text, uuid) to authenticated;
