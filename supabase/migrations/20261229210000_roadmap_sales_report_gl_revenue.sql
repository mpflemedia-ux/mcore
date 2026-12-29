-- Roadmap: Sales Report includes revenue posted to GL revenue accounts by journals (e.g. bank recon).
-- Write-only status update; no schema or tenant data change.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'Sales Report: include GL journal / bank revenue',
       'Sales Report adds revenue (credit - debit) on revenue accounts from posted journals not originating from invoices, POS or credit notes, shown as a Journal / bank revenue card.',
       'reports', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'Sales Report: include GL journal / bank revenue');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'Sales Report: include GL journal / bank revenue';
