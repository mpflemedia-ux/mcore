-- M-Core DK signatures — public WhatsApp sign links (17 Dec 2026). Idempotent / rerun-safe. Run AFTER dk_sign_fix_01.sql.
-- Staff documents ot / leave / exp / adv: a signed-in user creates a slot-bound link (7 days, single use, only the
-- SHA-256 of the token is stored, older open links for the same doc+slot are revoked). The signer opens
-- public-dk-sign.html (no login), sees the key fields + amount (never IC / bank / phone) and types a name.
-- "Approved by" through a link also approves OT and leave (same columns the in-app approve writes; staff
-- notification comes from the existing dk__staff_notify trigger). Expense claims and cash advances are
-- record-only (their in-app approve posts journals in the browser).

-- ---------- 1) links table ----------
create table if not exists public.dk_sign_links (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id),
  doc_type text not null check (doc_type in ('ot', 'leave', 'exp', 'adv')),
  doc_id uuid not null,
  slot text not null check (length(slot) between 1 and 24),
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  lang text not null default 'en' check (lang in ('en', 'bm')),
  expires_at timestamptz not null default now() + interval '7 days',
  used_at timestamptz,
  revoked_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  deleted_at timestamptz);
create index if not exists dk_sign_links_doc_idx on public.dk_sign_links (tenant_id, doc_type, doc_id, slot);
alter table public.dk_sign_links enable row level security;
revoke all on public.dk_sign_links from anon;
revoke insert, update, delete, truncate, references, trigger on public.dk_sign_links from authenticated;
grant select on public.dk_sign_links to authenticated;
drop policy if exists dk_sign_links_read on public.dk_sign_links;
create policy dk_sign_links_read on public.dk_sign_links for select to authenticated
  using (deleted_at is null and tenant_id = (select p.tenant_id from public.user_profiles p where p.id = auth.uid()));

-- ---------- 2) create a link (signed-in) ----------
create or replace function public.dk_sign_link_create(p_type text, p_id uuid, p_slot text, p_lang text default 'en') returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t uuid := public.dk__tid(); d record; s record; st text; del timestamptz; l public.dk_sign_links%rowtype;
  tok text := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
begin
  if t is null then raise exception 'not signed in'; end if;
  if p_type is null or p_type not in ('ot', 'leave', 'exp', 'adv') then raise exception 'link signing not available'; end if;
  select * into d from public.dk__doc(p_type);
  if d.tbl is null or not public.dk__can(d.module) then raise exception 'no access'; end if;
  if public.pv__view_only(t) then raise exception 'View-only support session'; end if;
  execute format('select lower(coalesce(status, ''pending'')), deleted_at from public.%I where id = $1 and tenant_id = $2', d.tbl) into st, del using p_id, t;
  if st is null or del is not null then raise exception 'document not found'; end if;
  if st in ('rejected', 'cancelled', 'void') then raise exception 'document already decided'; end if;
  select * into s from public.dk__slots(p_type) x where x.slot = p_slot;
  if s.slot is null then raise exception 'unknown slot'; end if;
  if s.who = 'approver' and not public.dk__is_approver() then raise exception 'approver role required'; end if;
  if exists (select 1 from public.dk_signatures g where g.tenant_id = t and g.doc_type = p_type and g.doc_id = p_id and g.slot = p_slot and g.deleted_at is null and g.signed_at is not null) then
    raise exception 'already signed';
  end if;
  update public.dk_sign_links set revoked_at = now()
   where tenant_id = t and doc_type = p_type and doc_id = p_id and slot = p_slot and used_at is null and revoked_at is null and deleted_at is null;
  insert into public.dk_sign_links (tenant_id, doc_type, doc_id, slot, token_hash, lang, created_by)
  values (t, p_type, p_id, p_slot, encode(sha256(convert_to(tok, 'UTF8')), 'hex'), case when p_lang = 'bm' then 'bm' else 'en' end, auth.uid())
  returning * into l;
  return jsonb_build_object('token', tok, 'link_id', l.id, 'expires_at', l.expires_at, 'slot', p_slot);
