-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Native dialogs replaced in patch modules and public pages',
   'Second pass over the remaining sync confirm/prompt/alert: 47 more call sites converted to the themed EN/BM sheets after checking every caller ignores the return value (onclick handlers, dispatchers, .then callbacks); pay-core duplicate-slip check rewritten as an ordered loop with the same answers. public-err.js v3 adds a tiny themed EN/BM dialog for public link pages. Kept native: 5 synchronous guards (Sales Plan leave guard x2, Salary Disbursement openPage leave guard, month/year revert, sensitive-role guard) and FFM (on hold).')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Native dialogs replaced in patch modules and public pages');
