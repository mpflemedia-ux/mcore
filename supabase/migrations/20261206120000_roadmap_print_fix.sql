-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Print: paper always white with fixed colours (light/dark, EN/BM)',
   'Print verified for invoice, quotation, SOA, payslip, salary disbursement and payment voucher in light/dark x EN/BM. Fixes: announcement banners hidden in print; #main/#main-area white in print (no dark grid when background graphics are on); payslip (#psc-print) and PV (#pvp-print) print sheets use fixed light hex instead of theme tokens; footer/no-signature notes darkened for contrast; invoice/quotation amounts no longer wrap.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Print: paper always white with fixed colours (light/dark, EN/BM)');
