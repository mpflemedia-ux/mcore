-- Roadmap: fix desktop sticky action bars and signature controls covered by floating buttons.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'UI: fix floating action bars and signature button overlap',
       'Desktop Payment Vouchers, Payslips, document list bulk actions and Role Permissions place action bars in normal flow. Signature sections on Salary Disbursement, Payment Vouchers and shared documents reserve space on the right so the floating buttons do not cover their controls.',
       'ui', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'UI: fix floating action bars and signature button overlap');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'UI: fix floating action bars and signature button overlap';
