-- Task 1 live test cleanup: soft delete the test notification(s) from 20261209031000. Idempotent.
update public.notifications set deleted_at = now()
 where group_key = 'platform-push-test-20261209' and deleted_at is null;
