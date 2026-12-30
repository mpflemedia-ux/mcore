-- Roadmap: fit mobile attendance clock-out confirmation and Settings controls inside cards. No schema or tenant data change.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'UI: fix mobile clock-out confirmation overflow',
       'Attendance clock-out confirmation puts the date and time on one line with a full-width Confirm button below on phones. Settings document scans and inline fields also stay inside their cards.',
       'ui', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'UI: fix mobile clock-out confirmation overflow');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'UI: fix mobile clock-out confirmation overflow';
