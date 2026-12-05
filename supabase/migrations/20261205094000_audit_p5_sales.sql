-- Audit Phase 5 — Sales: derived invoice status, credit_total, SST on quotations, soft delete only.
-- Plain idempotent statements (no DO blocks, no new functions).

-- ═════ 5a) READ-ONLY PREVIEW — invoice status CHECK constraints (if a row shows, 'credited' must be allowed: tell Claude) ═════
select conname, pg_get_constraintdef(oid) from pg_constraint
where conrelid = 'public.invoices'::regclass and contype = 'c';

-- ═════ 5b) Credit notes no longer overwrite invoices.total ═════
alter table public.invoices add column if not exists credit_total numeric(14,2) not null default 0;

-- ═════ 5c) Quotation SST (same calc as invoice: subtotal + subtotal × tax_rate) ═════
alter table public.quotations add column if not exists subtotal numeric(14,2);
alter table public.quotations add column if not exists tax_rate numeric(6,4) not null default 0;
alter table public.quotations add column if not exists tax_amt numeric(14,2) not null default 0;

-- ═════ 5d) Soft delete columns (hard-delete fallbacks removed from the app) ═════
alter table public.invoices add column if not exists deleted_at timestamptz;
alter table public.quotations add column if not exists deleted_at timestamptz;

-- ═════ System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Invoice status derived from payments + credit notes',
   'Status is computed from total − credit_total − paid_amt (unpaid / partial / paid / credited); manual "Paid" opens Record Payment, "Cancel" requires voiding payments first. Credit notes add to invoices.credit_total instead of overwriting total; refund journal splits Sales Revenue + SST Payable. Balances on dashboard, CRM, aging, SOA and reports subtract credit_total.',
   'sales'),
  ('SST default rate + 5%/10% + quotation SST',
   'SST options 5/6/8/10%; default = tenants.config.sst_default_rate, else 8%. Quotations use the same subtotal + SST calc and carry tax to the converted invoice. Sale journal posts SST to SST Payable when that default account is mapped.',
   'sales'),
  ('Invoices/quotations: soft delete only',
   'Removed hard-delete fallbacks for invoices and quotations; items kept with the archived document; invoice with payments must be voided first (pay-void reversal journal). invoice_items / quotation_items deletes filtered by tenant_id.',
   'sales')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed'
where title in ('Invoice status derived from payments + credit notes', 'SST default rate + 5%/10% + quotation SST', 'Invoices/quotations: soft delete only');
