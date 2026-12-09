-- Soft-delete the live test tenant from the register_tenant hardening test (+ its signup alert and source row).
-- Matched by its test name only; the auth user (unconfirmed, cannot log in) is left as is. Counts only.
do $$
declare v uuid; a int; b int;
begin
  select id into v from public.tenants where name = 'SIGNUP TEST HARDEN 09122026' and deleted_at is null;
  if v is null then raise notice 'nothing to clean'; return; end if;
  update public.notifications set deleted_at = now() where type like 'platform.signup%' and ref_id = v and deleted_at is null;
  get diagnostics a = row_count;
  update public.tenant_signup_sources set deleted_at = now() where tenant_id = v and deleted_at is null;
  get diagnostics b = row_count;
  update public.tenants set deleted_at = now() where id = v;
  if exists (select 1 from public.notifications where ref_id = v and type like 'platform.signup%' and deleted_at is null)
     or exists (select 1 from public.tenant_signup_sources where tenant_id = v and deleted_at is null)
     or exists (select 1 from public.tenants where id = v and deleted_at is null) then
    raise exception 'ASSERT cleanup incomplete';
  end if;
  raise notice 'soft-deleted alerts=% sources=% tenants=1', a, b;
end $$;
