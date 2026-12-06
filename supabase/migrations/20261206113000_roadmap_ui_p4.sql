-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('POS on mobile: sticky total bar + cart sheet',
   'pos-mobile-bar.js: at 900px and below a sticky bottom bar shows item count, total and Pay; the existing cart opens as a bottom sheet (Esc / backdrop / close button), safe-area padding, FABs lifted above the bar. Checkout logic unchanged; laptop keeps 2 columns.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('POS on mobile: sticky total bar + cart sheet');
