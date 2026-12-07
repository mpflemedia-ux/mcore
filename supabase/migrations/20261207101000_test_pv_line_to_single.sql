-- TEST ONLY (Maju Trading demo tenant) — everything below runs inside a savepoint that is always rolled back.
-- Asserts pv__line_to_single on a signed demo PVD (+ a no-signature case and the guards). Messages carry assert numbers only:
-- no names, no amounts, no bank numbers in the public Actions log. Nothing is kept.
do $$
declare
  tid uuid; brz uuid; bid uuid; l1 uuid; l2 uuid; r jsonb; r2 jsonb; v record; ln record; bb record; n int; ok boolean;
begin
  begin
    select id into tid from public.tenants where name ilike 'maju trading%' order by created_at limit 1;
    if tid is null then raise exception 'ASSERT 0 demo tenant missing'; end if;
    select tenant_id into brz from public.payment_voucher_batches where ref_no = 'PVD-KWSP-DEC-2026-V2' and deleted_at is null limit 1;
    -- T1 pv__next_ref ignores custom refs (PV-YYYYMMDD-…) and gives max(PV-####)+1 for Brzky
    if public.pv__next_ref(brz, 'PV') is distinct from 'PV-' || lpad(((select max((substring(ref_no from '^PV-(\d+)$'))::int) from public.payment_vouchers
         where tenant_id = brz and ref_no ~ '^PV-\d+$') + 1)::text, 4, '0')
       or public.pv__next_ref(brz, 'PV') !~ '^PV-\d{4}$' then raise exception 'ASSERT 1 next ref'; end if;

    -- fixture: demo PVD PV-2601-0002 (draft, 2 signatures, 1 line) + a second line + an open sign link
    select id into bid from public.payment_voucher_batches where tenant_id = tid and ref_no = 'PV-2601-0002' and deleted_at is null;
    if bid is null then raise exception 'ASSERT 2 fixture batch'; end if;
    select id into l1 from public.payment_voucher_batch_lines where batch_id = bid and deleted_at is null order by sort_order limit 1;
    insert into public.payment_voucher_batch_lines (tenant_id, batch_id, sort_order, payee_name, amount, payment_method, bank_name, bank_account_no, description, payee_type, category, pay_status)
    values (tid, bid, 99, 'Test payee B', 100, 'Bank Transfer', 'Test Bank', '0000', 'Test line', 'other', 'other', 'unpaid') returning id into l2;
    update public.payment_voucher_batches set status = 'pending', total_amount = (select sum(amount) from public.payment_voucher_batch_lines where batch_id = bid), line_count = 2 where id = bid;
    insert into public.pv_sign_links (tenant_id, doc_kind, doc_id, role, token_hash) values (tid, 'pvd', bid, 'checked', md5(random()::text) || md5(random()::text));
    select count(*) into n from public.pv_signatures where doc_kind = 'pvd' and doc_id = bid and voided_at is null;
    if n < 1 then raise exception 'ASSERT 3 fixture signatures'; end if;
    select * into ln from public.payment_voucher_batch_lines where id = l1;

    r := public.pv__line_to_single(l1, 'TEST reason', null);
    select * into bb from public.payment_voucher_batches where id = bid;
    select * into v from public.payment_vouchers where id = (r->>'pv_id')::uuid;
    -- T4 batch: total = remaining line, line_count 1, required_sigs from pv__required_roles, Draft, reset_reason
    if bb.total_amount <> 100 or bb.line_count <> 1 then raise exception 'ASSERT 4 batch total/count'; end if;
    if bb.required_sigs <> array_length(public.pv__required_roles(tid, 100), 1) then raise exception 'ASSERT 5 required_sigs'; end if;
    if bb.status <> 'draft' or bb.reset_reason <> 'TEST reason' or bb.approved_at is not null then raise exception 'ASSERT 6 batch status'; end if;
    -- T7 signatures voided with reason, links revoked
    if exists (select 1 from public.pv_signatures where doc_kind = 'pvd' and doc_id = bid and voided_at is null) then raise exception 'ASSERT 7 sigs active'; end if;
    if (select count(*) from public.pv_signatures where doc_kind = 'pvd' and doc_id = bid and void_reason = 'TEST reason') <> n then raise exception 'ASSERT 8 void_reason'; end if;
    if exists (select 1 from public.pv_sign_links where doc_kind = 'pvd' and doc_id = bid and revoked_at is null) then raise exception 'ASSERT 9 links'; end if;
    if (r->>'voided')::int <> n or not (r->>'reset')::boolean then raise exception 'ASSERT 10 result'; end if;
    -- T11 new PV: draft, fields copied, not linked to the batch, source pvd_split, numeric ref, no signatures
    if v.id is null or v.status <> 'draft' or v.tenant_id <> tid then raise exception 'ASSERT 11 pv status'; end if;
    if v.payee_name is distinct from ln.payee_name or v.amount <> ln.amount or v.bank_name is distinct from ln.bank_name
       or v.bank_account_no is distinct from ln.bank_account_no or v.payment_method is distinct from ln.payment_method
       or v.category is distinct from ln.category or v.payee_type is distinct from coalesce(ln.payee_type, 'other')
       or v.description is distinct from coalesce(nullif(ln.description, ''), bb.title) then raise exception 'ASSERT 12 pv fields'; end if;
    if v.batch_id is not null or v.batch_line_id is not null or v.source <> 'pvd_split' or v.source_ref <> bid then raise exception 'ASSERT 13 pv links'; end if;
    if v.ref_no !~ '^PV-\d{4,}$' or v.ref_no <> r->>'pv_ref' then raise exception 'ASSERT 14 pv ref'; end if;
    if exists (select 1 from public.pv_signatures where doc_kind = 'pv' and doc_id = v.id) then raise exception 'ASSERT 15 pv sigs'; end if;
    -- T16 line soft-deleted, linked to the new PV; other line untouched
    if not exists (select 1 from public.payment_voucher_batch_lines where id = l1 and deleted_at is not null and voucher_id = v.id) then raise exception 'ASSERT 16 line soft delete'; end if;
    if not exists (select 1 from public.payment_voucher_batch_lines where id = l2 and deleted_at is null and voucher_id is null) then raise exception 'ASSERT 17 other line'; end if;
    -- T18 notification rows (approvers + creator), no amount text
    if not exists (select 1 from public.notifications where ref_table = 'payment_voucher_batches' and ref_id = bid and type = 'approval.pv_reset') then raise exception 'ASSERT 18 notification'; end if;
    if exists (select 1 from public.notifications where ref_id = bid and type = 'approval.pv_reset' and (title ~ 'RM' or body ~ 'RM')) then raise exception 'ASSERT 19 amount in notification'; end if;
    -- T20 guard: the last remaining line cannot be moved
    ok := false; begin perform public.pv__line_to_single(l2, null, null); exception when others then ok := true; end;
    if not ok then raise exception 'ASSERT 20 last line guard'; end if;
    -- T21 guard: an already-moved line cannot be moved again
    ok := false; begin perform public.pv__line_to_single(l1, null, null); exception when others then ok := true; end;
    if not ok then raise exception 'ASSERT 21 moved line guard'; end if;
    -- T22 pv_sign_reset scope (lines with deleted_at is null) excludes the moved line, so its PV is never voided by a later reset
    -- (pv_sign_reset needs a signed-in approver; assert its new line filter keeps the moved line out of its scope)
    if exists (select 1 from public.payment_voucher_batch_lines x where x.batch_id = bid and x.deleted_at is null and x.voucher_id = v.id) then raise exception 'ASSERT 22 reset filter'; end if;
    -- T23 no-signature draft case: no reset, totals still recomputed
    insert into public.payment_voucher_batch_lines (tenant_id, batch_id, sort_order, payee_name, amount, payment_method, category, pay_status)
    values (tid, bid, 100, 'Test payee C', 50, 'Cash', 'other', 'unpaid') returning id into l1;
    r2 := public.pv__line_to_single(l1, null, null);
    if (r2->>'reset')::boolean or (r2->>'voided')::int <> 0 or (r2->>'line_count')::int <> 1 or (r2->>'total')::numeric <> 100 then raise exception 'ASSERT 23 no-sig case'; end if;
    -- T24 sd / svc lines are blocked
    update public.payment_voucher_batch_lines set source = 'sd' where id = l2;
    insert into public.payment_voucher_batch_lines (tenant_id, batch_id, sort_order, payee_name, amount, payment_method, category, pay_status)
    values (tid, bid, 101, 'Test payee D', 10, 'Cash', 'other', 'unpaid');
    ok := false; begin perform public.pv__line_to_single(l2, null, null); exception when others then ok := true; end;
    if not ok then raise exception 'ASSERT 24 sd guard'; end if;
    -- T25 RPC refuses anon / no session
    ok := false; begin perform public.pv_line_to_single(l2, null); exception when others then ok := true; end;
    if not ok then raise exception 'ASSERT 25 rpc auth'; end if;

    raise notice 'ALL 25 ASSERTS PASSED';
    raise exception 'TEST_ROLLBACK_OK';
  exception when others then
    if sqlerrm <> 'TEST_ROLLBACK_OK' then raise; end if;
  end;
end $$;
-- prove nothing was kept: zero rows of the test data remain
select count(*) as leftover from public.payment_voucher_batch_lines where payee_name like 'Test payee %';
