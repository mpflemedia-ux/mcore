-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Dark mode on theme tokens: badges, stat icons, form fields, boot splash',
   'Badges and stat icons use color-mix of --success/--warning/--danger/--info/--text-3 (one rule for light and dark); dark form fields, checkboxes and select options on tokens; boot splash and login backdrop follow the theme; body.dark-only rules moved to [data-theme=dark]. Printable documents (.pdoc-*) keep their fixed colours.'),
  ('Public booking page follows the app theme',
   'booking-pub-css.js no longer redefines its own dark palette; it uses the global theme tokens so light and dark match the app, 16px inputs.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Dark mode on theme tokens: badges, stat icons, form fields, boot splash', 'Public booking page follows the app theme');
