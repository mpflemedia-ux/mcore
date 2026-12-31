-- M-Core: complete 2027 public holidays and seed Planner holidays from public_holidays for every year.
-- Idempotent. public_holidays has no state column: tenant_id NULL = global default for all tenants (same as 2026).
-- Dates: Cabinet Division (BKPP, JPM) 2027 schedule, https://www.kabinet.gov.my/hari-kelepasan-am/

insert into public.public_holidays (tenant_id, holiday_date, title_en, title_bm)
select null, v.d::date, v.t_en, v.t_bm from (values
  ('2027-01-01', 'New Year''s Day', 'Hari Tahun Baru'),
  ('2027-02-01', 'Federal Territory Day', 'Hari Wilayah Persekutuan')
) as v(d, t_en, t_bm)
where not exists (
  select 1 from public.public_holidays h where h.tenant_id is null and h.holiday_date = v.d::date
);

-- Keep the existing RPC name so cached app versions also get every year.
create or replace function public.seed_malaysia_public_holidays_2026(p_tenant_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  tid uuid;
  ins_count int := 0;
  n int;
  owner uuid;
  caller_role text;
  my_tid uuid;
  caller text := coalesce(current_setting('role', true), '');
begin
  -- App users may only seed their own tenant; platform admin, service role and direct DB admins may seed any.
  if caller in ('authenticated', 'anon') then
    select lower(trim(coalesce(up.role, ''))), up.tenant_id into caller_role, my_tid
    from public.user_profiles up where up.id = auth.uid();
    if coalesce(caller_role, '') <> 'platform_admin' then
      if my_tid is null then
        raise exception 'tenant required';
      end if;
      if p_tenant_id is null then
        p_tenant_id := my_tid;
      elsif p_tenant_id <> my_tid then
        raise exception 'cannot seed holidays for another tenant';
      end if;
    end if;
  end if;

  for tid in
    select t.id from public.tenants t
    where t.deleted_at is null
      and coalesce(t.is_active, true) = true
      and (p_tenant_id is null or t.id = p_tenant_id)
    order by t.id
  loop
    perform pg_advisory_xact_lock(hashtext('mcore_my_ph:' || tid::text));
    select up.id into owner from public.user_profiles up
    where up.tenant_id = tid order by up.id limit 1;
    if owner is null then
      select pa.owner_user_id into owner from public.platform_activities pa
      where pa.tenant_id = tid and pa.notes like 'MY_PH:%' and pa.owner_user_id is not null
      order by pa.created_at limit 1;
    end if;
    if owner is null then continue; end if;

    insert into public.platform_activities (
      tenant_id, owner_user_id, title, activity_type, status,
      starts_at, ends_at, due_at, notes, created_at, updated_at
    )
    select tid, owner, 'Public Holiday — ' || h.title_en, 'event', 'open',
      (h.holiday_date::timestamp at time zone 'Asia/Kuala_Lumpur'),
      (h.holiday_date::timestamp at time zone 'Asia/Kuala_Lumpur') + interval '1 day' - interval '1 second',
      null,
      'MY_PH:' || extract(year from h.holiday_date)::int::text || ':' || to_char(h.holiday_date, 'YYYY-MM-DD')
        || chr(10) || 'Cuti Umum — ' || h.title_bm
        || chr(10) || 'Malaysia federal public holiday ' || extract(year from h.holiday_date)::int::text || ' (seed).',
      now(), now()
    from (
      select distinct on (ph.holiday_date) ph.holiday_date, ph.title_en, ph.title_bm
      from public.public_holidays ph
      where ph.tenant_id is null and ph.deleted_at is null
        and ph.holiday_date >= date '2026-01-01'
      order by ph.holiday_date, ph.created_at nulls last, ph.id
    ) h
    where not exists (
      -- Any previous seed (including one the tenant deleted) or a tenant's own holiday event on the same date.
      select 1 from public.platform_activities pa
      where pa.tenant_id = tid
        and pa.notes ~ '^[A-Z0-9]+_PH:[0-9]{4}:[0-9]{4}-[0-9]{2}-[0-9]{2}'
        and substring(pa.notes from '^[A-Z0-9]+_PH:[0-9]{4}:([0-9]{4}-[0-9]{2}-[0-9]{2})') = to_char(h.holiday_date, 'YYYY-MM-DD')
    )
    and (
      -- Seed current and future years. Avoid restoring 2026 for tenants whose Planner never had (or no longer has) 2026 holidays.
      h.holiday_date >= make_date(extract(year from (now() at time zone 'Asia/Kuala_Lumpur'))::int, 1, 1)
    )
    and (
      h.holiday_date >= date '2027-01-01'
      or exists (select 1 from public.platform_activities p26 where p26.tenant_id = tid and p26.notes like 'MY_PH:2026:%')
      or not exists (select 1 from public.platform_activities pn where pn.tenant_id = tid and pn.notes like 'MY_PH:%')
    )
    order by h.holiday_date;
    get diagnostics n = row_count;
    ins_count := ins_count + n;
  end loop;
  return ins_count;
end;
$$;

comment on function public.seed_malaysia_public_holidays_2026(uuid) is
  'Seed current and future Malaysia public holidays from public_holidays (global rows) into Planner; legacy name kept for cached apps.';

revoke all on function public.seed_malaysia_public_holidays_2026(uuid) from public, anon;
grant execute on function public.seed_malaysia_public_holidays_2026(uuid) to authenticated, service_role;

-- Backfill all existing active tenants (skips anything already present or deliberately removed).
select public.seed_malaysia_public_holidays_2026(null);

insert into public.dev_roadmap_items (title, description, module, stage)
select 'Planner: 2027 and future public holidays', 'Completed 2027 public holidays to match 2026 (1 Jan New Year and 1 Feb Federal Territory Day). Planner now seeds holidays from public_holidays for the current and every future year, without duplicates.', 'projects', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Planner: 2027 and future public holidays');

update public.dev_roadmap_items set stage = 'completed' where title = 'Planner: 2027 and future public holidays';
