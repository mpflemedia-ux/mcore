-- Audit Phase 4 — Payroll: duplicate payroll journal cleanup (soft delete only) + System Development.
-- WRITE-ONLY: run manually in Supabase SQL Editor. No DO blocks. Reports/ledgers already filter journal_entries.deleted_at
-- (P&L, Balance Sheet, Trial Balance, Journal list, dashboard P&L, SST/custom reports) so soft-deleted copies drop out.

-- ═════ 4a) READ-ONLY PREVIEW — which copy is kept (newest) and which are soft-deleted; locked periods flagged ═════
select t.name as tenant, d.source_id as payroll_record_id, d.id as entry_id, d.ref_no, d.entry_date, d.created_at,
       (select sum(l.debit_amt) from public.journal_lines l where l.entry_id = d.id) as total_debit,
       case when d.rn = 1 then 'KEEP' else 'SOFT-DELETE' end as action,
       (nullif(t.config->>'books_lock_date', '') is not null
        and d.entry_date <= (t.config->>'books_lock_date')::date) as in_locked_period
from (
  select je.*, row_number() over (partition by je.tenant_id, je.source_id order by je.created_at desc nulls last, je.entry_date desc, je.id desc) as rn,
         count(*) over (partition by je.tenant_id, je.source_id) as n
  from public.journal_entries je
  where je.source_table = 'payroll_records' and je.deleted_at is null
) d
join public.tenants t on t.id = d.tenant_id
where d.n > 1
order by 1, 2, d.rn;

-- RLS check: the payroll run now soft-deletes the previous payroll journal before re-posting (UPDATE journal_entries).
select policyname, permissive, roles, cmd, qual from pg_policies where schemaname = 'public' and tablename = 'journal_entries' order by 1;

-- ═════ 4b) [NEEDS OK] Soft-delete older duplicate copies (newest kept). Entries inside a locked period are NOT touched. ═════
update public.journal_entries je
set deleted_at = now()
from (
  select x.id, row_number() over (partition by x.tenant_id, x.source_id order by x.created_at desc nulls last, x.entry_date desc, x.id desc) as rn
  from public.journal_entries x
  where x.source_table = 'payroll_records' and x.deleted_at is null
) d, public.tenants t
where je.id = d.id and d.rn > 1 and t.id = je.tenant_id
  and not (nullif(t.config->>'books_lock_date', '') is not null and je.entry_date <= (t.config->>'books_lock_date')::date);

-- ═════ 4c) READ-ONLY VERIFY — expect 0 rows (or only locked-period ones) ═════
select tenant_id, source_id, count(*) from public.journal_entries
where source_table = 'payroll_records' and deleted_at is null group by 1, 2 having count(*) > 1;

-- ═════ System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('PCB RM400 rebate + zakat offset + EPF 60+ 4%',
   '_calcPayroll: RM400 individual rebate when chargeable income <= RM35,000; zakat reduces PCB (PCB = max(0, PCB - zakat), zakat deducted once); EPF employer age 60+ = 4% flat. HR disclaimers/payslip PCB note updated (EN/BM). Payroll journal adds a zakat credit only when the entry is short by exactly the zakat.',
   'hr'),
  ('Payroll re-run: no duplicate journals, keep partial payments',
   'Re-running payroll keeps amount_paid / payment_note; balance recalculated. Journal posted once per payroll record from the stored row after the OT pass; older active journal soft-deleted (deleted_at) first; locked periods untouched. Bilingual toast when a journal fails. One-off SQL soft-deletes existing duplicate copies (newest kept).',
   'hr'),
  ('OT in SOCSO/EIS/PCB wages',
   'Approved overtime counts as SOCSO/EIS wage and PCB-taxable income (not EPF wage) in the payroll run, the OT approve/reject resync (delta on stored statutory, manual SD edits kept) and Salary Disbursement "Recalculate statutory".',
   'hr')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed'
where title in ('PCB RM400 rebate + zakat offset + EPF 60+ 4%', 'Payroll re-run: no duplicate journals, keep partial payments', 'OT in SOCSO/EIS/PCB wages');
