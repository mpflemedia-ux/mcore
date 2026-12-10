-- TEST ONLY (Maju Trading demo tenant) — everything runs inside a block that is always rolled back; nothing is kept.
-- Phase 1 controls as real API roles: stock_move, books lock (insert/update/delete), journal_lines RLS,
-- leave approvals, segregation of duties + owner override, supplier bill guard. Messages carry assert numbers only.
create or replace function pg_temp.act(p_uid uuid, p_role text, p_email text default null) returns void
language plpgsql as $$
begin
  perform set_config('role', 'none', true);
  if p_role is null then return; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_uid, 'role', p_role, 'email', coalesce(p_email, ''),
    'app_metadata', (select jsonb_build_object('tenant_id', u.tenant_id, 'role', lower(u.role)) from public.user_profiles u where u.id = p_uid))::text, true);
  perform set_config('role', p_role, true);
end $$;

create or replace function pg_temp.fails(p_sql text, p_pat text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm ~ p_pat;
end $$;

do $$
declare
  tid uuid; o uuid; s uuid; prod uuid; emp uuid; emp_mail text; sup uuid; acc1 uuid; acc2 uuid; je uuid; je2 uuid;
  lv uuid; cl uuid; pv uuid; bill uuid; r jsonb; n int; q numeric; q2 numeric; lockd date := current_date - 30;
begin
  begin
    select id into tid from public.tenants where name ilike 'maju trading%' and deleted_at is null order by created_at limit 1;
    select id into o from public.user_profiles where tenant_id = tid and lower(role) = 'owner' and deleted_at is null limit 1;
    select id into s from public.user_profiles where tenant_id = tid and lower(role) = 'staff' and deleted_at is null limit 1;
    select id, stock_qty into prod, q from public.products where tenant_id = tid and deleted_at is null order by created_at limit 1;
    select id, email into emp, emp_mail from public.employees where tenant_id = tid and deleted_at is null order by created_at limit 1;
    select id into sup from public.suppliers where tenant_id = tid order by created_at limit 1;
    select id into acc1 from public.chart_of_accounts where tenant_id = tid and coalesce(is_header, false) = false order by code limit 1;
    select id into acc2 from public.chart_of_accounts where tenant_id = tid and coalesce(is_header, false) = false and id <> acc1 order by code limit 1;
    if o is null or s is null or prod is null or emp is null or sup is null or acc2 is null then raise exception 'ASSERT 0 fixtures'; end if;
    q := coalesce(q, 0);

    -- I1/I2 stock_move: atomic stock + movement with the real columns
    perform pg_temp.act(s, 'authenticated');
    r := public.stock_move(prod, -2, 'out', 'invoice', null, 'TEST-INV', 'test');
    perform pg_temp.act(null, null);
    select stock_qty into q2 from public.products where id = prod;
    if q2 <> q - 2 then raise exception 'ASSERT 1 stock'; end if;
    if not exists (select 1 from public.stock_movements where product_id = prod and ref_no = 'TEST-INV' and qty_out = 2 and qty_in = 0
                   and qty_balance = q - 2 and movement_type = 'out' and created_by = s) then raise exception 'ASSERT 2 movement'; end if;
    perform pg_temp.act(s, 'authenticated');
    if not pg_temp.fails(format('select public.stock_move(%L, 1)', gen_random_uuid()), 'Product not found') then raise exception 'ASSERT 3 foreign product'; end if;
    perform pg_temp.act(null, null, null);
    perform set_config('role', 'anon', true);
    if not pg_temp.fails(format('select public.stock_move(%L, 1)', prod), 'permission denied') then raise exception 'ASSERT 4 anon'; end if;
    perform pg_temp.act(null, null);

    -- A2 books lock: fixtures dated inside the lock (bypass for setup only)
    perform set_config('mcore.books_lock_bypass', '1', true);
    insert into public.journal_entries (tenant_id, ref_no, entry_date, description, entry_type) values (tid, 'TEST-JE-OLD', lockd - 5, 'test old', 'manual') returning id into je;
    insert into public.journal_lines (tenant_id, entry_id, account_id, debit_amt, credit_amt) values (tid, je, acc1, 10, 0), (tid, je, acc2, 0, 10);
    update public.tenants set config = coalesce(config, '{}'::jsonb) || jsonb_build_object('books_lock_date', lockd::text) where id = tid;
    perform set_config('mcore.books_lock_bypass', '', true);

    perform pg_temp.act(o, 'authenticated');
    if not pg_temp.fails(format($q$insert into public.journal_entries (tenant_id, ref_no, entry_date, description) values (%L, 'TEST-JE-X', %L, 'x')$q$, tid, lockd), 'BOOKS_LOCKED') then raise exception 'ASSERT 5 insert in lock'; end if;
    update public.journal_entries set description = 'test old (memo)' where id = je;  -- memo only: allowed
    get diagnostics n = row_count; if n <> 1 then raise exception 'ASSERT 6 memo edit'; end if;
    if not pg_temp.fails(format('update public.journal_entries set deleted_at = now() where id = %L', je), 'BOOKS_LOCKED') then raise exception 'ASSERT 7 soft delete in lock'; end if;
    if not pg_temp.fails(format('update public.journal_entries set entry_date = current_date where id = %L', je), 'BOOKS_LOCKED') then raise exception 'ASSERT 8 move out of lock'; end if;
    if not pg_temp.fails(format('delete from public.journal_lines where entry_id = %L', je), 'BOOKS_LOCKED') then raise exception 'ASSERT 9 delete lines in lock'; end if;
    if not pg_temp.fails(format('update public.journal_lines set debit_amt = 11 where entry_id = %L and debit_amt = 10', je), 'BOOKS_LOCKED') then raise exception 'ASSERT 10 edit line in lock'; end if;
    insert into public.journal_entries (tenant_id, ref_no, entry_date, description, entry_type) values (tid, 'TEST-JE-NEW', current_date, 'test new', 'manual') returning id into je2;
    insert into public.journal_lines (tenant_id, entry_id, account_id, debit_amt, credit_amt) values (tid, je2, acc1, 5, 0), (tid, je2, acc2, 0, 5);

    -- A1 journal_lines: staff cannot edit or delete posted lines; owner can (open period)
    perform pg_temp.act(s, 'authenticated');
    update public.journal_lines set debit_amt = 6 where entry_id = je2 and debit_amt = 5;
    get diagnostics n = row_count; if n <> 0 then raise exception 'ASSERT 11 staff line edit'; end if;
    delete from public.journal_lines where entry_id = je2;
    get diagnostics n = row_count; if n <> 0 then raise exception 'ASSERT 12 staff line delete'; end if;
    perform pg_temp.act(o, 'authenticated');
    update public.journal_lines set description = 'ok' where entry_id = je2;
    get diagnostics n = row_count; if n <> 2 then raise exception 'ASSERT 13 owner line edit'; end if;
    perform pg_temp.act(null, null);
    update public.tenants set config = config - 'books_lock_date' where id = tid;

    -- H1 leave: staff cannot approve; owner can
    perform pg_temp.act(s, 'authenticated', emp_mail);
    if not pg_temp.fails(format($q$insert into public.leave_requests (tenant_id, employee_id, leave_type, start_date, end_date, days_count, status) values (%L, %L, 'annual', current_date + 40, current_date + 40, 1, 'approved')$q$, tid, emp), 'LEAVE_APPROVER_ONLY') then raise exception 'ASSERT 14 staff insert approved'; end if;
    insert into public.leave_requests (tenant_id, employee_id, leave_type, start_date, end_date, days_count, status) values (tid, emp, 'annual', current_date + 40, current_date + 40, 1, 'pending') returning id into lv;
    update public.leave_requests set is_half_day = true, days_count = 0.5 where id = lv;  -- edit own pending: allowed
    if not pg_temp.fails(format($q$update public.leave_requests set status = 'approved' where id = %L$q$, lv), 'LEAVE_APPROVER_ONLY') then raise exception 'ASSERT 15 staff self-approve'; end if;
    if not pg_temp.fails(format($q$update public.leave_requests set approved_by = %L where id = %L$q$, s, lv), 'LEAVE_APPROVER_ONLY') then raise exception 'ASSERT 16 staff approved_by'; end if;
    perform pg_temp.act(o, 'authenticated');
    update public.leave_requests set status = 'approved', approved_by = o where id = lv;
    get diagnostics n = row_count; if n <> 1 then raise exception 'ASSERT 17 owner approve'; end if;
    perform pg_temp.act(s, 'authenticated', emp_mail);
    if not pg_temp.fails(format($q$update public.leave_requests set status = 'pending' where id = %L$q$, lv), 'LEAVE_APPROVER_ONLY') then raise exception 'ASSERT 18 staff reopens decided'; end if;

    -- E1 claims: staff cannot approve; owner cannot self-approve without a reason; override works once
    insert into public.expense_claims (tenant_id, ref_no, claimed_by, description, claim_date, total_amount, status) values (tid, 'TEST-EXP-1', s, 'test', current_date, 10, 'pending') returning id into cl;
    begin
      update public.expense_claims set status = 'approved' where id = cl;  -- RLS: 0 rows, or trigger error
    exception when others then null; end;
    perform pg_temp.act(null, null);
    if exists (select 1 from public.expense_claims where id = cl and status = 'approved') then raise exception 'ASSERT 19 staff approves'; end if;
    perform pg_temp.act(s, 'authenticated');
    r := public.sod_check('expense_claims', cl);
    if r->>'code' is distinct from 'APPROVER_ROLE_REQUIRED' then raise exception 'ASSERT 20 sod_check staff'; end if;
    perform pg_temp.act(o, 'authenticated');
    r := public.sod_check('expense_claims', cl);
    if not (r->>'ok')::boolean then raise exception 'ASSERT 21 sod_check owner on staff claim'; end if;
    update public.expense_claims set status = 'approved' where id = cl;
    if not exists (select 1 from public.expense_claims where id = cl and approved_by = o and approved_at is not null) then raise exception 'ASSERT 22 approver stamped'; end if;
    r := public.sod_check('expense_claims', null);
    if r->>'code' is distinct from 'SOD_SELF_APPROVE' or not (r->>'can_override')::boolean then raise exception 'ASSERT 23 sod_check self'; end if;
    if not pg_temp.fails(format($q$insert into public.expense_claims (tenant_id, ref_no, claimed_by, description, claim_date, total_amount, status) values (%L, 'TEST-EXP-2', %L, 't', current_date, 5, 'approved')$q$, tid, o), 'SOD_SELF_APPROVE') then raise exception 'ASSERT 24 self approve blocked'; end if;
    if not pg_temp.fails(format($q$insert into public.sod_overrides (tenant_id, table_name, reason) values (%L, 'expense_claims', 'x')$q$, tid), 'check') then raise exception 'ASSERT 25 reason too short'; end if;
    insert into public.sod_overrides (tenant_id, table_name, reason) values (tid, 'expense_claims', 'Owner paid supplier from own card');
    insert into public.expense_claims (tenant_id, ref_no, claimed_by, description, claim_date, total_amount, status) values (tid, 'TEST-EXP-3', o, 't', current_date, 5, 'approved');
    if not exists (select 1 from public.sod_overrides where tenant_id = tid and used_at is not null and record_id is not null) then raise exception 'ASSERT 26 override consumed'; end if;
    if not pg_temp.fails(format($q$insert into public.expense_claims (tenant_id, ref_no, claimed_by, description, claim_date, total_amount, status) values (%L, 'TEST-EXP-4', %L, 't', current_date, 5, 'approved')$q$, tid, o), 'SOD_SELF_APPROVE') then raise exception 'ASSERT 27 override single use'; end if;
    perform pg_temp.act(null, null);
    if not exists (select 1 from public.audit_logs where tenant_id = tid and action = 'SOD_OVERRIDE') then raise exception 'ASSERT 28 audit'; end if;
    perform pg_temp.act(s, 'authenticated');
    if not pg_temp.fails(format($q$insert into public.sod_overrides (tenant_id, table_name, reason) values (%L, 'expense_claims', 'staff tries')$q$, tid), 'row-level') then raise exception 'ASSERT 29 staff override'; end if;

    -- V1/V2 vouchers: owner cannot approve own PV; paid only after approved
    perform pg_temp.act(o, 'authenticated');
    insert into public.payment_vouchers (tenant_id, ref_no, voucher_date, payee_name, amount, status, prepared_by, created_by) values (tid, 'TEST-PV-1', current_date, 'x', 10, 'draft', 'Someone', o) returning id into pv;
    if not pg_temp.fails(format($q$update public.payment_vouchers set status = 'approved', approved_by = 'Owner' where id = %L$q$, pv), 'SOD_SELF_APPROVE') then raise exception 'ASSERT 30 PV self approve'; end if;
    if not pg_temp.fails(format($q$update public.payment_vouchers set status = 'paid' where id = %L$q$, pv), 'PV_NOT_APPROVED') then raise exception 'ASSERT 31 pay before approve'; end if;
    perform pg_temp.act(null, null);
    update public.payment_vouchers set created_by = s where id = pv;
    perform pg_temp.act(o, 'authenticated');
    update public.payment_vouchers set status = 'approved', approved_by = 'Owner' where id = pv;
    update public.payment_vouchers set status = 'paid' where id = pv;
    get diagnostics n = row_count; if n <> 1 then raise exception 'ASSERT 32 approve then pay'; end if;

    -- Solo tenant exemption
    perform pg_temp.act(null, null);
    update public.user_profiles set deleted_at = now() where id = s;
    perform pg_temp.act(o, 'authenticated');
    insert into public.expense_claims (tenant_id, ref_no, claimed_by, description, claim_date, total_amount, status) values (tid, 'TEST-EXP-5', o, 't', current_date, 5, 'approved');
    perform pg_temp.act(null, null);
    update public.user_profiles set deleted_at = null where id = s;

    -- U2 supplier bills
    insert into public.supplier_bills (tenant_id, bill_no, supplier_id, bill_date, total, paid_amt, status) values (tid, 'TEST-BILL-1', sup, current_date, 100, 0, 'unpaid') returning id into bill;
    perform pg_temp.act(s, 'authenticated');
    if not public.emp__has_module('purchasing') and not public.emp__has_module('pur_bills') then
      if not pg_temp.fails(format('update public.supplier_bills set total = 1 where id = %L', bill), 'BILL_EDIT_DENIED') then raise exception 'ASSERT 33 staff edits bill'; end if;
      update public.supplier_bills set paid_amt = 40, status = 'partial' where id = bill;
      get diagnostics n = row_count; if n <> 1 then raise exception 'ASSERT 34 payment reflection'; end if;
    else
      perform pg_temp.act(null, null);
      update public.supplier_bills set paid_amt = 40, status = 'partial' where id = bill;
    end if;
    perform pg_temp.act(o, 'authenticated');
    if not pg_temp.fails(format('delete from public.supplier_bills where id = %L', bill), 'BILL_HAS_PAYMENTS') then raise exception 'ASSERT 35 delete paid bill'; end if;
    update public.supplier_bills set paid_amt = 0, status = 'unpaid' where id = bill;
    delete from public.supplier_bills where id = bill;
    perform pg_temp.act(null, null);
    if not exists (select 1 from public.supplier_bills where id = bill and deleted_at is not null) then raise exception 'ASSERT 36 delete became soft delete'; end if;

    raise exception 'ROLLBACK_OK';
  exception when others then
    if sqlerrm = 'ROLLBACK_OK' then raise notice 'Phase 1 tests: all passed (rolled back)';
    else raise; end if;
  end;
end $$;
