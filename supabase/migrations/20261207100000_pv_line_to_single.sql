-- PV: move one PVD batch line out into its own single PV ("Jadikan PV tunggal / Make single PV").
-- 1) payment_voucher_batch_lines.deleted_at (soft delete; the row stays, linked to its new PV via voucher_id)
-- 2) pv__line_to_single(line, reason, actor): one transaction — new draft PV (copied payee/bank/category, source 'pvd_split',
--    source_ref = batch id), line soft-deleted, batch total / line_count / required_sigs recomputed, and if the batch had any
--    signature or had left Draft: signatures voided (void_reason), sign links revoked, batch back to Draft with reset_reason.
--    Bell + push (push-send tick) to approvers + batch creator, actor excluded, no amounts, deep link pvd-detail.
-- 3) pv_line_to_single(line, reason): public RPC — signed in, approver role, own tenant, not a view-only support session.
-- 4) deleted_at filter in every function that reads batch lines for display / approval / totals:
--    get_public_pv_sign, pv__create_pvs, pv_sign_reset, payroll_recon_statutory_items.
--    Not changed (lines from Salary Disbursement / commission batches can't be moved, so they never carry deleted_at):
--    payroll__pv_sd_sync, payroll_recon_link_statutory, payroll_recon_mark_paid, payroll_recon_record_payment,
--    pv_import_sd (new batch only), svc_create_pvd, reseed_demo_data, reset_demo_tenant.
-- Idempotent. No data is changed by this file.

alter table public.payment_voucher_batch_lines add column if not exists deleted_at timestamptz;
create index if not exists pvd_lines_batch_active_idx on public.payment_voucher_batch_lines (batch_id) where deleted_at is null;

-- ---------- core (no auth checks; called by the RPC below and by owner-approved data fixes) ----------
create or replace function public.pv__line_to_single(p_line uuid, p_reason text, p_actor uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  l public.payment_voucher_batch_lines%rowtype;
  b public.payment_voucher_batches%rowtype;
  me public.user_profiles%rowtype;
  rsn text := coalesce(nullif(left(btrim(coalesce(p_reason, '')), 500), ''), 'Payee moved to a single PV');
  vid uuid;
  vref text;
  tot numeric;
  cnt int;
  need int;
  nsig int := 0;
  nlnk int := 0;
  was_reset boolean := false;
begin
  select * into l from public.payment_voucher_batch_lines where id = p_line for update;
  if not found or l.deleted_at is not null then raise exception 'Payee line not found'; end if;
  select * into b from public.payment_voucher_batches where id = l.batch_id and deleted_at is null for update;
  if not found or b.tenant_id is distinct from l.tenant_id then raise exception 'Disbursement not found'; end if;
  if coalesce(b.status, 'draft') not in ('draft', 'shared', 'pending', 'approved') then raise exception 'Paid, converted or void disbursements cannot be changed'; end if;
  if coalesce(b.source, '') in ('sd', 'svc') or coalesce(l.source, '') in ('sd', 'svc') then
    raise exception 'Salary / commission lines are managed by their source module'; end if;
  if l.voucher_id is not null or coalesce(l.pay_status, 'unpaid') <> 'unpaid' then raise exception 'This payee already has a voucher or payment'; end if;
  if (select count(*) from public.payment_voucher_batch_lines where batch_id = b.id and deleted_at is null) < 2 then
    raise exception 'A disbursement needs at least one other payee'; end if;
  if exists (select 1 from public.payment_voucher_batch_lines x join public.payment_vouchers v on v.id = x.voucher_id
      where x.batch_id = b.id and x.deleted_at is null and v.deleted_at is null and v.status = 'paid') then
    raise exception 'A line is already paid — void that payment first'; end if;
  if p_actor is not null then select * into me from public.user_profiles where id = p_actor; end if;

  perform set_config('mcore.pv_rpc', '1', true);
  vref := public.pv__next_ref(b.tenant_id, 'PV');
  insert into public.payment_vouchers (tenant_id, ref_no, voucher_date, payee_name, payee_type, payee_id, supplier_id, bill_id, amount,
    payment_method, bank_name, bank_account_no, cheque_no, phone, description, status, prepared_by, category, gl_account_id,
    batch_id, batch_line_id, created_by, source, source_ref, period_month, period_year, created_at, updated_at)
  values (b.tenant_id, vref, (now() at time zone 'Asia/Kuala_Lumpur')::date, l.payee_name, coalesce(l.payee_type, 'other'), l.payee_id,
    case when l.payee_type = 'supplier' then l.payee_id end, l.bill_id, coalesce(l.amount, 0),
    l.payment_method, l.bank_name, l.bank_account_no, l.cheque_no, l.phone, coalesce(nullif(l.description, ''), b.title), 'draft',
    nullif(me.full_name, ''), l.category, l.gl_account_id, null, null, coalesce(p_actor, b.created_by), 'pvd_split', b.id,
    l.period_month, l.period_year, now(), now())
  returning id into vid;

  update public.payment_voucher_batch_lines set deleted_at = now(), voucher_id = vid, updated_at = now() where id = l.id;

  select coalesce(sum(amount), 0), count(*) into tot, cnt from public.payment_voucher_batch_lines where batch_id = b.id and deleted_at is null;
  need := coalesce(array_length(public.pv__required_roles(b.tenant_id, tot), 1), 4);

  select count(*) into nsig from public.pv_signatures where doc_kind = 'pvd' and doc_id = b.id and voided_at is null;
  if nsig > 0 or coalesce(b.status, 'draft') <> 'draft' then
    was_reset := true;
    -- same steps as pv_sign_reset: unpaid auto-created PVs of the remaining lines voided + unlinked
    update public.payment_vouchers v set status = 'void', updated_at = now()
      from public.payment_voucher_batch_lines x
      where x.batch_id = b.id and x.deleted_at is null and x.voucher_id = v.id and v.status in ('draft', 'shared', 'pending', 'approved');
    update public.payment_voucher_batch_lines set voucher_id = null, pay_status = 'unpaid', paid_date = null, updated_at = now()
      where batch_id = b.id and deleted_at is null and voucher_id is not null;
    update public.pv_signatures set voided_at = now(), void_reason = rsn where doc_kind = 'pvd' and doc_id = b.id and voided_at is null;
    update public.pv_sign_links set revoked_at = now() where doc_kind = 'pvd' and doc_id = b.id and revoked_at is null;
    get diagnostics nlnk = row_count;
    update public.payment_voucher_batches set status = 'draft', reset_reason = rsn, approved_at = null, pvs_created_at = null,
      total_amount = tot, line_count = cnt, required_sigs = need, updated_at = now() where id = b.id;
  else
    update public.payment_voucher_batches set total_amount = tot, line_count = cnt, required_sigs = need, updated_at = now() where id = b.id;
  end if;

  perform public.pv__notify(b.tenant_id, p_actor, b.created_by,
    'PV Disbursement ' || coalesce(b.ref_no, '') || ': 1 payee moved to ' || vref,
    'Penyaluran PV ' || coalesce(b.ref_no, '') || ': 1 penerima dipindah ke ' || vref,
    case when was_reset then nsig || ' signature(s) voided — share and sign the disbursement again. ' || vref || ' is a new draft voucher.'
      else vref || ' is a new draft voucher.' end,
    case when was_reset then nsig || ' tandatangan dibatalkan — kongsi dan tandatangan penyaluran semula. ' || vref || ' ialah baucar draf baru.'
      else vref || ' ialah baucar draf baru.' end,
    'approval.pv_reset', case when was_reset then 1 else 0 end,
    jsonb_build_object('page', 'vouchers', 'params', jsonb_build_object('view', 'pvd-detail', 'id', b.id), 'icon', 'ti-arrow-back-up'),
    'payment_voucher_batches', b.id);

  return jsonb_build_object('pv_id', vid, 'pv_ref', vref, 'batch_id', b.id, 'total', tot, 'line_count', cnt, 'required_sigs', need,
    'reset', was_reset, 'voided', nsig, 'revoked', nlnk);
end;
$$;
revoke all on function public.pv__line_to_single(uuid, text, uuid) from public, anon, authenticated;

-- ---------- public RPC ----------
create or replace function public.pv_line_to_single(p_line uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  me public.user_profiles%rowtype;
  tid uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into me from public.user_profiles where id = auth.uid();
  if lower(coalesce(me.role, '')) not in ('owner', 'admin', 'platform_admin', 'finance', 'accountant', 'manager') then
    raise exception 'Only approvers can move a payee to a single PV'; end if;
  select tenant_id into tid from public.payment_voucher_batch_lines where id = p_line;
  if tid is null or tid is distinct from public.get_my_tenant_id() then raise exception 'Payee line not found'; end if;
  if public.pv__view_only(tid) then raise exception 'View-only support session'; end if;
  return public.pv__line_to_single(p_line, p_reason, auth.uid());
end;
$$;
revoke all on function public.pv_line_to_single(uuid, text) from public, anon;
grant execute on function public.pv_line_to_single(uuid, text) to authenticated;

-- ---------- deleted_at filters (bodies = live definitions + "deleted_at is null") ----------
create or replace function public.get_public_pv_sign(p_token text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  l public.pv_sign_links%rowtype;
  d record;
  tn public.tenants%rowtype;
  cp jsonb;
  v_rows jsonb;
begin
  if p_token is null or length(btrim(p_token)) < 32 then raise exception 'Invalid token'; end if;
  select * into l from public.pv_sign_links where token_hash = encode(sha256(convert_to(btrim(p_token), 'UTF8')), 'hex');
  if not found or l.revoked_at is not null or l.expires_at <= now() then raise exception 'Link expired or revoked'; end if;
  select * into d from public.pv__doc(l.doc_kind, l.doc_id);
  if not found then raise exception 'Voucher not found'; end if;
  if l.doc_kind = 'pvd' then
    select coalesce(jsonb_agg(jsonb_build_object('payee', x.payee_name, 'method', x.payment_method, 'bank', x.bank_name,
      'description', x.description, 'category', x.category, 'amount', x.amount) order by x.sort_order, x.created_at), '[]'::jsonb) into v_rows
    from public.payment_voucher_batch_lines x where x.batch_id = l.doc_id and x.deleted_at is null;
  else
    select jsonb_build_array(jsonb_build_object('payee', v.payee_name, 'method', v.payment_method, 'bank', v.bank_name,
      'description', v.description, 'category', v.category, 'amount', v.amount)) into v_rows
    from public.payment_vouchers v where v.id = l.doc_id;
  end if;
  select * into tn from public.tenants where id = d.tenant_id;
  cp := coalesce(tn.config->'company_profile', '{}'::jsonb);
  return jsonb_build_object(
    'mode', 'sign', 'kind', l.doc_kind, 'doc_id', l.doc_id, 'tenant_id', d.tenant_id, 'link_id', l.id, 'role', l.role, 'expires_at', l.expires_at,
    'status', d.status, 'ref_no', d.ref_no, 'title', d.title, 'date', d.doc_date, 'total', d.amount,
    'tenant_name', coalesce(nullif(tn.name, ''), cp->>'name'),
    'logo_url', coalesce(nullif(tn.logo_url, ''), cp->>'logo_url'),
    'address', coalesce(nullif(tn.address, ''), cp->>'address'),
    'rows', v_rows,
    'slots', public.pv__slots(l.doc_kind, l.doc_id));
end;
$function$;

create or replace function public.pv__create_pvs(p_batch uuid)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare
  b public.payment_voucher_batches%rowtype;
  l public.payment_voucher_batch_lines%rowtype;
  vid uuid;
  n int := 0;
begin
  select * into b from public.payment_voucher_batches where id = p_batch;
  if not found then return 0; end if;
  perform set_config('mcore.pv_rpc', '1', true);
  for l in select * from public.payment_voucher_batch_lines where batch_id = p_batch and voucher_id is null and deleted_at is null order by sort_order, created_at loop
    insert into public.payment_vouchers (tenant_id, ref_no, voucher_date, payee_name, payee_type, payee_id, supplier_id, bill_id, amount,
      payment_method, bank_name, bank_account_no, cheque_no, phone, description, status, prepared_by, checked_by, approved_by,
      category, gl_account_id, batch_id, batch_line_id, created_by, approved_at, source, created_at, updated_at)
    values (b.tenant_id, public.pv__next_ref(b.tenant_id, 'PV'), coalesce(b.batch_date, current_date), l.payee_name,
      coalesce(l.payee_type, 'other'), l.payee_id, case when l.payee_type = 'supplier' then l.payee_id end, l.bill_id, coalesce(l.amount, 0),
      l.payment_method, l.bank_name, l.bank_account_no, l.cheque_no, l.phone, coalesce(nullif(l.description, ''), b.title), 'approved',
      b.prepared_by, b.checked_by, coalesce(b.approved_by, b.first_approved_by), l.category, l.gl_account_id, b.id, l.id, b.created_by, now(),
      case when l.source = 'sd' then 'sd' else 'pvd' end, now(), now())
    returning id into vid;
    update public.payment_voucher_batch_lines set voucher_id = vid, updated_at = now() where id = l.id;
    insert into public.pv_signatures (tenant_id, doc_kind, doc_id, role, signer_name, signer_user_id, storage_path, attachment_path, signed_via, link_id, signed_at)
    select s.tenant_id, 'pv', vid, s.role, s.signer_name, s.signer_user_id, s.storage_path, s.attachment_path, 'batch', null, s.signed_at
    from public.pv_signatures s where s.doc_kind = 'pvd' and s.doc_id = b.id and s.voided_at is null
    on conflict do nothing;
    n := n + 1;
  end loop;
  update public.payment_voucher_batches set pvs_created_at = now(), updated_at = now() where id = b.id;
  return n;
end;
$function$;

create or replace function public.pv_sign_reset(p_kind text, p_doc uuid, p_reason text default null::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  me public.user_profiles%rowtype;
  d record;
  n int;
  rsn text := coalesce(nullif(left(btrim(coalesce(p_reason, '')), 500), ''), 'reset');
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if p_kind is null or p_kind not in ('pvd', 'pv') then raise exception 'Invalid document'; end if;
  select * into me from public.user_profiles where id = auth.uid();
  select * into d from public.pv__doc(p_kind, p_doc);
  if not found or d.tenant_id is distinct from public.get_my_tenant_id() then raise exception 'Voucher not found'; end if;
  if lower(coalesce(me.role, '')) not in ('owner', 'admin', 'platform_admin', 'finance', 'accountant', 'manager') then raise exception 'Only approvers can reset signatures'; end if;
  if public.pv__view_only(d.tenant_id) then raise exception 'View-only support session'; end if;
  if d.status not in ('draft', 'shared', 'pending', 'approved') then raise exception 'Paid or converted vouchers cannot be reset'; end if;
  if p_kind = 'pvd' and exists (select 1 from public.payment_voucher_batch_lines x join public.payment_vouchers v on v.id = x.voucher_id
      where x.batch_id = p_doc and x.deleted_at is null and v.deleted_at is null and v.status = 'paid') then
    raise exception 'A line is already paid — void that payment first'; end if;
  select count(*) into n from public.pv_signatures where doc_kind = p_kind and doc_id = p_doc and voided_at is null;
  perform set_config('mcore.pv_rpc', '1', true);
  if p_kind = 'pvd' then
    -- approved batch: unpaid auto-created single PVs are voided and unlinked so a re-sign makes fresh ones.
    -- Lines moved out to their own PV (deleted_at set) keep that PV and its link.
    update public.payment_vouchers v set status = 'void', updated_at = now()
      from public.payment_voucher_batch_lines x where x.batch_id = p_doc and x.deleted_at is null and x.voucher_id = v.id and v.status in ('draft', 'shared', 'pending', 'approved');
    update public.payment_voucher_batch_lines set voucher_id = null, pay_status = 'unpaid', paid_date = null, updated_at = now() where batch_id = p_doc and deleted_at is null;
    update public.payment_voucher_batches set status = 'draft', reset_reason = rsn, approved_at = null, pvs_created_at = null, updated_at = now() where id = p_doc;
  else
    update public.payment_vouchers set status = 'draft', approved_at = null, updated_at = now() where id = p_doc;
  end if;
  update public.pv_signatures set voided_at = now(), void_reason = rsn where doc_kind = p_kind and doc_id = p_doc and voided_at is null;
  update public.pv_sign_links set revoked_at = now() where doc_kind = p_kind and doc_id = p_doc and revoked_at is null;
  return jsonb_build_object('voided', n, 'id', p_doc, 'status', 'draft');
end;
$function$;

create or replace function public.payroll_recon_statutory_items(p_since date default null::date)
returns table(kind text, id uuid, ref_no text, label text, amount numeric, paid boolean, paid_date date, period_month integer, period_year integer, explicit boolean)
language plpgsql stable security definer set search_path to 'public' as $function$
declare
  tid uuid := public.get_my_tenant_id();
  since date := coalesce(p_since, current_date - 730);
begin
  if auth.uid() is null or tid is null then return; end if;
  return query
  with pv as (
    select 'pv'::text k, v.id, v.ref_no, coalesce(nullif(v.description, ''), v.payee_name)::text lbl, coalesce(v.amount, 0)::numeric amt,
      (v.status = 'paid') pd, v.voucher_date pdt, v.period_month pm, v.period_year py,
      public.payroll__text_period(coalesce(v.description, '') || ' ' || coalesce(v.payee_name, '')) tp
    from public.payment_vouchers v
    where v.tenant_id = tid and v.deleted_at is null and v.category = 'statutory' and v.batch_line_id is null
      and coalesce(v.voucher_date, v.created_at::date) >= since
  ), ln as (
    select 'pvd'::text k, l.id, b.ref_no, coalesce(nullif(l.description, ''), l.payee_name)::text lbl, coalesce(l.amount, 0)::numeric amt,
      (l.pay_status = 'paid' or exists (select 1 from public.payment_vouchers v2 where v2.batch_line_id = l.id and v2.deleted_at is null and v2.status = 'paid')) pd,
      l.paid_date pdt, l.period_month pm, l.period_year py,
      public.payroll__text_period(coalesce(l.description, '') || ' ' || coalesce(l.payee_name, '') || ' ' || coalesce(b.title, '')) tp
    from public.payment_voucher_batch_lines l join public.payment_voucher_batches b on b.id = l.batch_id
    where l.tenant_id = tid and b.deleted_at is null and l.deleted_at is null and l.category = 'statutory'
      and coalesce(b.batch_date, b.created_at::date) >= since
  )
  select x.k, x.id, x.ref_no, x.lbl, x.amt, x.pd, x.pdt,
    coalesce(x.pm, x.tp[1]), coalesce(x.py, x.tp[2]), (x.pm is not null and x.py is not null)
  from (select * from pv union all select * from ln) x
  order by coalesce(x.py, x.tp[2]) desc nulls last, coalesce(x.pm, x.tp[1]) desc nulls last, x.ref_no;
end;
$function$;

notify pgrst, 'reload schema';
