-- System Development: CI PR guard (completed).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'core', 'completed' from (values
  ('CI: PR guard (syntax, shrink, critical symbols, headless smoke)',
   'Workflow pr-guard pada setiap PR + push ke main: node --check semua app/*.js + inline script, fail bila fail app hilang > 30% baris tanpa "allow-shrink: <fail>", senarai simbol kritikal (.github/guard/symbols.txt) mesti wujud, smoke Chromium headless 390/1280 (index, public, public-pv, public-sd) tanpa page error. Log tanpa data/rahsia.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where module = 'core' and title = 'CI: PR guard (syntax, shrink, critical symbols, headless smoke)';
