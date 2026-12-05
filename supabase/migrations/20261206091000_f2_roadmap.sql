-- F2 — OT approver without payroll write. No schema change. System Development row only.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('OT approval without payroll access: clean skip',
   'An OT approver without HR/finance payroll access gets an info toast (EN/BM) that payroll updates when HR runs or recalculates payroll; no silent RLS no-op (writes verify the row count). Payroll run post-pass and Salary Disbursement "Recalculate statutory" re-sum approved OT. Duplicate ot-payroll-resync script tag removed.',
   'hr')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'OT approval without payroll access: clean skip';
