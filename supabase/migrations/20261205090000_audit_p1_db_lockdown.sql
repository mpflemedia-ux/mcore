-- Audit Phase 1 — DB lockdown (C4, H7, M5, M7). WRITE-ONLY: run manually in Supabase SQL Editor (role authenticated).
-- No DO $$ blocks, no new functions. Every statement is idempotent (DROP ... IF EXISTS before CREATE/ADD).
-- Statements marked [NEEDS OK] must only be run after Mike replies OK.

-- ═════ 0) READ-ONLY PREVIEW (run first, review) ═════
select tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname = 'public'
  and tablename in ('petty_cash_floats','petty_cash_expenses','payroll_records')
order by tablename, policyname;
select table_name, grantee, string_agg(privilege_type, ',' order by privilege_type) privs
from information_schema.role_table_grants
where table_schema = 'public' and grantee = 'anon'
  and table_name in ('petty_cash_floats','petty_cash_expenses','employees','payroll_records')
group by 1, 2 order by 1;

-- ═════ 1a) Petty cash: tenant-scoped, authenticated only (platform_admin_all kept) [NEEDS OK: DROP POLICY] ═════
DROP POLICY IF EXISTS pcf_tenant_all ON public.petty_cash_floats;
CREATE POLICY pcf_tenant_all ON public.petty_cash_floats FOR ALL TO authenticated
  USING (tenant_id = (select up.tenant_id from public.user_profiles up where up.id = auth.uid()))
  WITH CHECK (tenant_id = (select up.tenant_id from public.user_profiles up where up.id = auth.uid()));
DROP POLICY IF EXISTS pce_tenant_all ON public.petty_cash_expenses;
CREATE POLICY pce_tenant_all ON public.petty_cash_expenses FOR ALL TO authenticated
  USING (tenant_id = (select up.tenant_id from public.user_profiles up where up.id = auth.uid()))
  WITH CHECK (tenant_id = (select up.tenant_id from public.user_profiles up where up.id = auth.uid()));
REVOKE ALL ON public.petty_cash_floats FROM anon;
REVOKE ALL ON public.petty_cash_expenses FROM anon;

-- ═════ 1b) payroll_records: everyone in tenant passes the tenant gate; HR/finance see all, staff only own (restrictive);
--          writes only HR/finance (emp__access_level() >= 1 = owner/admin/platform_admin or HR Employees/HR Payroll/
--          Accounting/Payment Vouchers — the same gate the employees_secure view and payroll_records_hr_or_self use).
--          Legacy {public} policies dropped: no app path depends on them (all reads/writes run as authenticated and are
--          covered below; public pages + edge functions use SECURITY DEFINER RPCs / service role, which bypass RLS). [NEEDS OK: DROP POLICY]
DROP POLICY IF EXISTS payroll_records_select_tenant ON public.payroll_records;
DROP POLICY IF EXISTS payroll_records_write_tenant ON public.payroll_records;
DROP POLICY IF EXISTS payroll_records_manager_read ON public.payroll_records;
DROP POLICY IF EXISTS payroll_records_manager_insert ON public.payroll_records;
DROP POLICY IF EXISTS payroll_records_manager_update ON public.payroll_records;
DROP POLICY IF EXISTS payroll_records_admin_delete ON public.payroll_records;
ALTER TABLE public.payroll_records ENABLE ROW LEVEL SECURITY;
-- permissive tenant gate for SELECT (platform admin support view included)
DROP POLICY IF EXISTS payroll_records_read_tenant ON public.payroll_records;
CREATE POLICY payroll_records_read_tenant ON public.payroll_records FOR SELECT TO authenticated
  USING (tenant_id = public.get_my_tenant_id() OR public.is_platform_admin());
-- restrictive: HR/finance all rows, everyone else only own payslips (recreated as RESTRICTIVE explicitly)
DROP POLICY IF EXISTS payroll_records_hr_or_self ON public.payroll_records;
CREATE POLICY payroll_records_hr_or_self ON public.payroll_records AS RESTRICTIVE FOR SELECT TO authenticated
  USING ((select public.emp__access_level()) >= 1 OR employee_id IN (select unnest(public.emp__my_ids())));
-- writes: same tenant + HR/finance
DROP POLICY IF EXISTS payroll_records_write_hr ON public.payroll_records;
CREATE POLICY payroll_records_write_hr ON public.payroll_records FOR ALL TO authenticated
  USING (tenant_id = public.get_my_tenant_id() AND (select public.emp__access_level()) >= 1)
  WITH CHECK (tenant_id = public.get_my_tenant_id() AND (select public.emp__access_level()) >= 1);