end;
$$;

-- link row for a raw token (any state) — internal
create or replace function public.dk__sign_link(p_token text) returns public.dk_sign_links
language sql stable security definer set search_path = public as $$
  select l.* from public.dk_sign_links l
  where p_token ~ '^[0-9a-f]{64}$' and l.token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and l.deleted_at is null
  limit 1
$$;

-- document summary for the public page (key fields + amount; never IC, bank or phone)
create or replace function public.dk__sign_doc(p_type text, p_id uuid, p_tid uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if p_type = 'ot' then
    select jsonb_build_object('status', o.status, 'date', o.claim_date, 'day_type', o.day_type, 'hours', o.ot_hours, 'hours_worked', o.hours_worked,
      'approved_hours', o.approved_hours, 'amount', coalesce(o.approved_amount, o.amount), 'staff', coalesce(nullif(trim(e.nickname), ''), e.name), 'note', left(o.note, 300))
      into r from public.ot_claims o left join public.employees e on e.id = o.employee_id and e.tenant_id = o.tenant_id
     where o.id = p_id and o.tenant_id = p_tid and o.deleted_at is null;
  elsif p_type = 'leave' then
    select jsonb_build_object('status', l.status, 'leave_type', l.leave_type, 'start', l.start_date, 'end', l.end_date, 'days', l.days_count,
      'half', l.is_half_day, 'session', l.half_session, 'reason', left(l.reason, 300), 'staff', coalesce(nullif(trim(e.nickname), ''), e.name))
      into r from public.leave_requests l left join public.employees e on e.id = l.employee_id and e.tenant_id = l.tenant_id
     where l.id = p_id and l.tenant_id = p_tid and l.deleted_at is null;
  elsif p_type = 'exp' then
    select jsonb_build_object('status', x.status, 'ref', x.ref_no, 'date', x.claim_date, 'description', left(x.description, 300), 'amount', x.total_amount, 'staff', u.full_name)
      into r from public.expense_claims x left join public.user_profiles u on u.id = x.claimed_by and u.tenant_id = x.tenant_id
     where x.id = p_id and x.tenant_id = p_tid and x.deleted_at is null;
  elsif p_type = 'adv' then
    select jsonb_build_object('status', a.status, 'date', a.request_date, 'reason', left(a.reason, 300), 'amount', a.amount, 'staff', coalesce(nullif(trim(e.nickname), ''), e.name))
      into r from public.cash_advances a left join public.employees e on e.id = a.employee_id and e.tenant_id = a.tenant_id
     where a.id = p_id and a.tenant_id = p_tid and a.deleted_at is null;
  end if;
  return r;
end;
$$;

-- ---------- 3) public read (anon) ----------
create or replace function public.get_public_dk_sign(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.dk_sign_links%rowtype; doc jsonb; tn public.tenants%rowtype; cp jsonb; s record; g record;
begin
  select * into l from public.dk__sign_link(btrim(coalesce(p_token, '')));
  if l.id is null or l.revoked_at is not null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  doc := public.dk__sign_doc(l.doc_type, l.doc_id, l.tenant_id);
  if doc is null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  select * into s from public.dk__slots(l.doc_type) x where x.slot = l.slot;
  select * into g from public.dk_signatures x where x.tenant_id = l.tenant_id and x.doc_type = l.doc_type and x.doc_id = l.doc_id and x.slot = l.slot and x.deleted_at is null;
  if l.used_at is not null then
    return jsonb_build_object('ok', false, 'error', 'used', 'signer_name', g.signer_name, 'signed_at', g.signed_at);
  end if;
  if l.expires_at <= now() then return jsonb_build_object('ok', false, 'error', 'expired'); end if;
  select * into tn from public.tenants where id = l.tenant_id;
  cp := coalesce(tn.config->'company_profile', '{}'::jsonb);
  return jsonb_build_object('ok', true, 'doc_type', l.doc_type, 'slot', l.slot, 'who', s.who, 'label_en', s.label_en, 'label_bm', s.label_bm,
    'lang', l.lang, 'expires_at', l.expires_at, 'signed', g.signed_at is not null, 'signer_name', g.signer_name, 'signed_at', g.signed_at,
    'company', jsonb_build_object('name', coalesce(nullif(tn.name, ''), cp->>'name'), 'logo', coalesce(nullif(tn.logo_url, ''), cp->>'logo_url')),
    'doc', doc,
    'slots', coalesce((select jsonb_agg(jsonb_build_object('slot', x.slot, 'en', x.label_en, 'bm', x.label_bm, 'name', y.signer_name, 'at', y.signed_at) order by x.ord)
      from public.dk__slots(l.doc_type) x left join public.dk_signatures y on y.tenant_id = l.tenant_id and y.doc_type = l.doc_type and y.doc_id = l.doc_id and y.slot = x.slot and y.deleted_at is null), '[]'::jsonb));
end;
$$;

-- ---------- 4) public sign (anon) ----------
create or replace function public.dk_sign_public(p_token text, p_name text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  h text; l public.dk_sign_links%rowtype; d record; s record; st text; del timestamptz; ref text; req uuid; appr boolean := false;
  nm text := left(btrim(coalesce(p_name, '')), 120); nt text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
  lbl_en text; lbl_bm text; ws uuid[];
begin
  if p_token is null or btrim(p_token) !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  h := encode(sha256(convert_to(btrim(p_token), 'UTF8')), 'hex');
  select * into l from public.dk_sign_links where token_hash = h and deleted_at is null for update;
  if not found or l.revoked_at is not null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if l.used_at is not null then return jsonb_build_object('ok', false, 'error', 'used'); end if;
  if l.expires_at <= now() then return jsonb_build_object('ok', false, 'error', 'expired'); end if;
  if length(nm) < 2 then return jsonb_build_object('ok', false, 'error', 'name'); end if;
  select * into d from public.dk__doc(l.doc_type);
  execute format('select lower(coalesce(status, ''pending'')), deleted_at from public.%I where id = $1 and tenant_id = $2', d.tbl) into st, del using l.doc_id, l.tenant_id;
  if st is null or del is not null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if st in ('rejected', 'cancelled', 'void') then return jsonb_build_object('ok', false, 'error', 'decided'); end if;
  select * into s from public.dk__slots(l.doc_type) x where x.slot = l.slot;
  if exists (select 1 from public.dk_signatures g where g.tenant_id = l.tenant_id and g.doc_type = l.doc_type and g.doc_id = l.doc_id and g.slot = l.slot and g.deleted_at is null and g.signed_at is not null) then
    update public.dk_sign_links set revoked_at = now() where id = l.id;
    return jsonb_build_object('ok', false, 'error', 'signed');
  end if;
  insert into public.dk_signatures (tenant_id, doc_type, doc_id, slot, signer_user_id, signer_name, note, signed_at, via)
  values (l.tenant_id, l.doc_type, l.doc_id, l.slot, null, nm, nt, now(), 'link')
  on conflict (tenant_id, doc_type, doc_id, slot) where deleted_at is null
  do update set signer_user_id = null, signer_name = excluded.signer_name, note = excluded.note, signed_at = now(), via = 'link'
  returning requested_by into req;
  update public.dk_sign_links set used_at = now() where id = l.id;
  -- other open links for this slot stop working
  update public.dk_sign_links set revoked_at = now() where tenant_id = l.tenant_id and doc_type = l.doc_type and doc_id = l.doc_id and slot = l.slot and id <> l.id and used_at is null and revoked_at is null;
  insert into public.dk_doc_events (tenant_id, doc_type, doc_id, event, actor_name, note) values (l.tenant_id, l.doc_type, l.doc_id, 'signed', nm, l.slot || ' (link)');
  -- "Approved by" via link approves OT / leave (same columns as the in-app approve; no approver user behind a link)
  if s.who = 'approver' and st in ('pending', 'submitted') then
    if l.doc_type = 'ot' then
      update public.ot_claims set status = 'approved', approved_hours = coalesce(approved_hours, ot_hours), approved_amount = coalesce(approved_amount, amount), approved_at = now()
       where id = l.doc_id and tenant_id = l.tenant_id and deleted_at is null and lower(coalesce(status, 'pending')) in ('pending', 'submitted');
      appr := found;
    elsif l.doc_type = 'leave' then
      update public.leave_requests set status = 'approved'
       where id = l.doc_id and tenant_id = l.tenant_id and deleted_at is null and lower(coalesce(status, 'pending')) in ('pending', 'submitted');
      appr := found;
    end if;
  end if;
  -- tell whoever asked (requester + link creator), in their own language; no amounts
  ref := coalesce(nullif(public.dk__doc_ref(l.doc_type, l.doc_id, l.tenant_id), '#'), upper(l.doc_type));
  ws := array_remove(array[req, l.created_by], null);
  if array_length(ws, 1) is not null then
    perform public.dk__notify(l.tenant_id, null, ws, null,
      'Signed via link · ' || ref, 'Ditandatangani melalui pautan · ' || ref,
      left(nm, 60) || ' signed "' || s.label_en || '"' || case when appr then ' — approved.' else '.' end,
      left(nm, 60) || ' menandatangani "' || s.label_bm || '"' || case when appr then ' — diluluskan.' else '.' end,
      'approval.dk_signed', jsonb_build_object('page', d.page, 'params', jsonb_build_object('view', d.view, 'id', l.doc_id, 'hl', l.doc_id), 'icon', 'ti-signature'),
      d.tbl, l.doc_id, 'dk_sign:' || l.doc_id);
  end if;
  return jsonb_build_object('ok', true, 'approved', appr, 'signer_name', nm, 'signed_at', now());
end;
$$;

-- ---------- 5) reset also revokes open links ----------
create or replace function public.dk_sign_reset(p_type text, p_id uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t uuid := public.dk__tid(); n int;
begin
  if t is null or public.dk__role() not in ('owner', 'admin', 'platform_admin') then raise exception 'owner/admin only'; end if;
  if public.dk__doc_ref(p_type, p_id, t) is null then raise exception 'document not found'; end if;
  update public.dk_signatures set deleted_at = now() where tenant_id = t and doc_type = p_type and doc_id = p_id and deleted_at is null;
  get diagnostics n = row_count;
  update public.dk_sign_links set revoked_at = now() where tenant_id = t and doc_type = p_type and doc_id = p_id and used_at is null and revoked_at is null;
  if public.dk__role() <> 'platform_admin' then
    insert into public.dk_doc_events (tenant_id, doc_type, doc_id, event, actor_id, note) values (t, p_type, p_id, 'reset', auth.uid(), left(p_reason, 500));
  end if;
  return jsonb_build_object('ok', true, 'cleared', n);
end;
$$;

-- ---------- 6) grants ----------
revoke all on function public.dk_sign_link_create(text, uuid, text, text) from public, anon;
grant execute on function public.dk_sign_link_create(text, uuid, text, text) to authenticated;
revoke all on function public.dk__sign_link(text) from public, anon, authenticated;
revoke all on function public.dk__sign_doc(text, uuid, uuid) from public, anon, authenticated;
revoke all on function public.get_public_dk_sign(text) from public;
grant execute on function public.get_public_dk_sign(text) to anon, authenticated;
revoke all on function public.dk_sign_public(text, text, text) from public;
grant execute on function public.dk_sign_public(text, text, text) to anon, authenticated;
revoke all on function public.dk_sign_reset(text, uuid, text) from public, anon;
grant execute on function public.dk_sign_reset(text, uuid, text) to authenticated;
