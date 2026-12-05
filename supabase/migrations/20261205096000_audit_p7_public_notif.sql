-- Audit Phase 7 — public submissions in the bell (notif-live.js, computed client-side; no trigger, no new RPC).
-- Only change: customers created by the public customer form are tagged source = 'public_form' so the bell can find them.
-- Same body as 20261205090000_audit_p1_db_lockdown.sql 1f (run P1 first) + the source column on INSERT.

-- ═════ 7a) READ-ONLY PREVIEW — customers.source must exist (expect 1 row) ═════
select column_name, data_type from information_schema.columns
where table_schema = 'public' and table_name = 'customers' and column_name = 'source';

-- ═════ 7b) ═════
alter table public.customers add column if not exists source text;

-- ═════ 7c) submit_public_customer: tag new rows source = 'public_form' ═════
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
      address_line1, city, postcode, state, notes, source
    ) VALUES (
      tn.id, v_code, v_name, v_email,
      v_phone, v_addr, v_city, v_postcode, v_state, v_notes, ''public_form''
    ) RETURNING id INTO v_id;
    v_mode := ''created'';
  END IF;

  RETURN jsonb_build_object(''ok'', true, ''mode'', ''received'');
END;
';
REVOKE ALL ON FUNCTION public.submit_public_customer(text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_public_customer(text, jsonb) TO anon, authenticated;

-- ═════ System Development ═════
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Bell items for public submissions',
   'notif-live.js: owner/admin see live bell items for public customer-form sign-ups (customers.source = public_form, 3 days), pending job applications (14 days), new public programme leads (stage new, 14 days) and programme registrations (3 days), grouped per source with deep links. Platform admin desk sees SR replies sent through the public SR link until the desk answers. Overdue invoice item excludes credited invoices and subtracts credit_total. In-app bell only (phone push needs a server trigger, not allowed in SQL Editor).',
   'notifications')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Bell items for public submissions';
