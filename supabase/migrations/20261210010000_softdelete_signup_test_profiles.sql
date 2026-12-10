-- Soft-delete the owner profiles of the 2 signup TEST auth users (unconfirmed, never signed in, tenant already
-- soft-deleted) before their auth users are soft-deleted via the Admin API. Counts only.
do $$
declare n int;
begin
  update public.user_profiles p set deleted_at = now(), is_active = false
    from auth.users u, public.tenants t
   where u.id = p.id and t.id = p.tenant_id
     and u.email ~ '^signup-test\+[0-9a-z]+@mpflemedia\.my$'
     and u.email_confirmed_at is null and u.last_sign_in_at is null
     and t.deleted_at is not null and p.deleted_at is null;
  get diagnostics n = row_count;
  if n > 2 then raise exception 'ASSERT more than 2 profiles matched'; end if;
  if exists (select 1 from public.user_profiles p join auth.users u on u.id = p.id
              where u.email ~ '^signup-test\+[0-9a-z]+@mpflemedia\.my$' and p.deleted_at is null) then
    raise exception 'ASSERT active test profile left';
  end if;
  raise notice 'profiles soft-deleted=%', n;
end $$;