-- ═════ 1c) No anon table access (anon paths are SECURITY DEFINER RPCs only; employees column grants untouched) ═════
REVOKE ALL ON public.employees FROM anon;
REVOKE ALL ON public.payroll_records FROM anon;

-- ═════ 1d) Input length limits (NOT VALID = existing rows not checked) ═════
ALTER TABLE public.customers DROP CONSTRAINT IF EXISTS customers_name_len;
ALTER TABLE public.customers ADD CONSTRAINT customers_name_len CHECK (name IS NULL OR length(name) <= 200) NOT VALID;
ALTER TABLE public.job_applicants DROP CONSTRAINT IF EXISTS job_applicants_name_len;
ALTER TABLE public.job_applicants ADD CONSTRAINT job_applicants_name_len CHECK (full_name IS NULL OR length(full_name) <= 200) NOT VALID;
ALTER TABLE public.service_request_events DROP CONSTRAINT IF EXISTS sre_body_len;
ALTER TABLE public.service_request_events ADD CONSTRAINT sre_body_len CHECK (body IS NULL OR length(body) <= 4000) NOT VALID;

-- ═════ 1e) search_path on SECURITY DEFINER report-share functions ═════
ALTER FUNCTION public.get_public_report(text) SET search_path = public;
ALTER FUNCTION public.report_share_link_create(text, text, jsonb, integer) SET search_path = public;

