-- Task 1 live test, cross-tenant path: ONE 'platform.signup'-type notification to each platform admin, placed in the
-- soft-deleted signup test tenant (not their profile tenant, no subscription there). Old rule -> skipped:tenant;
-- new rule -> pushed to their devices. Same group_key, so 20261209032000_platform_push_test_cleanup.sql removes it.
insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, group_key)
select '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc'::uuid, pa.id, null,
  case when lower(coalesce(pa.language, '')) = 'en' then 'Test: platform alert (2)' else 'Ujian: amaran platform (2)' end,
  case when lower(coalesce(pa.language, '')) = 'en' then 'Cross-workspace push check. Safe to ignore.' else 'Semakan push rentas workspace. Boleh abaikan.' end,
  'self', 'for_you', 'platform.signup', 1,
  jsonb_build_object('page', 'admin', 'params', jsonb_build_object('view', 'clients')),
  'platform-push-test-20261209'
from public.user_profiles pa
where lower(coalesce(pa.role, '')) = 'platform_admin' and pa.deleted_at is null
  and pa.tenant_id is distinct from '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc'::uuid
  and not exists (select 1 from public.notifications n where n.user_id = pa.id and n.group_key = 'platform-push-test-20261209'
                    and n.tenant_id = '366f2969-a1e0-4bba-8c40-e6fe8e2dbdbc'::uuid);
