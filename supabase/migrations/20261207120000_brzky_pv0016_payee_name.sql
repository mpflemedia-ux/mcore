-- DATA FIX (owner-approved 07/12/2026, Brzky Empire): PV-0016 (draft, split out of PVD-KWSP-DEC-2026-V2) carries a
-- free-text payee name with a dotless i (U+0131), so PDFs/filenames dropped a letter. Point it at the employee record
-- PV-0007 already links to: payee_name = that employee's name, payee_type 'employee', payee_id = that employee.
-- Amount, bank and everything else untouched. Public repo: matched by md5 only (no personal data in this file).
-- Aborts unless every guard holds. The soft-deleted V2 line and PVD-0006 are not touched.
do $$
declare
  tid constant uuid := 'c60f2b79-7132-48ed-b35d-72b0dfd9a973';
  eid constant uuid := 'a03e2e54-ee48-4aa2-85d0-1500760ba9ac';
  pid uuid; n int; ename text; bank_before text; v record;
begin
  select count(*) into n from public.payment_vouchers where tenant_id = tid and ref_no = 'PV-0016';
  if n <> 1 then raise exception 'GUARD 1 pv count %', n; end if;
  select id, md5(coalesce(bank_name, '') || '|' || coalesce(bank_account_no, '')) into pid, bank_before from public.payment_vouchers
    where tenant_id = tid and ref_no = 'PV-0016' and source = 'pvd_split' and status = 'draft' and amount = 3000
      and md5(payee_name) = 'c9aff70ca78c7d08f2c6446ca8fd69d7' and coalesce(payee_type, 'other') = 'other' and payee_id is null;
  if pid is null then raise exception 'GUARD 2 pv state changed'; end if;
  select name into ename from public.employees where id = eid and tenant_id = tid;
  if ename is null or md5(ename) <> '72d388743d8089f470ea69622a4ed732' then raise exception 'GUARD 3 employee'; end if;
  if not exists (select 1 from public.payment_vouchers where tenant_id = tid and ref_no = 'PV-0007' and payee_id = eid) then raise exception 'GUARD 4 PV-0007 link'; end if;

  update public.payment_vouchers set payee_name = ename, payee_type = 'employee', payee_id = eid, updated_at = now()
    where id = pid and tenant_id = tid and status = 'draft';

  -- verify (assert numbers only in the public log)
  select * into v from public.payment_vouchers where id = pid;
  if md5(v.payee_name) <> '72d388743d8089f470ea69622a4ed732' then raise exception 'VERIFY 1 name hash'; end if;
  if position(chr(305) in v.payee_name) > 0 then raise exception 'VERIFY 2 dotless i'; end if;
  if v.payee_type <> 'employee' or v.payee_id <> eid then raise exception 'VERIFY 3 link'; end if;
  if v.amount <> 3000 or v.status <> 'draft' or md5(coalesce(v.bank_name, '') || '|' || coalesce(v.bank_account_no, '')) <> bank_before then raise exception 'VERIFY 4 untouched'; end if;
  raise notice 'PV-0016 payee fix: ALL 4 VERIFY PASSED';
end $$;
