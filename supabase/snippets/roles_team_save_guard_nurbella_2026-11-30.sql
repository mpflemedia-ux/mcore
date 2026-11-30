-- ============================================================
-- M-Core: Roles & Permission — Nurul Najwa (Nurbella) shows "owner"
-- Run order: 1) DIAGNOSTIC (read-only)  2) FIX  3) GUARD  4) ROADMAP  5) AFTER check
-- Tip: SQL Editor shows only the LAST result. To see BEFORE, highlight section 1 and Run first.
-- Idempotent. Nurbella tenant resolved by its KWSP + PERKESO employer no.
-- (set by 20261031100100_nurbella_hr_profile_data.sql), NOT by name.
-- ============================================================

-- 1) DIAGNOSTIC (BEFORE) — her login, profile, tenant, employee row, invites
select 'BEFORE' as step, u.email, u.created_at as signed_up_at,
       p.id as user_id, p.role, p.is_active, p.deleted_at, p.module_override,
       p.tenant_id, t.code as tenant_code, t.name as tenant_name, t.created_at as tenant_created_at,
       coalesce(t.kwsp_no = '21235954' and t.perkeso_no = 'D6202045842V', false) as is_nurbella,
       (select count(*) from public.user_profiles x where x.tenant_id = p.tenant_id and x.deleted_at is null) as users_in_that_tenant
from auth.users u
left join public.user_profiles p on p.id = u.id
left join public.tenants t on t.id = p.tenant_id
where lower(u.email) = 'najwanurul470@gmail.com';

select 'NURBELLA' as step, t.id as tenant_id, t.code, t.name,
       coalesce(jsonb_object_keys_list, '{}') as custom_roles
from public.tenants t
left join lateral (
  select array_agg(k order by k) as jsonb_object_keys_list
  from jsonb_object_keys(case when jsonb_typeof(t.config->'roles') = 'object' then t.config->'roles' else '{}'::jsonb end) k
) r on true
where t.kwsp_no = '21235954' and t.perkeso_no = 'D6202045842V';

select 'EMPLOYEE_ROW' as step, e.tenant_id, t.code, e.name, e.position
from public.employees e join public.tenants t on t.id = e.tenant_id
where lower(trim(e.email)) = 'najwanurul470@gmail.com' and e.deleted_at is null;

select 'INVITES' as step, i.role, i.email, i.created_at, i.used_at, i.used_by
from public.team_invites i
join public.tenants t on t.id = i.tenant_id
where t.kwsp_no = '21235954' and t.perkeso_no = 'D6202045842V'
order by i.created_at desc limit 10;

-- Other tenants/users possibly affected: staff whose email is an employee of one
-- tenant but whose login is owner of a DIFFERENT tenant (self-registered by mistake)
select 'MAYBE_AFFECTED' as step, u.email, p.role, tp.code as login_tenant, te.code as employee_of_tenant
from public.user_profiles p
join auth.users u on u.id = p.id
join public.tenants tp on tp.id = p.tenant_id
join public.employees e on lower(trim(e.email)) = lower(u.email) and e.deleted_at is null
join public.tenants te on te.id = e.tenant_id
where p.deleted_at is null and lower(coalesce(p.role,'')) = 'owner'
  and e.tenant_id <> p.tenant_id;

-- 2) FIX — set her to "marketing" inside Nurbella (moves her in if she
--    self-registered into her own empty company). Never touches platform_admin.
do $$
declare
  v_tid uuid;
  v_uid uuid;
  p public.user_profiles%rowtype;
  v_n int;
