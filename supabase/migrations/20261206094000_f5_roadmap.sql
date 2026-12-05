-- F5 — Remove legacy hard-delete payment void. No schema change. System Development row only.
-- READ-ONLY check: payment_voids must exist (expect 1 row)
select to_regclass('public.payment_voids') as payment_voids;
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Payment void: no hard-delete fallback',
   'Invoice and supplier-bill payment voids always go through pay-void.js (reason, payment_voids archive, reversal journal, books-lock check). The legacy _payVoid/_billPayVoid hard delete (payments + journals) and its helpers were removed; if payment_voids is missing or the module is not loaded, an EN/BM error is shown and nothing is deleted.',
   'sales')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Payment void: no hard-delete fallback';