-- ═════ 1f) submit_public_customer: generic result (no "customer already exists" / created-vs-updated enumeration) + field caps ═════
CREATE OR REPLACE FUNCTION public.submit_public_customer(p_token text, p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS '
DECLARE
  tn public.tenants%ROWTYPE;
  v_id uuid;
  v_mode text;
  v_name text;
  v_email text;
  v_code text;
  v_phone text;
  v_addr text;
  v_city text;
  v_postcode text;
  v_state text;
  v_notes text;
  cur record;
  filled int := 0;
BEGIN
  IF p_token IS NULL OR length(trim(p_token)) < 8 THEN
    RAISE EXCEPTION ''invalid token'';
  END IF;
  SELECT * INTO tn FROM public.tenants
  WHERE customer_form_public_token = trim(p_token)
    AND deleted_at IS NULL
  LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION ''invalid token''; END IF;

  v_name := nullif(left(trim(coalesce(p_payload->>''name'','''')), 200), '''');
  IF v_name IS NULL OR length(v_name) < 2 THEN
    RAISE EXCEPTION ''name required'';
  END IF;
  v_email := nullif(left(trim(coalesce(p_payload->>''email'','''')), 200), '''');
  IF v_email IS NOT NULL THEN
    v_email := lower(v_email);
  END IF;
  v_phone := nullif(left(trim(coalesce(p_payload->>''phone'','''')), 40), '''');
  v_addr := nullif(left(trim(coalesce(p_payload->>''address_line1'','''')), 300), '''');
  v_city := nullif(left(trim(coalesce(p_payload->>''city'','''')), 100), '''');
  v_postcode := nullif(left(trim(coalesce(p_payload->>''postcode'','''')), 10), '''');
  v_state := nullif(left(trim(coalesce(p_payload->>''state'','''')), 60), '''');
  v_notes := nullif(left(trim(coalesce(p_payload->>''notes'','''')), 2000), '''');

  IF v_email IS NOT NULL AND length(v_email) > 3 THEN
    SELECT id INTO v_id FROM public.customers
    WHERE tenant_id = tn.id
      AND deleted_at IS NULL
      AND lower(email) = v_email
    LIMIT 1;
  END IF;

  IF v_id IS NOT NULL THEN
    SELECT * INTO cur FROM public.customers
    WHERE id = v_id AND tenant_id = tn.id AND deleted_at IS NULL;

    -- Any blank field we can fill?
    filled := 0;
    IF nullif(trim(coalesce(cur.name,'''')), '''') IS NULL AND v_name IS NOT NULL THEN filled := filled + 1; END IF;
    IF nullif(trim(coalesce(cur.phone,'''')), '''') IS NULL AND v_phone IS NOT NULL THEN filled := filled + 1; END IF;
    IF nullif(trim(coalesce(cur.address_line1,'''')), '''') IS NULL AND v_addr IS NOT NULL THEN filled := filled + 1; END IF;
    IF nullif(trim(coalesce(cur.city,'''')), '''') IS NULL AND v_city IS NOT NULL THEN filled := filled + 1; END IF;
    IF nullif(trim(coalesce(cur.postcode,'''')), '''') IS NULL AND v_postcode IS NOT NULL THEN filled := filled + 1; END IF;
    IF nullif(trim(coalesce(cur.state,'''')), '''') IS NULL AND v_state IS NOT NULL THEN filled := filled + 1; END IF;
    IF nullif(trim(coalesce(cur.notes,'''')), '''') IS NULL AND v_notes IS NOT NULL THEN filled := filled + 1; END IF;

    IF filled = 0 THEN
      RETURN jsonb_build_object(''ok'', true, ''mode'', ''received'');
    END IF;

    -- Update ONLY blank fields — never overwrite existing profile data
    UPDATE public.customers SET
      name = CASE WHEN nullif(trim(coalesce(cur.name,'''')), '''') IS NULL THEN v_name ELSE cur.name END,
      phone = CASE WHEN nullif(trim(coalesce(cur.phone,'''')), '''') IS NULL THEN v_phone ELSE cur.phone END,
      address_line1 = CASE WHEN nullif(trim(coalesce(cur.address_line1,'''')), '''') IS NULL THEN v_addr ELSE cur.address_line1 END,
      city = CASE WHEN nullif(trim(coalesce(cur.city,'''')), '''') IS NULL THEN v_city ELSE cur.city END,
      postcode = CASE WHEN nullif(trim(coalesce(cur.postcode,'''')), '''') IS NULL THEN v_postcode ELSE cur.postcode END,
      state = CASE WHEN nullif(trim(coalesce(cur.state,'''')), '''') IS NULL THEN v_state ELSE cur.state END,
      notes = CASE WHEN nullif(trim(coalesce(cur.notes,'''')), '''') IS NULL THEN v_notes ELSE cur.notes END,
      updated_at = now()
    WHERE id = v_id AND tenant_id = tn.id AND deleted_at IS NULL;

    v_mode := ''updated_blank_only'';
  ELSE
    BEGIN
      v_code := public.next_ref_no(''CUST'');
    EXCEPTION WHEN OTHERS THEN
      v_code := NULL;
    END;
    IF v_code IS NULL OR length(trim(v_code)) < 3 THEN
      v_code := ''CUST-'' || upper(substr(replace(gen_random_uuid()::text, ''-'', ''''), 1, 8));
    END IF;
    INSERT INTO public.customers (
      tenant_id, code, name, email, phone,
      address_line1, city, postcode, state, notes
    ) VALUES (
      tn.id, v_code, v_name, v_email,
      v_phone, v_addr, v_city, v_postcode, v_state, v_notes
    ) RETURNING id INTO v_id;
    v_mode := ''created'';
  END IF;

  RETURN jsonb_build_object(''ok'', true, ''mode'', ''received'');
END;
';
REVOKE ALL ON FUNCTION public.submit_public_customer(text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_public_customer(text, jsonb) TO anon, authenticated;

-- ═════ 1g) READ-ONLY VERIFY (after running) ═════
select tablename, policyname, permissive, roles, cmd from pg_policies
where schemaname = 'public' and tablename in ('petty_cash_floats','petty_cash_expenses','payroll_records') order by 1, 2;
select table_name, string_agg(privilege_type, ',') anon_privs from information_schema.role_table_grants
where table_schema = 'public' and grantee = 'anon'
  and table_name in ('petty_cash_floats','petty_cash_expenses','employees','payroll_records') group by 1;  -- expect 0 rows
select conrelid::regclass, conname, convalidated from pg_constraint
where conname in ('customers_name_len','job_applicants_name_len','sre_body_len');
select p.proname, p.proconfig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname in ('get_public_report','report_share_link_create','submit_public_customer');
-- Self-test: curl "$SUPABASE_URL/rest/v1/petty_cash_expenses?select=id" -H "apikey: <anon>" → [] / 401

-- ═════ System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Petty cash RLS tenant-scoped + public input length limits',
   'Petty cash policies limited to authenticated users of the same tenant (anon revoked). payroll_records: staff only own payslips, writes only HR/finance. anon revoked on employees/payroll_records. Length caps on customers.name, job_applicants.full_name, service_request_events.body. search_path on report-share functions. Public customer form no longer reveals existing emails.',
   'security')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Petty cash RLS tenant-scoped + public input length limits';
