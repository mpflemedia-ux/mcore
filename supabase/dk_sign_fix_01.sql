-- M-Core DK signatures — fix 01 (17 Dec 2026). Idempotent / rerun-safe.
-- 1) founder can sign approver slots (dk__is_approver)
-- 2) dk_sign_request: approver slots notify owner/admin/founder/manager/finance/hr/accountant/supervisor;
--    'any' slots (Claimant / Applicant / Requested by) notify the claimant's own user (dk__emp_user / claimed_by);
--    no duplicate while the same request is still unread; platform-admin requests stay invisible
--    (neutral "M-Core" name, no tenant timeline event).
-- 3) dk_signatures: no direct grants for anon; authenticated read-only (writes only via the RPCs).

create or replace function public.dk__is_approver() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.dk__role() in ('owner', 'admin', 'founder', 'platform_admin', 'manager', 'finance', 'hr', 'accountant', 'supervisor'), false)
$$;

-- the claimant's user for staff documents (ot/leave/adv: employee_id -> user; exp: claimed_by). null when unknown.
create or replace function public.dk__claimant_user(p_type text, p_id uuid, p_tid uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  if p_type = 'exp' then
    select e.claimed_by into v from public.expense_claims e where e.id = p_id and e.tenant_id = p_tid;
    if v is not null and not exists (select 1 from public.user_profiles u where u.id = v and u.tenant_id = p_tid) then v := null; end if;
    return v;
  elsif p_type = 'ot' then
    select public.dk__emp_user(p_tid, o.employee_id) into v from public.ot_claims o where o.id = p_id and o.tenant_id = p_tid;
  elsif p_type = 'leave' then
    select public.dk__emp_user(p_tid, l.employee_id) into v from public.leave_requests l where l.id = p_id and l.tenant_id = p_tid;
  elsif p_type = 'adv' then
    select public.dk__emp_user(p_tid, a.employee_id) into v from public.cash_advances a where a.id = p_id and a.tenant_id = p_tid;
  end if;
  return v;
exception when others then return null;
end;
$$;
revoke all on function public.dk__claimant_user(text, uuid, uuid) from public, anon, authenticated;

create or replace function public.dk_sign_request(p_type text, p_id uuid, p_slot text, p_user uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t uuid := public.dk__tid(); s record; d record; ref text; nm text; n int := 0; pa boolean; cu uuid; who uuid[];
begin
  if t is null then raise exception 'not signed in'; end if;
  select * into d from public.dk__doc(p_type);
  if d.tbl is null or not public.dk__can(d.module) then raise exception 'no access'; end if;
  ref := public.dk__doc_ref(p_type, p_id, t);
  if ref is null then raise exception 'document not found'; end if;
  select * into s from public.dk__slots(p_type) x where x.slot = p_slot;
  if s.slot is null then raise exception 'unknown slot'; end if;
  if p_user is not null and not exists (select 1 from public.user_profiles where id = p_user and tenant_id = t) then raise exception 'user not in tenant'; end if;
  pa := public.dk__role() = 'platform_admin';
  insert into public.dk_signatures (tenant_id, doc_type, doc_id, slot, requested_at, requested_by, requested_user)
  values (t, p_type, p_id, p_slot, now(), auth.uid(), p_user)
  on conflict (tenant_id, doc_type, doc_id, slot) where deleted_at is null
  do update set requested_at = now(), requested_by = auth.uid(), requested_user = coalesce(excluded.requested_user, dk_signatures.requested_user)
  where dk_signatures.signed_at is null;
  if pa then nm := null; else select full_name into nm from public.user_profiles where id = auth.uid(); end if;
  if not pa then
    insert into public.dk_doc_events (tenant_id, doc_type, doc_id, event, actor_id, actor_name, note) values (t, p_type, p_id, 'requested', auth.uid(), nm, p_slot);
  end if;
  if p_user is null and s.who = 'any' then cu := public.dk__claimant_user(p_type, p_id, t); end if;
  -- recipients: named user, else approvers (approver slot) or the claimant (any slot); never the actor; skip anyone with the same request still unread
  select array_agg(u.id) into who from public.user_profiles u
  where u.tenant_id = t and coalesce(u.is_active, true) and u.id <> auth.uid()
    and ((p_user is not null and u.id = p_user)
      or (p_user is null and s.who = 'approver' and lower(coalesce(u.role, '')) in ('owner', 'admin', 'founder', 'manager', 'finance', 'hr', 'accountant', 'supervisor'))
      or (cu is not null and u.id = cu))
    and not exists (select 1 from public.notifications x where x.tenant_id = t and x.user_id = u.id and x.type = 'approval.dk_sign'
      and x.ref_id = p_id and x.read_at is null and x.deleted_at is null and coalesce(x.link->'params'->>'sign', '') = p_slot);
  if who is not null then
    n := public.dk__notify(t, null, who, auth.uid(),
      'Signature needed · ' || coalesce(nullif(ref, '#'), upper(p_type)), 'Tandatangan diperlukan · ' || coalesce(nullif(ref, '#'), upper(p_type)),
      coalesce(nm, case when pa then 'M-Core' else 'A teammate' end) || ' asks you to sign as "' || s.label_en || '". Tap to review and sign.',
      coalesce(nm, case when pa then 'M-Core' else 'Rakan sepasukan' end) || ' minta anda tandatangan sebagai "' || s.label_bm || '". Ketik untuk semak dan tandatangan.',
      'approval.dk_sign', jsonb_build_object('page', d.page, 'params', jsonb_build_object('view', d.view, 'id', p_id, 'hl', p_id, 'sign', p_slot), 'icon', 'ti-signature'),
      d.tbl, p_id, 'dk_sign:' || p_id);
  end if;
  return jsonb_build_object('ok', true, 'notified', n, 'state', public.dk_sign_state(p_type, p_id));
end;
$$;
grant execute on function public.dk_sign_request(text, uuid, text, uuid) to authenticated;
revoke all on function public.dk_sign_request(text, uuid, text, uuid) from public, anon;

-- dk_signatures: read-only for signed-in users (RLS tenant policy unchanged); nothing for anon
revoke all on public.dk_signatures from anon;
revoke insert, update, delete, truncate, references, trigger on public.dk_signatures from authenticated;
grant select on public.dk_signatures to authenticated;
