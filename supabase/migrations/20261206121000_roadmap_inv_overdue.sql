-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Invoices: Overdue tab + dashboard Overdue shortcut works',
   'The dashboard Overdue shortcut set a filter the invoice list did not support, so it showed an empty list. New _invIsOverdue(i): open status (not paid/credited/cancelled), past due date in Malaysia time, balance after payments and credit notes (_invBal) above zero. Used by a new Overdue/Lewat Tempoh tab with count, the shortcut, and the reminder button. Invoice list now loads credit_total; overdue notifications skip zero-balance invoices.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Invoices: Overdue tab + dashboard Overdue shortcut works');
