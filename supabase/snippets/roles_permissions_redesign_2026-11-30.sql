-- M-Core: Role Permissions redesign — role/module change audit (write-only).
-- Idempotent. Run once in Supabase SQL Editor. App UI works without this;
-- the Role change log and automatic from→to rows complete after this runs.
-- Platform admin actors are never written to tenant-visible audit_logs.

-- 1) Trigger fn: write role / role-module changes to existing audit_logs.
--    Skips platform_admin sessions. Dedupes a client log_audit row in the same 5s window.
create or replace function public.audit_role_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_actor uuid := auth.uid();
  v_tid uuid;
  v_rec text;
  v_old jsonb;
  v_new jsonb;
  v_action text := 'update';
  has_old boolean;
  has_new boolean;
  has_rec boolean;
  has_uid boolean;
begin
  if exists (
    select 1 from public.user_profiles p
    where p.id = v_actor and lower(coalesce(p.role, '')) = 'platform_admin'
  ) then
    return new;
  end if;
  if TG_TABLE_NAME = 'user_profiles' then
    if lower(coalesce(new.role, '')) is not distinct from lower(coalesce(old.role, '')) then
      return new;
    end if;
    v_tid := new.tenant_id;
    v_rec := new.id::text;
    v_old := jsonb_build_object('role', old.role);
    v_new := jsonb_build_object('role', new.role);
  elsif TG_TABLE_NAME = 'tenants' then
    if coalesce(old.config->'roles', '{}'::jsonb) = coalesce(new.config->'roles', '{}'::jsonb) then
      return new;
    end if;
    v_tid := new.id;
    v_rec := new.id::text;
    v_old := jsonb_build_object('roles', coalesce(old.config->'roles', '{}'::jsonb));
    v_new := jsonb_build_object('roles', coalesce(new.config->'roles', '{}'::jsonb));
  else
    return new;
  end if;
  if v_tid is null then return new; end if;

  if exists (
    select 1 from public.audit_logs a
    where a.tenant_id = v_tid
      and a.table_name = TG_TABLE_NAME
      and a.record_id = v_rec
      and a.created_at > now() - interval '5 seconds'
      and (v_actor is null or a.user_id is not distinct from v_actor)
  ) then
    return new;
  end if;

  select
    exists(select 1 from information_schema.columns where table_schema='public' and table_name='audit_logs' and column_name='old_data'),
    exists(select 1 from information_schema.columns where table_schema='public' and table_name='audit_logs' and column_name='new_data'),
    exists(select 1 from information_schema.columns where table_schema='public' and table_name='audit_logs' and column_name='record_id'),
    exists(select 1 from information_schema.columns where table_schema='public' and table_name='audit_logs' and column_name='user_id')
  into has_old, has_new, has_rec, has_uid;

  if has_old and has_new and has_rec and has_uid then
    insert into public.audit_logs (tenant_id, user_id, action, table_name, record_id, old_data, new_data)
    values (v_tid, v_actor, v_action, TG_TABLE_NAME, v_rec, v_old, v_new);
  elsif has_rec and has_uid then
    insert into public.audit_logs (tenant_id, user_id, action, table_name, record_id)
    values (v_tid, v_actor, v_action, TG_TABLE_NAME, v_rec);
  else
    raise notice 'audit_logs columns unexpected — role audit trigger skipped the insert';
  end if;
  return new;
exception when others then
  raise notice 'audit_role_change skipped: %', sqlerrm;
  return new;
end;
$fn$;

drop trigger if exists trg_audit_role_change_profile on public.user_profiles;
create trigger trg_audit_role_change_profile
  after update of role on public.user_profiles
  for each row
  when (lower(coalesce(old.role, '')) is distinct from lower(coalesce(new.role, '')))
  execute function public.audit_role_change();

drop trigger if exists trg_audit_role_change_tenant on public.tenants;
create trigger trg_audit_role_change_tenant
  after update on public.tenants
  for each row
  when (coalesce(old.config->'roles', '{}'::jsonb) is distinct from coalesce(new.config->'roles', '{}'::jsonb))
  execute function public.audit_role_change();

-- 2) System Development
insert into public.dev_roadmap_items (title, description, module, stage, pr_url)
select 'Settings: Role Permissions layout + role governance',
  'Role Permissions is its own card (Public booking and Probation reminders moved to sibling Settings cards). One role at a time with chips, grouped module rows, Owner/Admin locked as Full access, templates (Marketing, Cashier, Accountant, HR), View as this role preview (no impersonation), staff list + Admin → Team, duplicate role, sensitive-module confirm, role-change audit (audit_logs, PA sessions excluded), and bell + push to the staff member plus owner confirmation (no actor self-notify, no amounts). Triggers on user_profiles.role and tenants.config.roles. Cache mcore-shell-v107.',
  'admin', 'completed', 'https://github.com/mpflemedia-ux/mcore'
where not exists (
  select 1 from public.dev_roadmap_items
  where title = 'Settings: Role Permissions layout + role governance'
);
