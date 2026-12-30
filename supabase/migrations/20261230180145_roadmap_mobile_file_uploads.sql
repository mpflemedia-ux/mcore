-- Roadmap: fit mobile file upload controls inside their cards. No schema or tenant data change.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'UI: fix mobile file upload overflow',
       'Bank Reconciliation CSV and PDF uploads and the job application scan upload stay inside their cards on phones.',
       'ui', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'UI: fix mobile file upload overflow');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'UI: fix mobile file upload overflow';
