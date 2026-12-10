-- Business-logic audit, Phase 1: controls & audit trail.
-- I1/I2 stock_move RPC · A1/A2 books lock on INSERT+UPDATE+DELETE, journal_lines RLS · H1 leave_requests ·
-- E1/V1/V2 segregation of duties (claims, PV, cash advances) with solo-tenant exemption + owner override ·
-- U2 supplier_bills. New transactions only; no historical data is changed. Idempotent.

-- ── Helpers ────────────────────────────────────────────────────────────────
create or replace function public._books_lock_date(p_tenant uuid)
returns date language plpgsql stable security definer set search_path = public as $$
declare raw text;
begin
  select t.config->>'books_lock_date' into raw from public.tenants t where t.id = p_tenant;
  begin return raw::date; exception when others then return null; end;
end $$;

create or replace function public._my_role()
returns text language sql stable security definer set search_path = public as $$
  select lower(trim(coalesce(role, ''))) from public.user_profiles where id = auth.uid() and deleted_at is null
$$;

create or replace function public._tenant_is_solo(p_tenant uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select count(*) <= 1 from public.user_profiles
   where tenant_id = p_tenant and deleted_at is null and coalesce(is_active, true)
     and lower(coalesce(role, '')) <> 'platform_admin'
$$;

-- ── I1/I2: atomic stock movement ───────────────────────────────────────────
create or replace function public.stock_move(p_product_id uuid, p_delta numeric, p_type text default null,
  p_ref_type text default null, p_ref_id uuid default null, p_ref_no text default null,
  p_notes text default null, p_unit_cost numeric default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_t uuid := public.get_my_tenant_id(); v_new numeric; v_cost numeric; v_type text;
begin
  if auth.uid() is null or v_t is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  if exists (select 1 from public.platform_support_sessions s where s.actor_id = auth.uid() and s.ended_at is null
              and s.view_only and s.deleted_at is null and s.tenant_id = v_t) then
    raise exception 'View-only support session' using errcode = '42501';
  end if;
  if p_delta is null or p_delta = 0 then return jsonb_build_object('ok', true, 'new_stock', null); end if;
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
end $$;
revoke all on function public.stock_move(uuid, numeric, text, text, uuid, text, text, numeric) from public, anon;
grant execute on function public.stock_move(uuid, numeric, text, text, uuid, text, text, numeric) to authenticated;

-- ── A2: books lock on INSERT + UPDATE + DELETE ─────────────────────────────
-- TG_ARGV[0] = date column; TG_ARGV[1..] = columns whose change counts as an accounting change on UPDATE.
create or replace function public.assert_books_open()
returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; v_tid uuid; v_lock date; v_old date; v_new date; i int; changed boolean := false;
begin
  if auth.uid() is null and coalesce(current_setting('mcore.books_lock_bypass', true), '') = '1' then
    return coalesce(new, old);
  end if;
  if tg_op <> 'INSERT' then o := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new); end if;
  v_tid := coalesce((n->>'tenant_id')::uuid, (o->>'tenant_id')::uuid);
  v_lock := public._books_lock_date(v_tid);
  if v_lock is null then return coalesce(new, old); end if;
  if tg_table_name = 'journal_lines' then
    if o is not null then select entry_date into v_old from public.journal_entries where id = (o->>'entry_id')::uuid; end if;
    if n is not null then select entry_date into v_new from public.journal_entries where id = (n->>'entry_id')::uuid; end if;
  else
    v_old := nullif(o->>tg_argv[0], '')::date;
    v_new := nullif(n->>tg_argv[0], '')::date;
  end if;
  if tg_op = 'UPDATE' then
    if tg_table_name = 'journal_lines' then changed := true;
    else
      for i in 1 .. tg_nargs - 1 loop
        if (o->tg_argv[i]) is distinct from (n->tg_argv[i]) then changed := true; exit; end if;
      end loop;
    end if;
    if not changed then return new; end if;
    if (v_old is not null and v_old <= v_lock) or (v_new is not null and v_new <= v_lock) then
      raise exception 'Books locked through %. BOOKS_LOCKED', v_lock using errcode = '23514';
    end if;
  elsif tg_op = 'INSERT' then
    if v_new is not null and v_new <= v_lock then
      raise exception 'Books locked through %. BOOKS_LOCKED', v_lock using errcode = '23514';
    end if;
  else
    if v_old is not null and v_old <= v_lock then
      raise exception 'Books locked through %. BOOKS_LOCKED', v_lock using errcode = '23514';
    end if;
  end if;
  return coalesce(new, old);
end $$;

drop trigger if exists trg_assert_period_not_locked on public.journal_entries;
drop trigger if exists trg_assert_period_not_locked on public.invoices;
drop trigger if exists trg_assert_period_not_locked on public.payments;
drop trigger if exists trg_assert_period_not_locked on public.supplier_payments;
drop trigger if exists trg_books_open on public.journal_entries;
drop trigger if exists trg_books_open on public.journal_lines;
drop trigger if exists trg_books_open on public.invoices;
drop trigger if exists trg_books_open on public.payments;
drop trigger if exists trg_books_open on public.supplier_payments;
drop trigger if exists trg_books_open on public.supplier_bills;
create trigger trg_books_open before insert or update or delete on public.journal_entries
  for each row execute function public.assert_books_open('entry_date', 'entry_date', 'status', 'deleted_at', 'total_debit', 'total_credit', 'voided_at');
create trigger trg_books_open before insert or update or delete on public.journal_lines
  for each row execute function public.assert_books_open('entry_id');
create trigger trg_books_open before insert or update or delete on public.invoices
  for each row execute function public.assert_books_open('issue_date', 'issue_date', 'subtotal', 'discount_amt', 'tax_total', 'tax_amt', 'total', 'customer_id', 'deleted_at');
create trigger trg_books_open before insert or update or delete on public.payments
  for each row execute function public.assert_books_open('payment_date', 'payment_date', 'amount', 'payment_method', 'deleted_at');
create trigger trg_books_open before insert or update or delete on public.supplier_payments
  for each row execute function public.assert_books_open('payment_date', 'payment_date', 'amount', 'bill_id');
create trigger trg_books_open before insert or update or delete on public.supplier_bills
  for each row execute function public.assert_books_open('bill_date', 'bill_date', 'total', 'supplier_id', 'deleted_at');

-- ── A1: journal_lines — posting modules INSERT; UPDATE/DELETE owner/admin only ─
do $$
declare v_pred text;
begin
  select qual into v_pred from pg_policies where schemaname = 'public' and tablename = 'journal_lines' and policyname = 'jl_module_write';
  if v_pred is not null then
    execute 'drop policy jl_module_write on public.journal_lines';
    execute 'create policy jl_module_insert on public.journal_lines for insert to authenticated with check (' || v_pred || ')';
  end if;
end $$;
drop policy if exists jl_admin_update on public.journal_lines;
create policy jl_admin_update on public.journal_lines for update to authenticated
  using (tenant_id = public.get_my_tenant_id() and public._my_role() in ('owner', 'admin'))
  with check (tenant_id = public.get_my_tenant_id() and public._my_role() in ('owner', 'admin'));
drop policy if exists jl_admin_delete on public.journal_lines;
create policy jl_admin_delete on public.journal_lines for delete to authenticated
  using (tenant_id = public.get_my_tenant_id() and public._my_role() in ('owner', 'admin'));

-- ── H1: leave approvals by HR / owner / admin only ─────────────────────────
create or replace function public._leave_is_approver()
returns boolean language sql stable security definer set search_path = public as $$
  select public._my_role() in ('owner', 'admin', 'founder', 'platform_admin') or public.emp__has_module('hr')
$$;

create or replace function public.leave__guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_mine boolean;
begin
  if auth.uid() is null or public._leave_is_approver() then return coalesce(new, old); end if;
  select exists (select 1 from public.employees e
                  where e.id = coalesce(new.employee_id, old.employee_id) and e.tenant_id = coalesce(new.tenant_id, old.tenant_id)
                    and nullif(lower(trim(e.email)), '') = lower(coalesce(auth.jwt()->>'email', '')))
    into v_mine;
  if tg_op = 'DELETE' then
    if old.status = 'pending' and v_mine then return old; end if;
    raise exception 'Only HR, owner or admin can remove this leave record. LEAVE_APPROVER_ONLY' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    if coalesce(new.status, 'pending') <> 'pending' or new.approved_by is not null then
      raise exception 'New leave must start as pending. LEAVE_APPROVER_ONLY' using errcode = '42501';
    end if;
    return new;
  end if;
  if old.status <> 'pending' then
    raise exception 'Only HR, owner or admin can change a decided leave. LEAVE_APPROVER_ONLY' using errcode = '42501';
  end if;
  if new.approved_by is distinct from old.approved_by
     or (new.status is distinct from old.status and not (v_mine and new.status = 'cancelled')) then
    raise exception 'Only HR, owner or admin can approve or reject leave. LEAVE_APPROVER_ONLY' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists trg_leave_guard on public.leave_requests;
create trigger trg_leave_guard before insert or update or delete on public.leave_requests
  for each row execute function public.leave__guard();

-- ── E1/V1/V2: segregation of duties ────────────────────────────────────────
create table if not exists public.sod_overrides (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  table_name text not null check (table_name in ('expense_claims', 'payment_vouchers', 'cash_advances')),
  record_id uuid,
  reason text not null check (char_length(trim(reason)) between 3 and 500),
  actor_id uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  used_at timestamptz,
  deleted_at timestamptz
);
create index if not exists sod_overrides_lookup on public.sod_overrides (tenant_id, actor_id, table_name, created_at desc) where used_at is null;
alter table public.sod_overrides enable row level security;
drop policy if exists sod_overrides_read on public.sod_overrides;
create policy sod_overrides_read on public.sod_overrides for select to authenticated
  using (tenant_id = public.get_my_tenant_id() and public._my_role() in ('owner', 'admin'));
drop policy if exists sod_overrides_owner_insert on public.sod_overrides;
create policy sod_overrides_owner_insert on public.sod_overrides for insert to authenticated
  with check (tenant_id = public.get_my_tenant_id() and actor_id = auth.uid() and public._my_role() in ('owner', 'founder') and used_at is null);
drop policy if exists platform_admin_all on public.sod_overrides;
create policy platform_admin_all on public.sod_overrides for all to authenticated using (public.is_platform_admin()) with check (public.is_platform_admin());

create or replace function public._sod_approver_role()
returns boolean language sql stable security definer set search_path = public as $$
  select public._my_role() in ('owner', 'founder', 'admin', 'manager', 'finance', 'accountant', 'platform_admin')
$$;

-- self = the person approving is the one who asked / prepared
create or replace function public._sod_is_self(p_table text, p_row jsonb)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); v_name text; v_mail text;
begin
  if p_table = 'expense_claims' then return coalesce(coalesce(nullif(p_row->>'claimed_by', '')::uuid, me) = me, false); end if;
  if p_table = 'cash_advances' then return coalesce(nullif(p_row->>'requested_by', '')::uuid = me, false); end if;
  if p_table = 'payment_vouchers' then
    select lower(trim(coalesce(full_name, ''))) into v_name from public.user_profiles where id = me;
    v_mail := lower(trim(coalesce(auth.jwt()->>'email', '')));
    return coalesce(nullif(p_row->>'created_by', '')::uuid = me, false)
        or coalesce(nullif(lower(trim(p_row->>'prepared_by')), '') in (nullif(v_name, ''), nullif(v_mail, ''), nullif(lower(trim(coalesce(p_row->>'approved_by', ''))), '')), false);
  end if;
  return false;
