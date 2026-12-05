-- Backfill payroll journals for payroll_records that have NO active journal (approved by Mike; expected 18 rows:
-- Clore Health And Beauty 09/2026 ×13, Maju Trading 11/2026 ×4, Phion 10/2026 ×1).
-- Server-side mirror of the app path (nobody can log in as each tenant owner):
--   _backfillHistoricalJournals (app/index.html ~17063) → _postPayrollJournal (~31771) [wrapped by payslip-pay-date.js
--   wrapPostJournal: entryDate = pay_date] → _postJournalEntry (~16845) → auditLog (~3983).
-- Same default_account_mappings keys, same line order / fold-in rules (commission, OT, advance, zakat), description
-- "Payroll MM/YYYY", entry_type 'auto', source_table/source_id, created_by = tenant owner (the user who would click
-- Backfill). ref_no: the app calls rpc next_ref_no({doc_type}) but the live function takes p_doc_type (and reads the
-- caller's JWT tenant), so the app always lands on _genFallbackRefNo (~4237): JNL-<max(^JNL-(\d+)$)+1, padded 4>.
-- Idempotent: only records with no active journal. In-transaction asserts: candidate count = 18, every new entry
-- balanced with >= 2 lines, exactly 18 entries created → otherwise RAISE (whole file rolls back).
-- Finance bell trigger muted for this historical backfill (existing slc.journal_quiet switch, transaction-local).
DO $$
DECLARE
  r record;
  v_cand int;
  v_owner uuid;
  v_sal uuid; v_cash uuid; v_epf uuid; v_socso uuid; v_eis uuid; v_pcb uuid;
  v_comm_acc uuid; v_ot_acc uuid; v_adv_acc uuid; v_zak_acc uuid;
  v_allow numeric; v_adv numeric; v_ded numeric; v_comm numeric; v_ot numeric; v_exp numeric;
  v_net numeric; v_pcbamt numeric; v_zakat numeric;
  v_lines jsonb; v_dr numeric; v_cr numeric;
  v_max bigint; v_ref text; v_date date; v_entry uuid;
  v_ids uuid[] := '{}';
  v_bad int;
  ln jsonb; i int;
BEGIN
  PERFORM set_config('slc.journal_quiet', '1', true);

  SELECT count(*) INTO v_cand FROM public.payroll_records pr
  WHERE NOT EXISTS (SELECT 1 FROM public.journal_entries je
                    WHERE je.source_table = 'payroll_records' AND je.source_id = pr.id AND je.deleted_at IS NULL);
  IF v_cand <> 18 THEN
    RAISE EXCEPTION 'payroll backfill: expected 18 candidate records, found %', v_cand;
  END IF;

  FOR r IN
    SELECT pr.* FROM public.payroll_records pr
    WHERE NOT EXISTS (SELECT 1 FROM public.journal_entries je
                      WHERE je.source_table = 'payroll_records' AND je.source_id = pr.id AND je.deleted_at IS NULL)
    ORDER BY pr.tenant_id, pr.generated_at, pr.id
  LOOP
    -- _getDefaultAccountId(key)
    SELECT
      max(account_id::text) FILTER (WHERE mapping_key = 'salary_expense')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'cash')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'epf_payable')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'socso_payable')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'eis_payable')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'pcb_payable')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'commission_expense')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'ot_expense')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'employee_advance')::uuid,
      max(account_id::text) FILTER (WHERE mapping_key = 'zakat_payable')::uuid
    INTO v_sal, v_cash, v_epf, v_socso, v_eis, v_pcb, v_comm_acc, v_ot_acc, v_adv_acc, v_zak_acc
    FROM public.default_account_mappings WHERE tenant_id = r.tenant_id;
    IF v_sal IS NULL OR v_cash IS NULL OR v_epf IS NULL OR v_socso IS NULL OR v_eis IS NULL OR v_pcb IS NULL THEN
      RAISE EXCEPTION 'payroll backfill: missing default accounts for a tenant';  -- app: skipped (null)
    END IF;

    SELECT up.id INTO v_owner FROM public.user_profiles up
    WHERE up.tenant_id = r.tenant_id AND lower(trim(up.role)) = 'owner' AND up.deleted_at IS NULL
    ORDER BY up.created_at NULLS LAST LIMIT 1;

    -- _postPayrollJournal
    v_allow := coalesce(r.allowance_1,0) + coalesce(r.allowance_2,0) + coalesce(r.allowance_3,0);
    v_adv := coalesce(r.advance,0);
    IF v_adv <= 0 THEN v_adv_acc := NULL; END IF;
    v_ded := coalesce(r.deduction_1,0) + coalesce(r.deduction_2,0) + CASE WHEN v_adv > 0 AND v_adv_acc IS NULL THEN v_adv ELSE 0 END;
    v_comm := coalesce(r.commission,0);
    IF v_comm <= 0 THEN v_comm_acc := NULL; END IF;
    v_ot := coalesce(r.ot_amount,0);
    IF v_ot <= 0 THEN v_ot_acc := NULL; END IF;
    v_exp := coalesce(r.basic_salary,0) + v_allow + coalesce(r.epf_employer,0) + coalesce(r.socso_employer,0) + coalesce(r.eis_employer,0) - v_ded;
    IF v_comm > 0 AND v_comm_acc IS NULL THEN v_exp := v_exp + v_comm; END IF;
    IF v_ot > 0 AND v_ot_acc IS NULL THEN v_exp := v_exp + v_ot; END IF;
    v_net := coalesce(r.net_pay,0);
    v_pcbamt := coalesce(r.pcb,0);

    v_lines := jsonb_build_array(jsonb_build_object('a', v_sal, 'd', v_exp, 'c', 0));
    IF v_comm > 0 AND v_comm_acc IS NOT NULL THEN v_lines := v_lines || jsonb_build_object('a', v_comm_acc, 'd', v_comm, 'c', 0); END IF;
    IF v_ot > 0 AND v_ot_acc IS NOT NULL THEN v_lines := v_lines || jsonb_build_object('a', v_ot_acc, 'd', v_ot, 'c', 0); END IF;
    IF v_adv > 0 AND v_adv_acc IS NOT NULL THEN v_lines := v_lines || jsonb_build_object('a', v_adv_acc, 'd', 0, 'c', v_adv); END IF;
    IF v_net > 0 THEN v_lines := v_lines || jsonb_build_object('a', v_cash, 'd', 0, 'c', v_net); END IF;
    IF coalesce(r.epf_employee,0) + coalesce(r.epf_employer,0) > 0 THEN
      v_lines := v_lines || jsonb_build_object('a', v_epf, 'd', 0, 'c', coalesce(r.epf_employee,0) + coalesce(r.epf_employer,0)); END IF;
    IF coalesce(r.socso_employee,0) + coalesce(r.socso_employer,0) > 0 THEN
      v_lines := v_lines || jsonb_build_object('a', v_socso, 'd', 0, 'c', coalesce(r.socso_employee,0) + coalesce(r.socso_employer,0)); END IF;
    IF coalesce(r.eis_employee,0) + coalesce(r.eis_employer,0) > 0 THEN
      v_lines := v_lines || jsonb_build_object('a', v_eis, 'd', 0, 'c', coalesce(r.eis_employee,0) + coalesce(r.eis_employer,0)); END IF;
    IF v_pcbamt > 0 THEN v_lines := v_lines || jsonb_build_object('a', v_pcb, 'd', 0, 'c', v_pcbamt); END IF;
    -- zakat: credit line only when the entry is short by exactly the zakat amount
    v_zakat := round(coalesce(r.zakat,0) * 100);
    IF v_zakat > 0 THEN
      SELECT round(sum((x->>'d')::numeric) * 100), round(sum((x->>'c')::numeric) * 100) INTO v_dr, v_cr FROM jsonb_array_elements(v_lines) x;
      IF v_dr - v_cr = v_zakat THEN
        v_lines := v_lines || jsonb_build_object('a', coalesce(v_zak_acc, v_pcb), 'd', 0, 'c', v_zakat / 100);
      END IF;
    END IF;

    -- _postJournalEntry balance guard
    SELECT sum((x->>'d')::numeric), sum((x->>'c')::numeric) INTO v_dr, v_cr FROM jsonb_array_elements(v_lines) x;
    IF round((v_dr - v_cr) * 100) <> 0 THEN
      RAISE EXCEPTION 'payroll backfill: unbalanced entry for a record (no amounts logged)';
    END IF;

    -- entry date: pay_date (payslip-pay-date.js) → generated_at date → YYYY-MM-01 (backfill fallback)
    v_date := coalesce(r.pay_date::date, (r.generated_at AT TIME ZONE 'UTC')::date, make_date(r.year::int, r.month::int, 1));

    -- _genFallbackRefNo('journal_entries','ref_no','JNL')
    SELECT coalesce(max(substring(je.ref_no FROM '^JNL-(\d+)$')::bigint), 0) INTO v_max
    FROM public.journal_entries je WHERE je.tenant_id = r.tenant_id AND je.ref_no ILIKE 'JNL-%';
    v_ref := 'JNL-' || CASE WHEN length((v_max + 1)::text) >= 4 THEN (v_max + 1)::text ELSE lpad((v_max + 1)::text, 4, '0') END;

    INSERT INTO public.journal_entries (tenant_id, ref_no, entry_date, description, entry_type, created_by, source_table, source_id)
    VALUES (r.tenant_id, v_ref, v_date, 'Payroll ' || lpad(r.month::text, 2, '0') || '/' || r.year::text, 'auto', v_owner,
            'payroll_records', r.id)
    RETURNING id INTO v_entry;

    i := 0;
    FOR ln IN SELECT x FROM jsonb_array_elements(v_lines) x LOOP
      i := i + 1;
      INSERT INTO public.journal_lines (tenant_id, entry_id, account_id, line_no, debit_amt, credit_amt)
      VALUES (r.tenant_id, v_entry, (ln->>'a')::uuid, i, (ln->>'d')::numeric, (ln->>'c')::numeric);
    END LOOP;

    -- auditLog('create','journal_entries', id) → log_audit row (tenant + acting user)
    INSERT INTO public.audit_logs (tenant_id, user_id, action, table_name, record_id)
    VALUES (r.tenant_id, v_owner, 'create', 'journal_entries', v_entry::text);

    v_ids := v_ids || v_entry;
  END LOOP;

  -- asserts
  IF coalesce(array_length(v_ids, 1), 0) <> 18 THEN
    RAISE EXCEPTION 'payroll backfill: expected 18 entries created, got %', coalesce(array_length(v_ids, 1), 0);
  END IF;
  SELECT count(*) INTO v_bad FROM (
    SELECT je.id FROM public.journal_entries je LEFT JOIN public.journal_lines jl ON jl.entry_id = je.id
    WHERE je.id = ANY (v_ids)
    GROUP BY je.id
    HAVING count(jl.id) < 2 OR round(coalesce(sum(jl.debit_amt),0) * 100) <> round(coalesce(sum(jl.credit_amt),0) * 100)
  ) b;
  IF v_bad > 0 THEN
    RAISE EXCEPTION 'payroll backfill: % new entries unbalanced or missing lines', v_bad;
  END IF;
  SELECT count(*) INTO v_bad FROM public.payroll_records pr
  WHERE NOT EXISTS (SELECT 1 FROM public.journal_entries je
                    WHERE je.source_table = 'payroll_records' AND je.source_id = pr.id AND je.deleted_at IS NULL);
  IF v_bad <> 0 THEN
    RAISE EXCEPTION 'payroll backfill: % records still without an active journal', v_bad;
  END IF;
  RAISE NOTICE 'payroll backfill OK: 18 entries';
END $$;
