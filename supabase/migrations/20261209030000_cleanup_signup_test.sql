-- Task 2: test leftovers from the signup-funnel test (tenant 366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc, already soft-deleted).
-- Soft delete only. Idempotent. Counts are asserted, nothing is printed.
do $$
declare n_notif int; n_src int;
begin
  if not exists (select 1 from public.tenants where id = '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc' and deleted_at is not null) then
    raise exception 'ASSERT test tenant missing or not soft-deleted';
  end if;
  update public.notifications set deleted_at = now()
   where type = 'platform.signup' and ref_id = '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc' and deleted_at is null;
  get diagnostics n_notif = row_count;
  update public.tenant_signup_sources set deleted_at = now()
   where tenant_id = '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc' and deleted_at is null;
  get diagnostics n_src = row_count;
  if n_notif > 1 or n_src > 1 then raise exception 'ASSERT unexpected row counts'; end if;
  if exists (select 1 from public.notifications where ref_id = '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc' and type = 'platform.signup' and deleted_at is null)
     or exists (select 1 from public.tenant_signup_sources where tenant_id = '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc' and deleted_at is null) then
    raise exception 'ASSERT leftovers still active';
  end if;
end $$;
