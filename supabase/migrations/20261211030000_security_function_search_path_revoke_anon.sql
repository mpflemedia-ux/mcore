-- Keselamatan: kunci search_path + revoke anon pada fungsi DB (schema public).
-- Idempotent. Tiada badan fungsi diubah; hanya proconfig (search_path) dan GRANT/REVOKE.
--
-- 1) Semua fungsi public (bukan milik extension) tanpa search_path -> search_path = public, pg_temp.
--    (Rujukan schema auth dalam fungsi ini semuanya berkelayakan penuh, cth auth.uid(), jadi auth tidak perlu dalam path.)
-- 2) Fungsi trigger: revoke EXECUTE daripada PUBLIC, anon, authenticated (trigger tidak perlukan EXECUTE pemanggil).
-- 3) Fungsi server sahaja (cron / webhook edge service_role / dipanggil hanya oleh fungsi SECURITY DEFINER lain):
--    revoke daripada PUBLIC, anon, authenticated; grant service_role.
-- 4) Fungsi SECURITY DEFINER lain yang boleh dipanggil anon tetapi tiada pemanggil anon sah:
--    grant authenticated + service_role, kemudian revoke PUBLIC + anon.
-- 5) "Kekal awam" (pautan awam, signup, booking awam, app tempahan pelanggan/rider, helper polisi storage/role public):
--    tidak disentuh.

do $$
declare
  r record;
  keep_anon text[] := array[
    -- signup / jemputan / rujukan
    'register_tenant','record_referral_conversion','preview_team_invite',
    -- booking awam
    'create_public_booking','get_public_booking_board','expire_stale_bookings',
    -- borang & pautan awam
    'create_public_lead','get_prog_registration','submit_prog_registration','get_public_apply_form','submit_public_application',
    'get_public_customer_form','submit_public_customer','submit_referral_partner','get_public_do','public_do_confirm',
    'get_public_invoice','get_public_prc_sign','prc_sign_public','get_public_pv_sign','pv_sign_public','get_public_quotation',
    'get_public_report','get_public_salary_batch','get_public_sd_sign','sd_sign_public','get_public_svc_sign','svc_sign_public',
    'get_sr_public_view','sr_public_reply','has_active_toyyibpay_config_for_invoice',
    -- app tempahan pelanggan + rider (anon)
    'slc_get_public_menu','slc_submit_order','slc_track_order','slc_begin_proof_upload','slc_finalize_proof_upload',
    'slc_rider_begin_pod','slc_rider_finish','slc_rider_report','slc_rider_start','slc_rider_view',
    -- dipakai dalam polisi storage.objects untuk anon
    'prc_sign_path_ok','pv_sign_path_ok','sd_sign_path_ok','svc_sign_path_ok','slc_pod_can_upload','slc_proof_can_upload',
    -- dipakai dalam polisi RLS role PUBLIC (termasuk anon)
    'get_tenant_id','get_user_role','is_superadmin','is_platform_admin'];
  server_only text[] := array[
    'record_invoice_payment_from_gateway','generate_ref_no','fn_emit_activity_notification',
    'prog_cron_balance_remind','prog_cron_settle_remind','prog_cron_sla',
    'reseed_demo_data','reseed_demo_ot_data','reseed_demo_staff_payroll','_booking_sync_planner'];
begin
  for r in
    select p.oid, p.oid::regprocedure as sig, p.proname, p.prosecdef,
           p.prorettype = 'trigger'::regtype as is_trg,
           exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%') as has_path
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
      left join pg_depend d on d.objid = p.oid and d.deptype = 'e'
     where n.nspname = 'public' and d.objid is null and p.prokind = 'f'
  loop
    -- 1) search_path
    if not r.has_path then
      execute format('alter function %s set search_path = public, pg_temp', r.sig);
    end if;

    -- 2) trigger functions
    if r.is_trg then
      execute format('revoke execute on function %s from public, anon, authenticated', r.sig);
      continue;
    end if;

    -- 3) server-only
    if r.proname = any (server_only) then
      execute format('grant execute on function %s to service_role', r.sig);
      execute format('revoke execute on function %s from public, anon, authenticated', r.sig);
      continue;
    end if;

    -- 4) SECURITY DEFINER callable by anon without a legitimate anon caller
    if r.prosecdef and not (r.proname = any (keep_anon)) and has_function_privilege('anon', r.oid, 'execute') then
      execute format('grant execute on function %s to authenticated, service_role', r.sig);
      execute format('revoke execute on function %s from public, anon', r.sig);
    end if;
  end loop;
end $$;

-- reset_demo_tenant(): nyatakan secara eksplisit (badan fungsi tidak berubah)
alter function public.reset_demo_tenant() set search_path = public, pg_temp;
revoke execute on function public.reset_demo_tenant() from public, anon;
grant execute on function public.reset_demo_tenant() to authenticated, service_role;

-- Roadmap
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Keselamatan: kunci search_path + revoke anon fungsi DB',
       'Semua fungsi public tanpa search_path -> public, pg_temp (34). Fungsi trigger: revoke EXECUTE daripada PUBLIC/anon/authenticated. Fungsi server sahaja (webhook gateway, generate_ref_no, notifikasi aktiviti, cron prog, reseed demo, sync planner booking): revoke PUBLIC/anon/authenticated. Fungsi SECURITY DEFINER lain tanpa pemanggil anon sah: revoke PUBLIC/anon, kekal authenticated. reset_demo_tenant(): search_path dikunci, anon revoke. 51 fungsi awam kekal (signup, pautan awam, booking awam, app tempahan, helper polisi).',
       'security', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Keselamatan: kunci search_path + revoke anon fungsi DB');
update public.dev_roadmap_items set stage = 'completed' where title = 'Keselamatan: kunci search_path + revoke anon fungsi DB';