end $$;

-- Read-only pre-check for the app (before any journal is posted).
create or replace function public.sod_check(p_table text, p_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_t uuid := public.get_my_tenant_id(); r jsonb; v_self boolean;
begin
  if auth.uid() is null or v_t is null then return jsonb_build_object('ok', false, 'code', 'NOT_SIGNED_IN'); end if;
  if p_table not in ('expense_claims', 'payment_vouchers', 'cash_advances') then return jsonb_build_object('ok', true); end if;
  if not public._sod_approver_role() then return jsonb_build_object('ok', false, 'code', 'APPROVER_ROLE_REQUIRED'); end if;
  if public._tenant_is_solo(v_t) then return jsonb_build_object('ok', true, 'solo', true); end if;
  if p_id is not null then
    execute format('select to_jsonb(x) from public.%I x where id = $1 and tenant_id = $2', p_table) into r using p_id, v_t;
  end if;
  v_self := public._sod_is_self(p_table, coalesce(r, '{}'::jsonb) || case when p_table = 'expense_claims' and r is null then jsonb_build_object('claimed_by', auth.uid()) else '{}'::jsonb end);
  if not v_self then return jsonb_build_object('ok', true); end if;
  return jsonb_build_object('ok', false, 'code', 'SOD_SELF_APPROVE', 'can_override', public._my_role() in ('owner', 'founder'));
end $$;
revoke all on function public.sod_check(text, uuid) from public, anon;
grant execute on function public.sod_check(text, uuid) to authenticated;

create or replace function public.sod__guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_done text[] := array['approved', 'paid', 'disbursed', 'settled']; v_was boolean; v_ov uuid; n jsonb;
begin
  if auth.uid() is null then return new; end if;
  if coalesce(current_setting('mcore.pv_rpc', true), '') = '1' then return new; end if;  -- public signature links (own checks)
  -- V1: a voucher is paid only after it was approved
  if tg_table_name = 'payment_vouchers' and tg_op = 'UPDATE' and new.status = 'paid' and old.status is distinct from 'paid'
     and old.status is distinct from 'approved' then
    raise exception 'Approve the voucher before paying. PV_NOT_APPROVED' using errcode = 'P0001';
  end if;
  v_was := tg_op = 'UPDATE' and old.status = any (v_done);
  if not (new.status = any (v_done)) or v_was then return new; end if;
  if tg_table_name = 'payment_vouchers' and new.status <> 'approved' and tg_op = 'UPDATE' then return new; end if;
  -- a PV created from an approved PVD batch line carries the batch's approval
  if tg_table_name = 'payment_vouchers' and tg_op = 'INSERT' and (to_jsonb(new)->>'batch_id') is not null then return new; end if;
  if not public._sod_approver_role() then
    raise exception 'Only owner, admin, manager or finance can approve. APPROVER_ROLE_REQUIRED' using errcode = '42501';
  end if;
  if tg_table_name in ('expense_claims', 'cash_advances') then
    new.approved_by := auth.uid();
    if tg_table_name = 'expense_claims' then new.approved_at := now(); end if;
  end if;
  if tg_table_name = 'payment_vouchers' and tg_op = 'UPDATE' then new.approved_at := coalesce(new.approved_at, now()); end if;
  if public._tenant_is_solo(new.tenant_id) then return new; end if;
  n := to_jsonb(new);
  if tg_table_name = 'payment_vouchers' then n := n || jsonb_build_object('approved_by', null); end if;
  if not public._sod_is_self(tg_table_name, n) then return new; end if;
  select id into v_ov from public.sod_overrides
   where tenant_id = new.tenant_id and actor_id = auth.uid() and table_name = tg_table_name
     and used_at is null and deleted_at is null and created_at > now() - interval '10 minutes'
     and (record_id is null or record_id = new.id)
   order by created_at desc limit 1;
  if v_ov is null then
    raise exception 'Another person must approve this. SOD_SELF_APPROVE' using errcode = 'P0001';
  end if;
  update public.sod_overrides set used_at = now(), record_id = new.id where id = v_ov;
  return new;
end $$;
drop trigger if exists trg_sod_guard on public.expense_claims;
create trigger trg_sod_guard before insert or update on public.expense_claims for each row execute function public.sod__guard();
drop trigger if exists trg_sod_guard on public.payment_vouchers;
create trigger trg_sod_guard before insert or update on public.payment_vouchers for each row execute function public.sod__guard();
drop trigger if exists trg_sod_guard on public.cash_advances;
create trigger trg_sod_guard before insert or update on public.cash_advances for each row execute function public.sod__guard();

-- Override: audit + bell to the other approvers (no amounts).
create or replace function public.sod__override_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_actor text; v_link jsonb; v_doc_bm text; v_doc_en text;
begin
  select coalesce(nullif(trim(full_name), ''), 'Owner') into v_actor from public.user_profiles where id = new.actor_id;
  v_doc_bm := case new.table_name when 'expense_claims' then 'tuntutan belanja' when 'payment_vouchers' then 'baucar bayaran' else 'pendahuluan tunai' end;
  v_doc_en := case new.table_name when 'expense_claims' then 'expense claim' when 'payment_vouchers' then 'payment voucher' else 'cash advance' end;
  v_link := case new.table_name
    when 'expense_claims' then jsonb_build_object('page', 'accounting', 'params', jsonb_build_object('view', 'expense'))
    when 'payment_vouchers' then jsonb_build_object('page', 'vouchers', 'params', jsonb_build_object('view', 'pv-list'))
    else jsonb_build_object('page', 'hr', 'params', jsonb_build_object('view', 'advance')) end;
  insert into public.audit_logs (tenant_id, user_id, action, table_name, record_id)
  values (new.tenant_id, new.actor_id, 'SOD_OVERRIDE', new.table_name, coalesce(new.record_id::text, new.id::text));
  insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, ref_table, group_key)
  select new.tenant_id, u.id, new.actor_id,
    left(case when lower(coalesce(u.language, 'bm')) = 'en' then v_actor || ' approved own ' || v_doc_en || ' (override)'
              else v_actor || ' meluluskan ' || v_doc_bm || ' sendiri (override)' end, 200),
    left(case when lower(coalesce(u.language, 'bm')) = 'en' then 'Reason: ' else 'Sebab: ' end || new.reason, 500),
    'finance', 'for_you', 'finance.sod_override', 2, v_link, new.table_name, 'sod:' || new.id
  from public.user_profiles u
  where u.tenant_id = new.tenant_id and u.deleted_at is null and coalesce(u.is_active, true) and u.id <> new.actor_id
    and lower(coalesce(u.role, '')) in ('owner', 'founder', 'admin', 'manager', 'finance', 'accountant');
  return new;
