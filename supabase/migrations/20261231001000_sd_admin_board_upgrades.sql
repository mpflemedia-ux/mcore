-- M-Core Service Desk admin board upgrades (MSM-23): scheduled auto-close + Malaysia public holidays 2027.
-- Idempotent. No pgcrypto.

-- 1) Auto-close delivered requests 7 days (168h) after delivery, same effect as SD.autoClose -> SD.setStatus in the app:
--    status closed + closed_at, timeline event type 'status' delivered -> closed with the automatic-close note,
--    bell to the tenant's owner/admin users (what SD.bellFor does when the platform admin's board runs autoClose).
--    actor_id stays NULL (system). Linked project tasks are not touched (the app only offers a manual suggestion).
create or replace function public.sd_auto_close_delivered()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  rec record;
  n integer := 0;
  ts timestamptz;
begin
  for rec in
    select r.id, r.tenant_id, r.ref_no, r.title
    from public.service_requests r
    where r.status = 'delivered'
      and r.deleted_at is null
      and r.delivered_at is not null
      and r.delivered_at <= now() - interval '168 hours'
    order by r.delivered_at
    for update skip locked
  loop
    ts := now();
    update public.service_requests
       set status = 'closed', closed_at = ts, updated_at = ts
     where id = rec.id and tenant_id = rec.tenant_id and status = 'delivered' and deleted_at is null;
    if not found then
      continue;
    end if;
    insert into public.service_request_events (tenant_id, request_id, type, from_status, to_status, body, actor_id, meta)
    values (rec.tenant_id, rec.id, 'status', 'delivered', 'closed', 'Closed automatically 7 days after delivery', null, '{}'::jsonb);
    insert into public.notifications (tenant_id, user_id, title, body, category, kind, type, group_key, ref_table, ref_id, actor_id)
    select u.tenant_id, u.id, rec.ref_no || ': Closed', coalesce(rec.title, ''), 'service_desk', 'for_you', 'sd.status',
           'sd.status:' || rec.id::text, 'service_requests', rec.id, null
    from public.user_profiles u
    where u.tenant_id = rec.tenant_id
      and lower(trim(coalesce(u.role, ''))) in ('owner', 'admin')
      and u.deleted_at is null
      and coalesce(u.is_active, true);
    n := n + 1;
  end loop;
  return n;
end;
$$;

revoke all on function public.sd_auto_close_delivered() from public;
revoke all on function public.sd_auto_close_delivered() from anon;
revoke all on function public.sd_auto_close_delivered() from authenticated;
grant execute on function public.sd_auto_close_delivered() to postgres, service_role;

do $$
declare j integer;
begin
  for j in select jobid from cron.job where jobname = 'sd-auto-close' loop
    perform cron.unschedule(j);
  end loop;
  perform cron.schedule('sd-auto-close', '12 * * * *', 'select public.sd_auto_close_delivered()');
end $$;

-- 2) Malaysia federal public holidays 2027 (global defaults, tenant_id NULL) in the existing public_holidays table.
--    Source: Cabinet Division (BKPP, JPM) 2027 schedule as published on kabinet.gov.my and reproduced by
--    malaysiakalendar.com (checked 9 Nov 2026). Nationwide federal dates, plus CNY day 2 and Deepavali (federal
--    holidays in most states, same convention as the 2026 seed). Islamic dates marked tentative by the Cabinet
--    (subject to moon sighting): 10 Mar, 11 Mar, 17 May 2027; Deepavali 28 Oct 2027 also tentative.
insert into public.public_holidays (tenant_id, holiday_date, title_en, title_bm)
select null, v.d::date, v.t_en, v.t_bm from (values
  ('2027-02-06', 'Chinese New Year', 'Tahun Baru Cina'),
  ('2027-02-07', 'Chinese New Year (Day 2)', 'Tahun Baru Cina (Hari 2)'),
  ('2027-03-10', 'Hari Raya Aidilfitri', 'Hari Raya Aidilfitri'),
  ('2027-03-11', 'Hari Raya Aidilfitri (Day 2)', 'Hari Raya Aidilfitri (Hari 2)'),
  ('2027-05-01', 'Labour Day', 'Hari Pekerja'),
  ('2027-05-17', 'Hari Raya Aidiladha', 'Hari Raya Aidiladha'),
  ('2027-05-20', 'Wesak Day', 'Hari Wesak'),
  ('2027-06-06', 'Awal Muharram', 'Awal Muharram'),
  ('2027-06-07', 'Yang di-Pertuan Agong''s Birthday', 'Hari Keputeraan YDPA'),
  ('2027-08-15', 'Maulidur Rasul', 'Maulidur Rasul'),
  ('2027-08-31', 'National Day (Merdeka)', 'Hari Kebangsaan'),
  ('2027-09-16', 'Malaysia Day', 'Hari Malaysia'),
  ('2027-10-28', 'Deepavali', 'Deepavali'),
  ('2027-12-25', 'Christmas Day', 'Hari Krismas')
) as v(d, t_en, t_bm)
where not exists (
  select 1 from public.public_holidays h where h.tenant_id is null and h.holiday_date = v.d::date
);

update public.dev_roadmap_items set stage = 'completed', module = 'service_desk',
  description = 'Service Desk admin board: hourly pg_cron auto-close of delivered requests after 7 days (timeline note + client bell, same as app), SLA skips Malaysia public holidays (existing public_holidays table + 2027 federal dates), CSV export of closed/delivered requests by date range, Closed chip listing closed requests of all clients (last 90 days, load more).'
  where title = 'Service Desk: Admin board upgrades (auto-close schedule, holiday SLA, closed export, Closed chip)';
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Service Desk: Admin board upgrades (auto-close schedule, holiday SLA, closed export, Closed chip)', 'Service Desk admin board: hourly pg_cron auto-close of delivered requests after 7 days (timeline note + client bell, same as app), SLA skips Malaysia public holidays (existing public_holidays table + 2027 federal dates), CSV export of closed/delivered requests by date range, Closed chip listing closed requests of all clients (last 90 days, load more).', 'service_desk', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Service Desk: Admin board upgrades (auto-close schedule, holiday SLA, closed export, Closed chip)');
