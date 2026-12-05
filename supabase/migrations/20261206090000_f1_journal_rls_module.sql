-- F1 — Journal write RLS by module (user_profiles + emp__has_module), not by JWT role.
-- Plain idempotent statements; no new functions; no DO blocks. Platform-admin policies, platform_admin_all and the
-- RESTRICTIVE pa_vo_ins / pa_vo_upd / pa_vo_del (view-only support guard) are NOT touched.
-- Module list = every module whose screen posts or soft-deletes journals (trace in the report):
--   accounting, acc_journal, acc_ob, acc_expense, acc_petty, acc_reconcile, acc_fixed_assets, sales, sales_cn, pos, purchasing, pur_bills, vouchers, voucher_pvd, hr_payroll, hr_disbursement, hr_advance, sales_plan
-- emp__has_module: owner/admin/platform_admin → '*'; 'hr' parent covers hr_*; same rules as canAccess().

-- ═════ F1a) READ-ONLY PREVIEW — current journal policies ═════
select tablename, policyname, permissive, roles, cmd, qual, with_check from pg_policies
where schemaname = 'public' and tablename in ('journal_entries','journal_lines') order by 1, 2;
-- users who could NOT post journals before and can after (role not owner/admin/manager but has a posting module)
select up.tenant_id, up.role, count(*) as users from public.user_profiles up
where up.deleted_at is null and lower(trim(coalesce(up.role,''))) not in ('owner','admin','manager','platform_admin')
group by 1, 2 order by 1, 2;

-- ═════ F1b) [NEEDS OK: DROP POLICY] replace the JWT-role write policies ═════
DROP POLICY IF EXISTS je_accountant_write ON public.journal_entries;
DROP POLICY IF EXISTS je_accountant_update ON public.journal_entries;
DROP POLICY IF EXISTS jl_accountant_write ON public.journal_lines;

DROP POLICY IF EXISTS je_module_insert ON public.journal_entries;
CREATE POLICY je_module_insert ON public.journal_entries FOR INSERT TO authenticated
  WITH CHECK (tenant_id = public.get_my_tenant_id() AND (
    EXISTS (SELECT 1 FROM public.user_profiles up WHERE up.id = auth.uid() AND up.deleted_at IS NULL AND lower(trim(up.role)) IN ('owner','admin','manager'))
    OR (SELECT public.emp__has_module('accounting'))
    OR (SELECT public.emp__has_module('acc_journal'))
    OR (SELECT public.emp__has_module('acc_ob'))
    OR (SELECT public.emp__has_module('acc_expense'))
    OR (SELECT public.emp__has_module('acc_petty'))
    OR (SELECT public.emp__has_module('acc_reconcile'))
    OR (SELECT public.emp__has_module('acc_fixed_assets'))
    OR (SELECT public.emp__has_module('sales'))
    OR (SELECT public.emp__has_module('sales_cn'))
    OR (SELECT public.emp__has_module('pos'))
    OR (SELECT public.emp__has_module('purchasing'))
    OR (SELECT public.emp__has_module('pur_bills'))
    OR (SELECT public.emp__has_module('vouchers'))
    OR (SELECT public.emp__has_module('voucher_pvd'))
    OR (SELECT public.emp__has_module('hr_payroll'))
    OR (SELECT public.emp__has_module('hr_disbursement'))
    OR (SELECT public.emp__has_module('hr_advance'))
    OR (SELECT public.emp__has_module('sales_plan'))
  ));

DROP POLICY IF EXISTS je_module_update ON public.journal_entries;
CREATE POLICY je_module_update ON public.journal_entries FOR UPDATE TO authenticated
  USING (tenant_id = public.get_my_tenant_id() AND (
    EXISTS (SELECT 1 FROM public.user_profiles up WHERE up.id = auth.uid() AND up.deleted_at IS NULL AND lower(trim(up.role)) IN ('owner','admin','manager'))
    OR (SELECT public.emp__has_module('accounting'))
    OR (SELECT public.emp__has_module('acc_journal'))
    OR (SELECT public.emp__has_module('acc_ob'))
    OR (SELECT public.emp__has_module('acc_expense'))
    OR (SELECT public.emp__has_module('acc_petty'))
    OR (SELECT public.emp__has_module('acc_reconcile'))
    OR (SELECT public.emp__has_module('acc_fixed_assets'))
    OR (SELECT public.emp__has_module('sales'))
    OR (SELECT public.emp__has_module('sales_cn'))
    OR (SELECT public.emp__has_module('pos'))
    OR (SELECT public.emp__has_module('purchasing'))
    OR (SELECT public.emp__has_module('pur_bills'))
    OR (SELECT public.emp__has_module('vouchers'))
    OR (SELECT public.emp__has_module('voucher_pvd'))
    OR (SELECT public.emp__has_module('hr_payroll'))
    OR (SELECT public.emp__has_module('hr_disbursement'))
    OR (SELECT public.emp__has_module('hr_advance'))
    OR (SELECT public.emp__has_module('sales_plan'))
  ))
  WITH CHECK (tenant_id = public.get_my_tenant_id() AND (
    EXISTS (SELECT 1 FROM public.user_profiles up WHERE up.id = auth.uid() AND up.deleted_at IS NULL AND lower(trim(up.role)) IN ('owner','admin','manager'))
    OR (SELECT public.emp__has_module('accounting'))
    OR (SELECT public.emp__has_module('acc_journal'))
    OR (SELECT public.emp__has_module('acc_ob'))
    OR (SELECT public.emp__has_module('acc_expense'))
    OR (SELECT public.emp__has_module('acc_petty'))
    OR (SELECT public.emp__has_module('acc_reconcile'))
    OR (SELECT public.emp__has_module('acc_fixed_assets'))
    OR (SELECT public.emp__has_module('sales'))
    OR (SELECT public.emp__has_module('sales_cn'))
    OR (SELECT public.emp__has_module('pos'))
    OR (SELECT public.emp__has_module('purchasing'))
    OR (SELECT public.emp__has_module('pur_bills'))
    OR (SELECT public.emp__has_module('vouchers'))
    OR (SELECT public.emp__has_module('voucher_pvd'))
    OR (SELECT public.emp__has_module('hr_payroll'))
    OR (SELECT public.emp__has_module('hr_disbursement'))
    OR (SELECT public.emp__has_module('hr_advance'))
    OR (SELECT public.emp__has_module('sales_plan'))
  ));

