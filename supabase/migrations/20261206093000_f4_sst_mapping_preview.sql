-- F4 — SST Payable mapping. READ-ONLY preview + System Development. Default accounts live in public.default_account_mappings
-- (tenant_id, mapping_key, account_id); the app reads them via _getDefaultAccountId(mapping_key).

-- ═════ F4a) READ-ONLY — tenants with SST invoices but no sst_payable mapping ═════
select t.name as tenant, count(i.id) as sst_invoices, sum(coalesce(i.tax_amt, 0)) as sst_amount,
       min(i.issue_date) as first_sst_invoice, max(i.issue_date) as last_sst_invoice
from public.invoices i
join public.tenants t on t.id = i.tenant_id
where i.deleted_at is null and coalesce(i.tax_rate, 0) > 0
  and not exists (select 1 from public.default_account_mappings m
                  where m.tenant_id = i.tenant_id and m.mapping_key = 'sst_payable' and m.account_id is not null)
group by t.name order by 2 desc;

-- ═════ System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('SST Payable mapping hint',
   'Invoice and quotation forms show an inline EN/BM warning when SST > 0 and the SST Payable default account is not mapped (Owner/Admin get a "Map it now" deep link: openPage settings focus sst_payable). Settings → Default Accounts shows the same warning when the tenant has SST invoices/quotations or is SST-registered. Read-only SQL lists affected tenants.',
   'accounting')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'SST Payable mapping hint';
