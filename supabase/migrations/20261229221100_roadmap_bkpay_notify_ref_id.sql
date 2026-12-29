-- Roadmap: fix payment receipt notifications from mcore-bkpay-notify.
-- Write-only status update; no schema or tenant data change.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'Payments: fix receipt notification cron job',
       'mcore-bkpay-notify stores the payment claim UUID in notifications.ref_id for new receipt and reminder notifications.',
       'sales', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'Payments: fix receipt notification cron job');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'Payments: fix receipt notification cron job';
