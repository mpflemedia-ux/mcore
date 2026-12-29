-- Roadmap: Bank Recon import fix (same-day duplicate lines kept, sub-RM1 amounts, reversal footer tally).
-- Write-only status update; no schema or tenant data change.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'Bank Recon: keep same-day duplicate lines + import fixes',
       'Occurrence suffix on fingerprints (1st occurrence keeps old format), quote-aware CSV split, Maybank amounts under RM1 without leading zero, Maybank parser keeps genuine repeats with same balance, reversal-aware footer tally.',
       'accounting', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'Bank Recon: keep same-day duplicate lines + import fixes');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'Bank Recon: keep same-day duplicate lines + import fixes';
