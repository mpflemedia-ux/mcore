-- DATA FIX (owner-approved 07/12/2026, Brzky Empire): move the RM3,000 "Ansuran ke-3" payee line out of
-- PVD-KWSP-DEC-2026-V2 into its own draft single PV, via the same function the in-app "Make single PV" button uses.
-- The 2 active batch signatures are voided with the reason below, its sign links revoked, the batch goes back to Draft.
-- Public repo: the payee is matched by md5 of name + description (no personal data in this file). Aborts unless exactly
-- one line matches every guard and the batch is still the 3-payee RM4,000 version. PVD-0006 is not touched.
do $$
declare
  bid uuid; lid uuid; n int; r jsonb; b record; v record; ln record; nsig_before int;
begin
  select count(*) into n from public.payment_voucher_batches where ref_no = 'PVD-KWSP-DEC-2026-V2' and deleted_at is null;
  if n <> 1 then raise exception 'GUARD batch count %', n; end if;
  select id into bid from public.payment_voucher_batches where ref_no = 'PVD-KWSP-DEC-2026-V2' and deleted_at is null
    and status = 'pending' and total_amount = 4000 and line_count = 3;
  if bid is null then raise exception 'GUARD batch state changed'; end if;
  if (select count(*) from public.payment_voucher_batch_lines where batch_id = bid and deleted_at is null) <> 3 then raise exception 'GUARD active lines'; end if;
  select count(*) into n from public.payment_voucher_batch_lines
    where batch_id = bid and md5(payee_name) = 'c9aff70ca78c7d08f2c6446ca8fd69d7' and md5(description) = '6c71b48d2899d82de7aadbeedc920d89'
      and amount = 3000 and pay_status = 'unpaid' and voucher_id is null and deleted_at is null;
  if n <> 1 then raise exception 'GUARD line match %', n; end if;
  select id into lid from public.payment_voucher_batch_lines
    where batch_id = bid and md5(payee_name) = 'c9aff70ca78c7d08f2c6446ca8fd69d7' and md5(description) = '6c71b48d2899d82de7aadbeedc920d89'
      and amount = 3000 and pay_status = 'unpaid' and voucher_id is null and deleted_at is null;
  select * into ln from public.payment_voucher_batch_lines where id = lid;
  select count(*) into nsig_before from public.pv_signatures where doc_kind = 'pvd' and doc_id = bid and voided_at is null;

  r := public.pv__line_to_single(lid, 'Penerima dipindah ke PV tunggal atas arahan pemilik', null);

  -- verify (assert numbers only in the public log)
  select * into b from public.payment_voucher_batches where id = bid;
  select * into v from public.payment_vouchers where id = (r->>'pv_id')::uuid;
  if b.total_amount <> 1000 or b.line_count <> 2 or b.status <> 'draft' then raise exception 'VERIFY 1 batch'; end if;
  if (select count(*) from public.payment_voucher_batch_lines where batch_id = bid and deleted_at is null) <> 2 then raise exception 'VERIFY 2 lines'; end if;
  if exists (select 1 from public.pv_signatures where doc_kind = 'pvd' and doc_id = bid and voided_at is null) then raise exception 'VERIFY 3 sigs'; end if;
  if (select count(*) from public.pv_signatures where doc_kind = 'pvd' and doc_id = bid and void_reason = 'Penerima dipindah ke PV tunggal atas arahan pemilik') <> nsig_before then raise exception 'VERIFY 4 void reason'; end if;
  if exists (select 1 from public.pv_sign_links where doc_kind = 'pvd' and doc_id = bid and revoked_at is null) then raise exception 'VERIFY 5 links'; end if;
  if v.id is null or v.status <> 'draft' or v.amount <> 3000 or v.category <> 'statutory' or v.source <> 'pvd_split' or v.source_ref <> bid
     or v.payee_name is distinct from ln.payee_name or v.bank_name is distinct from ln.bank_name or v.bank_account_no is distinct from ln.bank_account_no
     or v.payment_method is distinct from ln.payment_method or v.description is distinct from ln.description or v.tenant_id <> b.tenant_id then raise exception 'VERIFY 6 pv'; end if;
  if not exists (select 1 from public.payment_voucher_batch_lines where id = lid and deleted_at is not null and voucher_id = v.id) then raise exception 'VERIFY 7 line'; end if;
  if not exists (select 1 from public.notifications where ref_id = bid and type = 'approval.pv_reset') then raise exception 'VERIFY 8 notifications'; end if;
end $$;
