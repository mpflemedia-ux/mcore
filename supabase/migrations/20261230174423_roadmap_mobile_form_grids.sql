-- Roadmap: fit mobile forms inside their cards. No schema or tenant data change.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'UI: fix mobile form grid overflow across M-Core',
       'Attendance, outstation, supplier bill, service contract, fixed asset, journal, expense, recurring invoice, petty cash draft, company settings and public application forms stack on phones.',
       'ui', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'UI: fix mobile form grid overflow across M-Core');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'UI: fix mobile form grid overflow across M-Core';
