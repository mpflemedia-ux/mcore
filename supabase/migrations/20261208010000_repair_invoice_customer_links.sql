-- Data repair 1/3: relink invoices (last 90 days) that have customer_name but customer_id NULL.
-- Relink ONLY when the name matches exactly one active customer in the same tenant (lower(trim) compare).
-- 0 or >1 matches → left as is. Counts only (public log); asserts inside this transaction.
do $$
declare n_cand int; n_one int; n_upd int; n_left int;
begin
  create temp table _rl on commit drop as
  select i.id, i.tenant_id,
         (select count(*) from public.customers c where c.tenant_id = i.tenant_id and c.deleted_at is null
            and lower(trim(c.name)) = lower(trim(i.customer_name))) as n_match,
         (select min(c.id::text) from public.customers c where c.tenant_id = i.tenant_id and c.deleted_at is null
            and lower(trim(c.name)) = lower(trim(i.customer_name)))::uuid as cust
  from public.invoices i
  where i.customer_id is null and coalesce(trim(i.customer_name), '') <> '' and i.deleted_at is null
    and i.created_at > now() - interval '90 days';
  select count(*), count(*) filter (where n_match = 1) into n_cand, n_one from _rl;
  update public.invoices i set customer_id = r.cust from _rl r
   where r.id = i.id and r.n_match = 1 and i.customer_id is null and i.tenant_id = r.tenant_id;
  get diagnostics n_upd = row_count;
  if n_upd <> n_one then raise exception 'ASSERT 1 relinked % of %', n_upd, n_one; end if;
  select count(*) into n_left from public.invoices i join _rl r on r.id = i.id where i.customer_id is null;
  if n_left <> n_cand - n_one then raise exception 'ASSERT 2 left %', n_left; end if;
  raise notice 'invoice relink: candidates %, relinked %, skipped (0 or >1 match) %', n_cand, n_upd, n_left;
end $$;
