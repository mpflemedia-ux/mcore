-- F3 — Payroll records with no active journal. READ-ONLY previews only: nothing here writes.
-- Posting is done in the app (Settings → Backfill Historical Journals → Preview, then Run) — [NEEDS OK before anyone runs it live].

-- ═════ F3a) READ-ONLY — records with no active journal + expected journal totals ═════
-- expected_debit  = basic + allowances + OT + commission + employer EPF/SOCSO/EIS − deductions   (Salary/Commission/OT expense side)
-- expected_credit = net pay + EPF + SOCSO + EIS (both shares) + PCB + zakat + advance            (cash + payables side)
-- balanced = both sides equal → backfill will post; otherwise backfill lists the record under errors (not posted).
select t.name as tenant, pr.month, pr.year, e.name as employee, pr.id as payroll_record_id, pr.generated_at,
  round(coalesce(pr.basic_salary,0) + coalesce(pr.allowance_1,0) + coalesce(pr.allowance_2,0) + coalesce(pr.allowance_3,0)
      + coalesce(pr.ot_amount,0) + coalesce(pr.commission,0)
      + coalesce(pr.epf_employer,0) + coalesce(pr.socso_employer,0) + coalesce(pr.eis_employer,0)
      - coalesce(pr.deduction_1,0) - coalesce(pr.deduction_2,0), 2) as expected_debit,
  round(coalesce(pr.net_pay,0) + coalesce(pr.epf_employee,0) + coalesce(pr.epf_employer,0)
      + coalesce(pr.socso_employee,0) + coalesce(pr.socso_employer,0) + coalesce(pr.eis_employee,0) + coalesce(pr.eis_employer,0)
      + coalesce(pr.pcb,0) + coalesce(pr.zakat,0) + coalesce(pr.advance,0), 2) as expected_credit,
  pr.net_pay
from public.payroll_records pr
join public.tenants t on t.id = pr.tenant_id
left join public.employees e on e.id = pr.employee_id
where not exists (select 1 from public.journal_entries je
                  where je.source_table = 'payroll_records' and je.source_id = pr.id and je.deleted_at is null)
order by 1, 3, 2, 4;

-- per tenant/period summary (expect: Clore Health And Beauty 09/2026 = 13 / net 23,143.95; Maju Trading 11/2026 = 4; Phion 10/2026 = 1)
select t.name as tenant, pr.month, pr.year, count(*) as records, sum(pr.net_pay) as net_pay
from public.payroll_records pr join public.tenants t on t.id = pr.tenant_id
where not exists (select 1 from public.journal_entries je where je.source_table = 'payroll_records' and je.source_id = pr.id and je.deleted_at is null)
group by 1, 2, 3 order by 1, 3, 2;

-- ═════ F3b) READ-ONLY — root cause check per tenant ═════
-- (1) missing default accounts → _postPayrollJournal skips (returns null)
select t.name as tenant, k.key as missing_mapping
from (select distinct pr.tenant_id from public.payroll_records pr
      where not exists (select 1 from public.journal_entries je where je.source_table = 'payroll_records' and je.source_id = pr.id and je.deleted_at is null)) x
join public.tenants t on t.id = x.tenant_id
cross join (values ('salary_expense'),('cash'),('epf_payable'),('socso_payable'),('eis_payable'),('pcb_payable')) k(key)
where not exists (select 1 from public.default_account_mappings m where m.tenant_id = x.tenant_id and m.mapping_key = k.key and m.account_id is not null)
order by 1, 2;
-- (2) who ran payroll (audit_logs 'create' on payroll_records — the old run logged the employee id) and their role:
--     role not owner/admin/manager → journal INSERT was refused by je_accountant_write (JWT role gate) and the old code only console.error'd it.
select distinct t.name as tenant, pr.month, pr.year, up.role as runner_role, al.created_at::date as run_date
from public.payroll_records pr
join public.tenants t on t.id = pr.tenant_id
join public.audit_logs al on al.tenant_id = pr.tenant_id and al.table_name = 'payroll_records' and al.action = 'create'
  and (al.record_id = pr.employee_id::text or al.record_id = pr.id::text)
left join public.user_profiles up on up.id = al.user_id
where not exists (select 1 from public.journal_entries je where je.source_table = 'payroll_records' and je.source_id = pr.id and je.deleted_at is null)
order by 1, 3, 2;

-- ═════ F3c) READ-ONLY VERIFY (after the in-app backfill) — expect 0 rows ═════
select pr.tenant_id, pr.month, pr.year, count(*) from public.payroll_records pr
where not exists (select 1 from public.journal_entries je where je.source_table = 'payroll_records' and je.source_id = pr.id and je.deleted_at is null)
group by 1, 2, 3;
-- and still one active journal per record:
select tenant_id, source_id, count(*) from public.journal_entries
where source_table = 'payroll_records' and deleted_at is null group by 1, 2 having count(*) > 1;

-- ═════ System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Payroll journal backfill uses the stored row',
   'Backfill Historical Journals (Settings) posts payroll from the full stored payroll_records row (incl. OT + commission), one active journal per record (_journalAlreadyPosted ignores soft-deleted), period lock respected. Payroll run counts a skipped journal (missing default accounts / lock) as a failure and shows the toast. Read-only SQL lists records without a journal + expected totals.',
   'hr')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Payroll journal backfill uses the stored row';
