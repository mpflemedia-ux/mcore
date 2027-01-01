-- Roadmap: fix Salary Disbursement desktop Total Net Pay bar overlapping Signatures.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'UI: fix Salary Disbursement floating Total Net Pay bar',
       'Desktop Salary Disbursement places the Total Net Pay and Save bar inline after Signatures, clear of the right-hand floating buttons, for both locked and editable runs.',
       'ui', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'UI: fix Salary Disbursement floating Total Net Pay bar');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'UI: fix Salary Disbursement floating Total Net Pay bar';
