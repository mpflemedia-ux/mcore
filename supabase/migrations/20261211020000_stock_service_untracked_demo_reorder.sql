-- Stok: item servis (products.product_type = 'service') tidak dijejak stok.
-- 1) stock_move(): no-op untuk servis (tiada perubahan stock_qty, tiada stock_movements).
-- 2) reset_demo_tenant(): jalan wipe/reseed sebagai konteks server (guard per-user tak sekat); selepas reseed, reorder_point barang fizikal = min_stock; servis guna nilai biasa (5).
-- 3) Data demo semasa: buang hack reorder_point = -1 pada servis.
-- 4) dev_roadmap_items.

create or replace function public.stock_move(p_product_id uuid, p_delta numeric, p_type text default null::text, p_ref_type text default null::text, p_ref_id uuid default null::uuid, p_ref_no text default null::text, p_notes text default null::text, p_unit_cost numeric default null::numeric)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_t uuid := public.get_my_tenant_id(); v_new numeric; v_cost numeric; v_type text; v_ptype text;
begin
  if auth.uid() is null or v_t is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  if exists (select 1 from public.platform_support_sessions s where s.actor_id = auth.uid() and s.ended_at is null
              and s.view_only and s.deleted_at is null and s.tenant_id = v_t) then
    raise exception 'View-only support session' using errcode = '42501';
  end if;
  if p_delta is null or p_delta = 0 then return jsonb_build_object('ok', true, 'new_stock', null); end if;
  select coalesce(product_type, 'product') into v_ptype from public.products where id = p_product_id and tenant_id = v_t;
  if not found then raise exception 'Product not found' using errcode = 'P0002'; end if;
  if v_ptype = 'service' then return jsonb_build_object('ok', true, 'new_stock', null, 'untracked', true); end if;
  update public.products set stock_qty = coalesce(stock_qty, 0) + p_delta, updated_at = now()
   where id = p_product_id and tenant_id = v_t
   returning stock_qty, unit_cost into v_new, v_cost;
  if not found then raise exception 'Product not found' using errcode = 'P0002'; end if;
  v_type := coalesce(nullif(trim(p_type), ''), case when p_delta > 0 then 'in' else 'out' end);
  insert into public.stock_movements (tenant_id, product_id, movement_type, ref_type, ref_id, ref_no,
    qty_in, qty_out, qty_balance, unit_cost, total_cost, notes, created_by)
  values (v_t, p_product_id, left(v_type, 30), left(p_ref_type, 40), p_ref_id, left(p_ref_no, 60),
    greatest(p_delta, 0), greatest(-p_delta, 0), v_new, coalesce(p_unit_cost, v_cost),
    round(abs(p_delta) * coalesce(p_unit_cost, v_cost, 0), 2), left(p_notes, 300), auth.uid());
  return jsonb_build_object('ok', true, 'new_stock', v_new);
end $function$;

create or replace function public.reset_demo_tenant()
 returns jsonb
 language plpgsql
 security definer
as $function$
declare
  v_tenant_id uuid;
  v_reseed jsonb;
  v_reseed_ot jsonb;
  v_reseed_staff jsonb;
  v_tbl text;
  v_claims text;
  v_sub text;