-- journal_lines: insert (posting), update, delete (manual-journal edit replaces its lines)
DROP POLICY IF EXISTS jl_module_write ON public.journal_lines;
CREATE POLICY jl_module_write ON public.journal_lines FOR ALL TO authenticated
  USING (tenant_id = public.get_my_tenant_id() AND (
    EXISTS (SELECT 1 FROM public.user_profiles up WHERE up.id = auth.uid() AND up.deleted_at IS NULL AND lower(trim(up.role)) IN ('owner','admin','manager'))
    OR (SELECT public.emp__has_module('accounting'))
    OR (SELECT public.emp__has_module('acc_journal'))
    OR (SELECT public.emp__has_module('acc_ob'))
    OR (SELECT public.emp__has_module('acc_expense'))
    OR (SELECT public.emp__has_module('acc_petty'))
    OR (SELECT public.emp__has_module('acc_reconcile'))
    OR (SELECT public.emp__has_module('acc_fixed_assets'))
    OR (SELECT public.emp__has_module('sales'))
    OR (SELECT public.emp__has_module('sales_cn'))
    OR (SELECT public.emp__has_module('pos'))
    OR (SELECT public.emp__has_module('purchasing'))
    OR (SELECT public.emp__has_module('pur_bills'))
    OR (SELECT public.emp__has_module('vouchers'))
    OR (SELECT public.emp__has_module('voucher_pvd'))
    OR (SELECT public.emp__has_module('hr_payroll'))
    OR (SELECT public.emp__has_module('hr_disbursement'))
    OR (SELECT public.emp__has_module('hr_advance'))
    OR (SELECT public.emp__has_module('sales_plan'))
  ))
  WITH CHECK (tenant_id = public.get_my_tenant_id() AND (
    EXISTS (SELECT 1 FROM public.user_profiles up WHERE up.id = auth.uid() AND up.deleted_at IS NULL AND lower(trim(up.role)) IN ('owner','admin','manager'))
    OR (SELECT public.emp__has_module('accounting'))
    OR (SELECT public.emp__has_module('acc_journal'))
    OR (SELECT public.emp__has_module('acc_ob'))
    OR (SELECT public.emp__has_module('acc_expense'))
    OR (SELECT public.emp__has_module('acc_petty'))
    OR (SELECT public.emp__has_module('acc_reconcile'))
    OR (SELECT public.emp__has_module('acc_fixed_assets'))
    OR (SELECT public.emp__has_module('sales'))
    OR (SELECT public.emp__has_module('sales_cn'))
    OR (SELECT public.emp__has_module('pos'))
    OR (SELECT public.emp__has_module('purchasing'))
    OR (SELECT public.emp__has_module('pur_bills'))
    OR (SELECT public.emp__has_module('vouchers'))
    OR (SELECT public.emp__has_module('voucher_pvd'))
    OR (SELECT public.emp__has_module('hr_payroll'))
    OR (SELECT public.emp__has_module('hr_disbursement'))
    OR (SELECT public.emp__has_module('hr_advance'))
    OR (SELECT public.emp__has_module('sales_plan'))
  ));

-- je_admin_delete (owner/admin hard delete) is KEPT unchanged: the only remaining hard-delete path is
-- "Delete All Bank Recon Data" (now Owner/Admin-gated in the app). All other journal removals are soft deletes (deleted_at).

-- ═════ F1c) READ-ONLY VERIFY ═════
select tablename, policyname, permissive, roles, cmd from pg_policies
where schemaname = 'public' and tablename in ('journal_entries','journal_lines') order by 1, 2;
-- expect: je_module_insert, je_module_update, je_admin_delete, jl_module_write, *_platform_admin, platform_admin_all, pa_vo_* ; no *_accountant_*

-- ═════ System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Journal write RLS by module (not JWT role)',
   'journal_entries INSERT/UPDATE and journal_lines write allowed for same-tenant users whose role is owner/admin/manager (user_profiles) or who hold a module that posts journals (accounting + acc_* children, sales, sales_cn, pos, purchasing, pur_bills, vouchers, voucher_pvd, hr_payroll, hr_disbursement, hr_advance, sales_plan) via emp__has_module. Platform admin + view-only support guards kept. Expense / invoice / bill / PV / payroll-record journal clears are now soft deletes; Delete All Bank Recon Data is Owner/Admin only.',
   'Security')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Journal write RLS by module (not JWT role)';
