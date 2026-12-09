-- Task 1 live test: ONE 'platform.signup'-type notification to each platform admin, in their current profile tenant.
-- push-send (tick every minute) must deliver it to their phone even when that tenant has no subscription.
-- Removed again by 20261209032000_platform_push_test_cleanup.sql. No amounts, no personal data.
insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, group_key)
select pa.tenant_id, pa.id, null,
  case when lower(coalesce(pa.language, '')) = 'en' then 'Test: platform alert' else 'Ujian: amaran platform' end,
  case when lower(coalesce(pa.language, '')) = 'en' then 'Push check for new-signup alerts. Safe to ignore.' else 'Semakan push untuk amaran signup baru. Boleh abaikan.' end,
  'self', 'for_you', 'platform.signup', 1,
  jsonb_build_object('page', 'admin', 'params', jsonb_build_object('view', 'clients')),
  'platform-push-test-20261209'
from public.user_profiles pa
where lower(coalesce(pa.role, '')) = 'platform_admin' and pa.deleted_at is null and pa.tenant_id is not null
  and not exists (select 1 from public.notifications n where n.user_id = pa.id and n.group_key = 'platform-push-test-20261209');