begin
  if not public.is_platform_admin() then
    raise exception 'Unauthorized' using errcode = '42501';
  end if;

  -- Run the wipe + reseed as a server context (auth.uid() null) so per-user row guards
  -- (e.g. supplier_bills__guard: BILL_HAS_PAYMENTS / soft-delete redirect) do not block the demo reset.
  -- Transaction-local; restored before returning. Demo tenant only, platform admin already checked.
  v_claims := current_setting('request.jwt.claims', true);
  v_sub := current_setting('request.jwt.claim.sub', true);
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);

  select id into v_tenant_id from tenants where code = 'DEMO' and is_demo = true and deleted_at is null;
  if v_tenant_id is null then
    raise exception 'Demo tenant (code=DEMO, is_demo=true) not found - refusing to reset';
  end if;

  delete from bookings where tenant_id = v_tenant_id;
  delete from booking_services where tenant_id = v_tenant_id;
  delete from shifts where tenant_id = v_tenant_id;
  delete from shift_swaps where tenant_id = v_tenant_id;
  delete from notifications where tenant_id = v_tenant_id;
  delete from payment_claims where tenant_id = v_tenant_id;
  delete from doc_views where tenant_id = v_tenant_id;
  delete from doc_responses where tenant_id = v_tenant_id;
  delete from doc_shares where tenant_id = v_tenant_id;
  delete from doc_attachments where tenant_id = v_tenant_id;
  delete from doc_notes where tenant_id = v_tenant_id;
  delete from doc_public_links where tenant_id = v_tenant_id;
  delete from sd_approvals where tenant_id = v_tenant_id;
  delete from salary_disbursement_batches where tenant_id = v_tenant_id;
  delete from ot_claims where tenant_id = v_tenant_id;
  delete from pos_transaction_items where tenant_id = v_tenant_id;
  delete from payment_allocations where tenant_id = v_tenant_id;
  delete from invoice_items where tenant_id = v_tenant_id;
  delete from quotation_items where tenant_id = v_tenant_id;
  delete from stock_movements where tenant_id = v_tenant_id;
  delete from customer_contacts where tenant_id = v_tenant_id;
  delete from goods_received_items where grn_id in (select id from goods_received_notes where tenant_id = v_tenant_id);
  delete from supplier_payments where tenant_id = v_tenant_id;
  delete from bom_items where tenant_id = v_tenant_id;
  delete from depreciation_schedule where tenant_id = v_tenant_id;
  delete from journal_lines where tenant_id = v_tenant_id;
  delete from expense_claim_items where tenant_id = v_tenant_id;
  delete from payment_voucher_batch_lines where tenant_id = v_tenant_id;
  delete from sales_commissions where tenant_id = v_tenant_id;
  delete from sales_commission_rules where tenant_id = v_tenant_id;
  delete from sales_achievements where tenant_id = v_tenant_id;
  foreach v_tbl in array array['project_task_assignees', 'project_task_checklist', 'project_task_comments',
                           'project_task_shares', 'project_share_messages', 'project_share_links'] loop
    if to_regclass('public.' || v_tbl) is not null then
      execute format('delete from public.%I where tenant_id = $1', v_tbl) using v_tenant_id;
    end if;
  end loop;
  delete from project_tasks where tenant_id = v_tenant_id;
  delete from platform_activities where tenant_id = v_tenant_id;
  delete from sales_plan_milestones where tenant_id = v_tenant_id;
  delete from sales_plan_weeks where tenant_id = v_tenant_id;
  delete from attendance where tenant_id = v_tenant_id;
  delete from leave_requests where tenant_id = v_tenant_id;
  delete from delivery_orders where tenant_id = v_tenant_id;
  delete from job_applicants where tenant_id = v_tenant_id;
  delete from payroll_records where tenant_id = v_tenant_id;
  delete from pos_transactions where tenant_id = v_tenant_id;
  delete from payments where tenant_id = v_tenant_id;
  delete from invoices where tenant_id = v_tenant_id;
  delete from supplier_bills where tenant_id = v_tenant_id;
  delete from goods_received_notes where tenant_id = v_tenant_id;
  delete from purchase_order_items where po_id in (select id from purchase_orders where tenant_id = v_tenant_id);
  delete from fixed_assets where tenant_id = v_tenant_id;
  delete from journal_entries where tenant_id = v_tenant_id;
  delete from expense_claims where tenant_id = v_tenant_id;
  delete from payment_voucher_batches where tenant_id = v_tenant_id;
  delete from sales_plan_periods where tenant_id = v_tenant_id;
  delete from work_orders where tenant_id = v_tenant_id;
  delete from pos_sessions where tenant_id = v_tenant_id;
  delete from quotations where tenant_id = v_tenant_id;
  delete from purchase_orders where tenant_id = v_tenant_id;
  delete from sales_plans where tenant_id = v_tenant_id;
  delete from bank_accounts where tenant_id = v_tenant_id;
  delete from projects where tenant_id = v_tenant_id;
  delete from customers where tenant_id = v_tenant_id;
  delete from suppliers where tenant_id = v_tenant_id;
  delete from employees where tenant_id = v_tenant_id;
  delete from products where tenant_id = v_tenant_id;
  delete from product_categories where tenant_id = v_tenant_id;
  delete from warehouses where tenant_id = v_tenant_id;
  delete from doc_counters where tenant_id = v_tenant_id;

  v_reseed := public.reseed_demo_data();
  v_reseed_ot := public.reseed_demo_ot_data();
  v_reseed_staff := public.reseed_demo_staff_payroll();

  -- Reorder point: physical goods follow min_stock; services are not stock-tracked (app + stock_move skip them).
  update public.products set reorder_point = greatest(min_stock, 0)::int
   where tenant_id = v_tenant_id and coalesce(product_type, 'product') <> 'service' and deleted_at is null;
  update public.products set reorder_point = 5
   where tenant_id = v_tenant_id and product_type = 'service' and deleted_at is null;

  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);

  return jsonb_build_object('success', true, 'tenant_id', v_tenant_id, 'reset_at', now(), 'reseed', v_reseed, 'reseed_ot', v_reseed_ot, 'reseed_staff', v_reseed_staff);
end;
$function$;

-- Current demo data: drop the -1 hack on services
update public.products p set reorder_point = 5
  from public.tenants t
 where t.id = p.tenant_id and t.code = 'DEMO' and t.is_demo = true and t.deleted_at is null
   and p.product_type = 'service' and p.deleted_at is null and p.reorder_point = -1;

-- Roadmap
insert into public.dev_roadmap_items (title, description, module, stage)
select v.title, v.description, v.module, 'completed'
from (values
  ('Stok: item servis tidak dijejak',
   'Helper isStockTracked(p)/isLowStock(p) dalam app/index.html dipakai di semua lokasi stok rendah (bell, Telegram, dashboard widget + skor stok, inventori, amaran + PO, AI context, POS). Servis: tiada lencana stok POS, stok "—" di senarai, _stockAdjust/_stockWarnIfInsufficient langkau, stock_move() no-op. Borang produk: pilihan Jenis (Barang/Servis).',
   'inventory'),
  ('Istilah app: kutipan → bayaran diterima',
   'Label UI BM/EN: Kutipan -> Bayaran diterima / Payments received; Kadar Kutipan -> Kadar bayaran diterima / Payment rate; Trend jualan & bayaran / Sales & payments trend; Pelanggan teratas (bayaran) / Top customers (payments). Hutang -> Tertunggak / Belum Bayar / Akaun Belum Terima dalam laporan aging, profil pelanggan/pembekal, kad mobile, RBAC label. Kunci data/kolum DB tidak berubah.',
   'core'),
  ('Reset demo: reorder_point betul',
   'reset_demo_tenant(): selepas reseed, reorder_point barang fizikal = min_stock; servis nilai biasa 5 (tidak dijejak stok). Hack -1 dibuang.',
   'core')
) v(title, description, module)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.title);
update public.dev_roadmap_items set stage = 'completed'
 where title in ('Stok: item servis tidak dijejak', 'Istilah app: kutipan → bayaran diterima', 'Reset demo: reorder_point betul');