begin
  select count(*) into v_n from public.tenants
  where kwsp_no = '21235954' and perkeso_no = 'D6202045842V' and deleted_at is null;
  if v_n <> 1 then raise notice 'Nurbella tenant not found uniquely (% rows) — nothing done', v_n; return; end if;
  select id into v_tid from public.tenants
  where kwsp_no = '21235954' and perkeso_no = 'D6202045842V' and deleted_at is null;

  select id into v_uid from auth.users where lower(email) = 'najwanurul470@gmail.com';
  if v_uid is null then raise notice 'Login najwanurul470@gmail.com not found — nothing done'; return; end if;

  select * into p from public.user_profiles where id = v_uid;
  if not found then raise notice 'No user_profiles row — ask her to open the invite link again'; return; end if;
  if lower(coalesce(p.role,'')) = 'platform_admin' then raise notice 'platform_admin — not touched'; return; end if;

  if p.tenant_id is distinct from v_tid then
    if (select count(*) from public.user_profiles x where x.tenant_id = p.tenant_id and x.id <> v_uid and x.deleted_at is null) > 0 then
      raise notice 'She is in another tenant (%) that has other users — not moved. Check manually.', p.tenant_id;
      return;
    end if;
    raise notice 'Moving her from her own self-registered tenant % into Nurbella %. That empty tenant is left as-is.', p.tenant_id, v_tid;
  end if;

  update public.user_profiles
     set tenant_id = v_tid, role = 'marketing', is_active = true, deleted_at = null, updated_at = now()
   where id = v_uid
     and (tenant_id is distinct from v_tid or lower(coalesce(role,'')) <> 'marketing');

  if not exists (
    select 1 from public.tenants t
    where t.id = v_tid and jsonb_typeof(t.config->'roles') = 'object' and (t.config->'roles') ? 'marketing'
  ) then
    raise notice 'Role "marketing" has no modules yet in Settings → Role Permissions. Add it, tick modules, press Save.';
  end if;
end $$;

-- 3) Hardening — staff can no longer change their OWN role/tenant via the API.
--    Only owner/admin of the same tenant, or platform_admin, may change role.
--    SECURITY DEFINER RPCs (invite join/revive, PA support session) are unaffected.
create or replace function public.user_profiles_guard_role()
returns trigger
language plpgsql
security invoker
set search_path = public
as $fn$
declare
  me public.user_profiles%rowtype;
begin
  -- Direct API calls run as authenticated/anon; SQL Editor and SECURITY DEFINER RPCs run as owner role → skip
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if new.role is not distinct from old.role and new.tenant_id is not distinct from old.tenant_id then return new; end if;
  select * into me from public.user_profiles where id = auth.uid();
  if lower(coalesce(me.role,'')) = 'platform_admin' then return new; end if;
  if lower(coalesce(new.role,'')) = 'platform_admin' then
    raise exception 'Only platform admin can grant platform_admin' using errcode = '42501';
  end if;
  if new.tenant_id is distinct from old.tenant_id then
    raise exception 'Tenant cannot be changed here' using errcode = '42501';
  end if;
  if me.id is not null and me.deleted_at is null
     and lower(coalesce(me.role,'')) in ('owner','admin')
     and me.tenant_id is not distinct from old.tenant_id then
    return new;
  end if;
  raise exception 'Only owner/admin can change roles' using errcode = '42501';
end;
$fn$;

drop trigger if exists trg_user_profiles_guard_role on public.user_profiles;
create trigger trg_user_profiles_guard_role
  before update of role, tenant_id on public.user_profiles
  for each row execute function public.user_profiles_guard_role();

-- 4) System Development
insert into public.dev_roadmap_items (title, description, module, stage, pr_url)
select 'Roles: Team role save cannot silently make Owner',
  'Admin → Team: role dropdown always shows the user''s current role, Owner listed last with confirm, save verifies the row actually changed (RLS 0-row no longer shows Saved) and reloads the list. Role Permissions note points to Admin → Team. Invite token carried in the email confirmation link so invited staff do not self-register as owner of a new company. DB trigger blocks staff changing their own role/tenant. Nurbella: Nurul Najwa set to marketing.',
  'admin', 'completed', 'https://github.com/mpflemedia-ux/mcore'
where not exists (select 1 from public.dev_roadmap_items where title = 'Roles: Team role save cannot silently make Owner');

-- 5) AFTER check (last, so the SQL Editor shows this result) — should show role = marketing, is_nurbella = true
select 'AFTER' as step, u.email, p.role, p.is_active, t.code as tenant_code, t.name as tenant_name,
       coalesce(t.kwsp_no = '21235954' and t.perkeso_no = 'D6202045842V', false) as is_nurbella
from auth.users u
join public.user_profiles p on p.id = u.id
left join public.tenants t on t.id = p.tenant_id
where lower(u.email) = 'najwanurul470@gmail.com';