end $$;
drop trigger if exists trg_sod_override_notify on public.sod_overrides;
create trigger trg_sod_override_notify after insert on public.sod_overrides for each row execute function public.sod__override_notify();

-- ── U2: supplier bills — edit by owner/admin/manager/purchasing; others only payment reflection; no hard delete ──
create or replace function public.supplier_bills__guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_ok boolean;
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  v_ok := public._my_role() in ('owner', 'founder', 'admin', 'manager', 'platform_admin')
          or public.emp__has_module('purchasing') or public.emp__has_module('pur_bills');
  if tg_op = 'DELETE' then
    if not v_ok then raise exception 'Only owner, admin or purchasing can delete a bill. BILL_EDIT_DENIED' using errcode = '42501'; end if;
    if coalesce(old.paid_amt, 0) > 0 then raise exception 'This bill has payments. Void the payments first. BILL_HAS_PAYMENTS' using errcode = 'P0001'; end if;
    update public.supplier_bills set deleted_at = now() where id = old.id and deleted_at is null;
    return null;  -- soft delete instead
  end if;
  if new.deleted_at is not null and old.deleted_at is null then
    if not v_ok then raise exception 'Only owner, admin or purchasing can delete a bill. BILL_EDIT_DENIED' using errcode = '42501'; end if;
    if coalesce(old.paid_amt, 0) > 0 then raise exception 'This bill has payments. Void the payments first. BILL_HAS_PAYMENTS' using errcode = 'P0001'; end if;
    return new;
  end if;
  if v_ok then return new; end if;
  if (to_jsonb(new) - 'paid_amt' - 'status') is distinct from (to_jsonb(old) - 'paid_amt' - 'status') then
    raise exception 'Only owner, admin or purchasing can edit a bill. BILL_EDIT_DENIED' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists trg_supplier_bills_guard on public.supplier_bills;
create trigger trg_supplier_bills_guard before update or delete on public.supplier_bills
  for each row execute function public.supplier_bills__guard();
