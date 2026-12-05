-- Audit Phase 3 — XSS hardening. No schema change. System Development row only.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Global HTML escape fix (_aiEscapeHtml + CRM sinks)',
   '_aiEscapeHtml now escapes quotes (safe in attributes). 16 broken no-op escapers fixed (index.html + booking, projects, pj-share, shifts, sales-academy, admin-health). Customer/supplier/quotation/POS/asset names escaped in CRM list/detail/SOA/form, quotation list/dropdown, PO/bill supplier pickers, POS cart/receipt. Delete buttons pass names via data-* instead of inline quotes.',
   'security')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Global HTML escape fix (_aiEscapeHtml + CRM sinks)';
