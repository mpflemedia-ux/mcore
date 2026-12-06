-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Skeleton loading for pages and lists',
   'Whole-page loading in #main (router and modules using .page-loading) now shows a title/toolbar/list-row skeleton on var(--border) instead of a spinner; reusable .sk shimmer class; card history loader in dk-cards uses skeleton lines; reduced-motion respected.'),
  ('Breakpoints consolidated to 380/640/900/1280',
   'Mobile base rules and login chips moved from 768 to the 900 tablet breakpoint so they line up with POS/mobile layouts; phone rules stay at 640.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Skeleton loading for pages and lists', 'Breakpoints consolidated to 380/640/900/1280');
