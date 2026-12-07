-- DATA FIX (owner-approved 07/12/2026): unblock the owner of tenant ATASAN12 who gets "PIN salah" at login.
-- Removes ONLY permissions.pin_enabled + permissions.pin_hash from exactly one owner profile (every other key kept).
-- The platform_admin profile (new PIN set on purpose) and the platform owner account are not touched.
-- Public repo: no names or e-mails; the excluded account is matched by md5 of its e-mail. Log prints counts only.
do $$
declare
  tid constant uuid := '314c1f33-6d83-44ec-b9e1-361d0de7dcb9';
  n int; pid uuid; keys_before int; pa_before text;
begin
  if not exists (select 1 from public.tenants where id = tid and code = 'ATASAN12') then raise exception 'GUARD 1 tenant'; end if;
  select count(*) into n from public.user_profiles p left join auth.users u on u.id = p.id
    where p.tenant_id = tid and p.role = 'owner' and (p.permissions->>'pin_enabled') = 'true' and coalesce(p.permissions->>'pin_hash', '') <> ''
      and md5(lower(coalesce(u.email, ''))) <> '1c1600af99a37ea065d8be44caed005f';
  if n <> 1 then raise exception 'GUARD 2 owner match count %', n; end if;
  select p.id, (select count(*) from jsonb_object_keys(p.permissions)) into pid, keys_before from public.user_profiles p left join auth.users u on u.id = p.id
    where p.tenant_id = tid and p.role = 'owner' and (p.permissions->>'pin_enabled') = 'true' and coalesce(p.permissions->>'pin_hash', '') <> ''
      and md5(lower(coalesce(u.email, ''))) <> '1c1600af99a37ea065d8be44caed005f';
  select md5(coalesce(string_agg(p.id::text || p.permissions::text, ',' order by p.id), '')) into pa_before from public.user_profiles p where p.role = 'platform_admin';

  update public.user_profiles set permissions = permissions - 'pin_enabled' - 'pin_hash' where id = pid and tenant_id = tid and role = 'owner';

  if (select (permissions ? 'pin_enabled') or (permissions ? 'pin_hash') from public.user_profiles where id = pid) then raise exception 'VERIFY 1 pin keys still present'; end if;
  if (select count(*) from jsonb_object_keys((select permissions from public.user_profiles where id = pid))) <> keys_before - 2 then raise exception 'VERIFY 2 other keys changed'; end if;
  if (select md5(coalesce(string_agg(p.id::text || p.permissions::text, ',' order by p.id), '')) from public.user_profiles p where p.role = 'platform_admin') <> pa_before then raise exception 'VERIFY 3 platform admin touched'; end if;
  raise notice 'owner PIN reset: 1 profile, ALL 3 VERIFY PASSED';
end $$;
