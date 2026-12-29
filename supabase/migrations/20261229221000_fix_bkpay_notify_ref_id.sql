-- M-Core: fix pg_cron job mcore-bkpay-notify. Idempotent.
-- Both inserts (new receipt and slow-review reminder) converted payment_claims.id (uuid) to text
-- before writing it to notifications.ref_id (uuid). Write the uuid itself.
-- The text casts inside the link JSON are intentionally kept.
-- Only this job is changed, in place: same job id, schedule and active state.
do $$
declare
  j record;
  v_count int;
  v_old constant text := '''payment_claims'', c.id::text from c';
  v_new constant text := '''payment_claims'', c.id from c';
  v_old_n int;
  v_new_n int;
  v_pending int;
begin
  select count(*) into v_count from cron.job where jobname = 'mcore-bkpay-notify';
  if v_count <> 1 then
    raise exception 'Expected one mcore-bkpay-notify cron job, found %', v_count;
  end if;
  select jobid, command into j from cron.job where jobname = 'mcore-bkpay-notify';

  v_old_n := (length(j.command) - length(replace(j.command, v_old, ''))) / length(v_old);
  v_new_n := (length(j.command) - length(replace(j.command, v_new, ''))) / length(v_new);

  if v_old_n = 0 and v_new_n = 2 then
    return; -- already fixed
  end if;
  if v_old_n <> 2 or v_new_n <> 0 then
    raise exception 'Unexpected mcore-bkpay-notify command; nothing changed';
  end if;

  -- No backlog existed when this fix was prepared. Stop if one appeared so it can be reviewed first.
  select count(*) into v_pending
    from public.payment_claims
   where tenant_id is not null and status = 'pending' and deleted_at is null
     and (notified_at is null or reminded_at is null);
  if v_pending > 0 then
    raise exception 'mcore-bkpay-notify has % pending payment claims; review the backlog before applying', v_pending;
  end if;

  perform cron.alter_job(job_id := j.jobid, command := replace(j.command, v_old, v_new));
end
$$;
