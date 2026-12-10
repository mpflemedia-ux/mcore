-- Soft-delete the live test tenant from the Auth email template test (+ signup alert, source row, owner profile).
-- Matched by its test name; the auth user is soft-deleted afterwards via auth-admin-ops (Admin API). Counts only.
do $$
declare v uuid; a int; b int; c int;
begin
  select id into v from public.tenants where name = 'SIGNUP TEST EMAIL 10122026' and deleted_at is null;
  if v is null then raise notice 'nothing to clean'; return; end if;
  update public.notifications set deleted_at = now() where type like 'platform.signup%' and ref_id = v and deleted_at is null;
  get diagnostics a = row_count;
  update public.tenant_signup_sources set deleted_at = now() where tenant_id = v and deleted_at is null;
  get diagnostics b = row_count;
  update public.user_profiles set deleted_at = now(), is_active = false where tenant_id = v and deleted_at is null;
  get diagnostics c = row_count;
  update public.tenants set deleted_at = now() where id = v;
  if c > 1 then raise exception 'ASSERT more than one profile'; end if;
  raise notice 'soft-deleted alerts=% sources=% profiles=% tenants=1', a, b, c;
end $$;
