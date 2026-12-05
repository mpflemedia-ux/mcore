-- dev_roadmap_items: SLC -> M-CORE journals (fix C) + dashboard growth AI direction fix. Idempotent. Run after fix C is applied.
insert into public.dev_roadmap_items (title, description, module, stage)
select 'SLC journals server-side (P&L tally)',
       'Selera Lemuni Cafe payments post food portion only (Dr bank/cash, Cr 4000; rider fee pass-through) and expenses per category via deferred triggers; delete order reverses; finance notification quiet for these auto entries; mcore Backfill Journals skips SLC invoices.',
       'accounting', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'SLC journals server-side (P&L tally)');
update public.dev_roadmap_items set stage = 'completed' where title = 'SLC journals server-side (P&L tally)' and stage is distinct from 'completed';

insert into public.dev_roadmap_items (title, description, module, stage)
select 'Dashboard AI growth insight: real direction',
       'Growth card facts carry direction + change_pct; AI reply that contradicts the real sales direction falls back to the rule-based text.',
       'dashboard', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Dashboard AI growth insight: real direction');
update public.dev_roadmap_items set stage = 'completed' where title = 'Dashboard AI growth insight: real direction' and stage is distinct from 'completed';
