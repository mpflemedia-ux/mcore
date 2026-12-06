-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Mobile base CSS: 16px inputs, 44px tap targets, nowrap buttons, 1-column forms',
   'One MOBILE BASE block in app/index.html: 16px fields (no iOS focus zoom), 44px buttons/fields/tabs (header icons 40x44 to keep the title readable), one-line buttons, page-header actions wrap with the primary action first, single-column form rows, 11px minimum text, bottom toasts clear of the FAB column. Laptop unchanged.'),
  ('Modals as bottom sheets on mobile (100dvh, keyboard-safe)',
   'Modals use 100dvh; on phones they open as bottom sheets with a safe-area footer so Save stays reachable with the keyboard open.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Mobile base CSS: 16px inputs, 44px tap targets, nowrap buttons, 1-column forms', 'Modals as bottom sheets on mobile (100dvh, keyboard-safe)');
