-- M-Core: Delivery Order signatures like Payment Vouchers. Idempotent. Run after dk_sign_public_01.sql.
-- Separate 30-day single-use links for Delivered by and Received by; drawn signature + optional photo/PDF.
-- Delivered by records the signature only. Received by marks the DO delivered, like the existing confirmation link.
begin;

alter table public.dk_signatures add column if not exists storage_path text;
alter table public.dk_signatures add column if not exists attachment_path text;

create table if not exists public.do_sign_links (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id),
  doc_id uuid not null,
  slot text not null check (slot in ('delivered','received')),
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  lang text not null default 'en' check (lang in ('en','bm')),
  expires_at timestamptz not null default (now() + interval '30 days'),
  used_at timestamptz,
  revoked_at timestamptz,
  hidden boolean not null default false,
  created_by uuid,
  created_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index if not exists do_sign_links_doc_idx on public.do_sign_links (tenant_id, doc_id, slot);
alter table public.do_sign_links enable row level security;
revoke all on public.do_sign_links from public, anon, authenticated;
grant select on public.do_sign_links to authenticated;
grant all on public.do_sign_links to service_role;
drop policy if exists do_sign_links_read on public.do_sign_links;
create policy do_sign_links_read on public.do_sign_links for select to authenticated
  using (deleted_at is null and not hidden and tenant_id = (select p.tenant_id from public.user_profiles p where p.id = auth.uid()));

create or replace function public.do__sign_path_ok(p_tenant text, p_hash text, p_name text)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (
    select 1 from public.do_sign_links l
    join public.delivery_orders d on d.id = l.doc_id and d.tenant_id = l.tenant_id and d.deleted_at is null
    where l.tenant_id::text = p_tenant and l.token_hash = p_hash
      and l.used_at is null and l.revoked_at is null and l.deleted_at is null and l.expires_at > now()
      and (p_name ~ ('^' || p_tenant || '/do-sign/' || p_hash || '/sig-[a-z0-9-]+\.png$')
        or p_name ~ ('^' || p_tenant || '/do-sign/' || p_hash || '/att-[a-z0-9-]+\.(jpg|jpeg|png|webp|heic|heif|pdf)$'))
  )
$f$;
revoke all on function public.do__sign_path_ok(text,text,text) from public;
grant execute on function public.do__sign_path_ok(text,text,text) to anon, authenticated;

drop policy if exists doc_files_dosig_pub_ins on storage.objects;
create policy doc_files_dosig_pub_ins on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'doc-files' and (storage.foldername(name))[2] = 'do-sign'
    and public.do__sign_path_ok((storage.foldername(name))[1], (storage.foldername(name))[3], name));

drop policy if exists doc_files_dosig_app_ins on storage.objects;
create policy doc_files_dosig_app_ins on storage.objects for insert to authenticated
  with check (bucket_id = 'doc-files' and (storage.foldername(name))[2] = 'do-signatures'
    and (storage.foldername(name))[1] = (select p.tenant_id::text from public.user_profiles p where p.id = auth.uid())
    and public.dk__can('logistics')
    and exists (select 1 from public.delivery_orders d
      where d.id::text = (storage.foldername(storage.objects.name))[3]
        and d.tenant_id = (select p.tenant_id from public.user_profiles p where p.id = auth.uid())
        and d.deleted_at is null));

-- Internal core. Caller must hold the delivery_orders row lock.
create or replace function public.do__sign_core(p_tid uuid, p_id uuid, p_slot text, p_name text, p_note text,
  p_path text, p_attach text, p_via text, p_actor uuid, p_link uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare d public.delivery_orders%rowtype; g public.dk_signatures%rowtype; s record; l public.do_sign_links%rowtype;
  nm text := btrim(coalesce(p_name,'')); nt text := nullif(btrim(coalesce(p_note,'')), '');
  pre text; pa boolean := false; users uuid[]; done int; total int;
begin
  select * into d from public.delivery_orders where id = p_id and tenant_id = p_tid and deleted_at is null for update;
  if not found then raise exception 'document not found'; end if;
  select * into s from public.dk__slots('do') x where x.slot = p_slot;
  if s.slot is null then raise exception 'unknown slot'; end if;
  if length(nm) < 2 or length(nm) > 120 then raise exception 'name required'; end if;
  if length(nt) > 500 then raise exception 'note too long'; end if;
  select * into g from public.dk_signatures where tenant_id = p_tid and doc_type = 'do' and doc_id = p_id and slot = p_slot and deleted_at is null;
  if g.signed_at is not null or (p_slot = 'received' and d.received_at is not null) then raise exception 'already signed'; end if;

  if p_via = 'link' then
    select * into l from public.do_sign_links where id = p_link and tenant_id = p_tid and doc_id = p_id and slot = p_slot;
    pre := p_tid::text || '/do-sign/' || l.token_hash || '/';
    if p_path is null then raise exception 'signature required'; end if;
  else
    pre := p_tid::text || '/do-signatures/' || p_id::text || '/';
  end if;
  if p_path is not null then
    if p_path !~ ('^' || pre || 'sig-[a-z0-9-]+\.png$') or not exists (select 1 from storage.objects o where o.bucket_id='doc-files' and o.name=p_path) then
      raise exception 'invalid signature file';
    end if;
  end if;
  if p_attach is not null then
    if p_attach !~ ('^' || pre || 'att-[a-z0-9-]+\.(jpg|jpeg|png|webp|heic|heif|pdf)$') or not exists (select 1 from storage.objects o where o.bucket_id='doc-files' and o.name=p_attach) then
      raise exception 'invalid attachment';
    end if;
  end if;

  if p_actor is not null then
    pa := exists (select 1 from public.user_profiles u where u.id = p_actor and lower(coalesce(u.role,'')) = 'platform_admin');
  end if;

  insert into public.dk_signatures (tenant_id, doc_type, doc_id, slot, signer_user_id, signer_name, note, signed_at, via, storage_path, attachment_path)
  values (p_tid, 'do', p_id, p_slot, case when pa then null else p_actor end, nm, nt, now(), p_via, p_path, p_attach)
  on conflict (tenant_id, doc_type, doc_id, slot) where deleted_at is null
  do update set signer_user_id = excluded.signer_user_id, signer_name = excluded.signer_name, note = excluded.note,
    signed_at = excluded.signed_at, via = excluded.via, storage_path = excluded.storage_path, attachment_path = excluded.attachment_path;

  if p_slot = 'received' then
    update public.delivery_orders set status='delivered', delivered_at=coalesce(delivered_at,now()),
      received_by_name=nm, received_at=now(), received_note=nt
      where id=p_id and tenant_id=p_tid;
  end if;

  update public.do_sign_links set used_at = case when id = p_link then now() else used_at end,
      revoked_at = case when id = p_link then revoked_at else now() end
    where tenant_id=p_tid and doc_id=p_id and slot=p_slot and used_at is null and revoked_at is null and deleted_at is null;

  if not pa then
    insert into public.dk_doc_events (tenant_id, doc_type, doc_id, event, actor_id, actor_name, note)
    values (p_tid,'do',p_id,case when p_slot='received' then 'received' else 'signed' end,p_actor,nm,
      p_slot || case when p_via='link' then ' (link)' else '' end);
  end if;

  select count(*) filter (where x.signed_at is not null), count(*) into done,total
    from public.dk__slots('do') sl left join public.dk_signatures x
      on x.tenant_id=p_tid and x.doc_type='do' and x.doc_id=p_id and x.slot=sl.slot and x.deleted_at is null;

  if not pa then
    select array_agg(distinct u.id) into users from public.user_profiles u
      where u.tenant_id=p_tid and u.id in (g.requested_by, l.created_by) and lower(coalesce(u.role,'')) <> 'platform_admin';
    if p_slot='received' or p_via='link' or users is not null then
      perform public.dk__notify(p_tid,
        case when p_slot='received' or p_via='link' then array['owner','admin','manager']::text[] else null end,
        users, p_actor,
        case when p_slot='received' then 'Delivery received: ' else 'Signed · ' end || coalesce(d.do_no,'DO'),
        case when p_slot='received' then 'Penghantaran diterima: ' else 'Ditandatangani · ' end || coalesce(d.do_no,'DO'),
        left(nm,60) || ' signed "' || s.label_en || '" (' || done || '/' || total || ').',
        left(nm,60) || ' menandatangani "' || s.label_bm || '" (' || done || '/' || total || ').',
        case when p_slot='received' then 'logistics.do_received' else 'approval.dk_signed' end,
        jsonb_build_object('page','logistics','params',jsonb_build_object('view','do-detail','id',p_id,'hl',p_id),'icon','ti-signature'),
        'delivery_orders',p_id,null);
    end if;
  end if;
  return jsonb_build_object('ok',true,'done',done,'total',total,'signer_name',nm,'signed_at',now());
end;
$f$;
revoke all on function public.do__sign_core(uuid,uuid,text,text,text,text,text,text,uuid,uuid) from public, anon, authenticated;

create or replace function public.do_sign_state(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare t uuid := public.dk__tid(); st jsonb;
begin
  if t is null or not public.dk__can('logistics') then raise exception 'no access'; end if;
  if not exists (select 1 from public.delivery_orders where id=p_id and tenant_id=t and deleted_at is null) then raise exception 'document not found'; end if;
  st := public.dk_sign_state('do',p_id);
  return st || jsonb_build_object('do_sign',1,'do_status',(select d.status from public.delivery_orders d where d.id=p_id and d.tenant_id=t),'slots',coalesce((
    select jsonb_agg(e.v || jsonb_build_object('storage_path',g.storage_path,'attachment_path',g.attachment_path) order by e.n)
    from jsonb_array_elements(coalesce(st->'slots','[]'::jsonb)) with ordinality e(v,n)
    left join public.dk_signatures g on g.tenant_id=t and g.doc_type='do' and g.doc_id=p_id and g.slot=e.v->>'slot'
      and g.deleted_at is null and g.signed_at is not null
  ),'[]'::jsonb));
end;
$f$;

create or replace function public.do_sign_app(p_id uuid, p_slot text, p_name text, p_note text default null, p_path text default null, p_attach text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare t uuid := public.dk__tid(); r jsonb;
begin
  if t is null then raise exception 'not signed in'; end if;
  if not public.dk__can('logistics') then raise exception 'no access'; end if;
  if public.pv__view_only(t) then raise exception 'View-only support session'; end if;
  r := public.do__sign_core(t,p_id,p_slot,p_name,p_note,p_path,p_attach,'app',auth.uid(),null);
  return r || jsonb_build_object('state',public.do_sign_state(p_id));
end;
$f$;

create or replace function public.do_sign_link_create(p_id uuid, p_slot text, p_lang text default 'en')
returns jsonb language plpgsql security definer set search_path = public as $f$
declare t uuid := public.dk__tid(); d public.delivery_orders%rowtype; l public.do_sign_links%rowtype;
  tok text := replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-','');
begin
  if t is null then raise exception 'not signed in'; end if;
  if not public.dk__can('logistics') then raise exception 'no access'; end if;
  if public.pv__view_only(t) then raise exception 'View-only support session'; end if;
  if p_slot is null or p_slot not in ('delivered','received') then raise exception 'unknown slot'; end if;
  select * into d from public.delivery_orders where id=p_id and tenant_id=t and deleted_at is null for update;
  if not found then raise exception 'document not found'; end if;
  if exists (select 1 from public.dk_signatures where tenant_id=t and doc_type='do' and doc_id=p_id and slot=p_slot and deleted_at is null and signed_at is not null)
     or (p_slot='received' and d.received_at is not null) then raise exception 'already signed'; end if;
  -- A platform admin link must not invalidate a link the tenant already sent.
  update public.do_sign_links set revoked_at=now()
    where tenant_id=t and doc_id=p_id and slot=p_slot and used_at is null and revoked_at is null and deleted_at is null
      and (coalesce(public.dk__role(),'') <> 'platform_admin' or hidden);
  insert into public.do_sign_links(tenant_id,doc_id,slot,token_hash,lang,expires_at,hidden,created_by)
  values(t,p_id,p_slot,encode(sha256(convert_to(tok,'UTF8')),'hex'),case when p_lang='bm' then 'bm' else 'en' end,
    now()+interval '30 days',coalesce(public.dk__role()='platform_admin',false),auth.uid())
  returning * into l;
  return jsonb_build_object('token',tok,'expires_at',l.expires_at,'slot',p_slot);
end;
$f$;

create or replace function public.get_public_do_sign(p_token text)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare l public.do_sign_links%rowtype; d public.delivery_orders%rowtype; tn public.tenants%rowtype;
  items jsonb; cust text; sigs jsonb; g public.dk_signatures%rowtype;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok',false,'error','invalid'); end if;
  select * into l from public.do_sign_links where token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex') and deleted_at is null;
  if not found then return jsonb_build_object('ok',false,'error','invalid'); end if;
  if l.revoked_at is not null then return jsonb_build_object('ok',false,'error','invalid'); end if;
  if l.used_at is not null then return jsonb_build_object('ok',false,'error','used'); end if;
  if l.expires_at <= now() then return jsonb_build_object('ok',false,'error','expired'); end if;
  select * into d from public.delivery_orders where id=l.doc_id and tenant_id=l.tenant_id and deleted_at is null;
  if not found then return jsonb_build_object('ok',false,'error','invalid'); end if;
  select * into g from public.dk_signatures where tenant_id=l.tenant_id and doc_type='do' and doc_id=l.doc_id and slot=l.slot and deleted_at is null;
  if g.signed_at is not null or (l.slot='received' and d.received_at is not null) then return jsonb_build_object('ok',false,'error','signed'); end if;
  select * into tn from public.tenants where id=l.tenant_id;
  select c.name into cust from public.customers c where c.id=d.customer_id and c.tenant_id=l.tenant_id;
  select coalesce(jsonb_agg(jsonb_build_object('d',coalesce(i.description,''),'q',i.qty) order by i.created_at),'[]'::jsonb) into items
    from public.delivery_order_items i where i.tenant_id=l.tenant_id and i.delivery_order_id=l.doc_id;
  if jsonb_array_length(items)=0 and d.invoice_id is not null then
    select coalesce(jsonb_agg(jsonb_build_object('d',coalesce(i.description,''),'q',i.qty) order by i.line_no),'[]'::jsonb) into items
      from public.invoice_items i where i.tenant_id=l.tenant_id and i.invoice_id=d.invoice_id;
  end if;
  select jsonb_agg(jsonb_build_object('slot',s.slot,'label_en',s.label_en,'label_bm',s.label_bm,
      'name',case when x.signed_at is not null then x.signer_name end,'at',x.signed_at) order by s.ord) into sigs
    from public.dk__slots('do') s left join public.dk_signatures x
      on x.tenant_id=l.tenant_id and x.doc_type='do' and x.doc_id=l.doc_id and x.slot=s.slot and x.deleted_at is null;
  return jsonb_build_object('ok',true,'slot',l.slot,'expires_at',l.expires_at,
    'upload_prefix',l.tenant_id::text || '/do-sign/' || l.token_hash || '/',
    'company',jsonb_build_object('name',tn.name,'logo',tn.logo_url),
    'do',jsonb_build_object('no',d.do_no,'date',d.created_at,'status',d.status,'customer',cust,'address',d.delivery_address,
      'driver',d.driver_name,'vehicle',d.vehicle_no,'notes',d.notes),
    'items',items,'slots',sigs);
end;
$f$;

create or replace function public.do_sign_public(p_token text, p_name text, p_path text, p_attach text default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare l public.do_sign_links%rowtype; did uuid;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok',false,'error','invalid'); end if;
  select * into l from public.do_sign_links where token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex') and deleted_at is null;
  if not found then return jsonb_build_object('ok',false,'error','invalid'); end if;
  select id into did from public.delivery_orders where id=l.doc_id and tenant_id=l.tenant_id and deleted_at is null for update;
  if did is null then return jsonb_build_object('ok',false,'error','invalid'); end if;
  select * into l from public.do_sign_links where id=l.id and tenant_id=l.tenant_id and deleted_at is null for update;
  if not found or l.revoked_at is not null then return jsonb_build_object('ok',false,'error','invalid'); end if;
  if l.used_at is not null then return jsonb_build_object('ok',false,'error','used'); end if;
  if l.expires_at <= now() then return jsonb_build_object('ok',false,'error','expired'); end if;
  if length(btrim(coalesce(p_name,''))) < 2 or length(btrim(coalesce(p_name,''))) > 120 then return jsonb_build_object('ok',false,'error','name'); end if;
  if exists (select 1 from public.dk_signatures where tenant_id=l.tenant_id and doc_type='do' and doc_id=l.doc_id and slot=l.slot and deleted_at is null and signed_at is not null)
     or (l.slot='received' and exists (select 1 from public.delivery_orders where id=l.doc_id and tenant_id=l.tenant_id and received_at is not null)) then
    return jsonb_build_object('ok',false,'error','signed');
  end if;
  return public.do__sign_core(l.tenant_id,l.doc_id,l.slot,p_name,p_note,p_path,p_attach,'link',null,l.id);
end;
$f$;

-- Existing in-app signing: DO uses the same rules; other document types are unchanged.
create or replace function public.dk_sign(p_type text, p_id uuid, p_slot text, p_name text, p_note text default null::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare t uuid := public.dk__tid(); s record; d record; ref text; nxt record; done int; total int; req uuid;
begin
  if t is null then raise exception 'not signed in'; end if;
  if p_type = 'do' then return public.do_sign_app(p_id,p_slot,p_name,p_note,null,null); end if;
  select * into d from public.dk__doc(p_type);
  if d.tbl is null or not public.dk__can(d.module) then raise exception 'no access'; end if;
  ref := public.dk__doc_ref(p_type, p_id, t);
  if ref is null then raise exception 'document not found'; end if;
  select * into s from public.dk__slots(p_type) x where x.slot = p_slot;
  if s.slot is null then raise exception 'unknown slot'; end if;
  if s.who = 'approver' and not public.dk__is_approver() then raise exception 'approver role required'; end if;
  if coalesce(length(trim(p_name)), 0) < 2 then raise exception 'name required'; end if;
  if exists (select 1 from public.dk_signatures where tenant_id = t and doc_type = p_type and doc_id = p_id and slot = p_slot and deleted_at is null and signed_at is not null) then
    raise exception 'already signed';
  end if;
  insert into public.dk_signatures (tenant_id, doc_type, doc_id, slot, signer_user_id, signer_name, note, signed_at, via)
  values (t, p_type, p_id, p_slot, auth.uid(), left(trim(p_name), 120), left(p_note, 500), now(), 'app')
  on conflict (tenant_id, doc_type, doc_id, slot) where deleted_at is null
  do update set signer_user_id = auth.uid(), signer_name = left(trim(p_name), 120), note = left(p_note, 500), signed_at = now(), via = 'app'
  returning requested_by into req;
  insert into public.dk_doc_events (tenant_id, doc_type, doc_id, event, actor_id, actor_name, note) values (t, p_type, p_id, 'signed', auth.uid(), left(trim(p_name), 120), p_slot);
  select count(*) filter (where g.signed_at is not null), count(*) into done, total
  from public.dk__slots(p_type) x left join public.dk_signatures g on g.tenant_id = t and g.doc_type = p_type and g.doc_id = p_id and g.slot = x.slot and g.deleted_at is null;
  if req is not null then
    perform public.dk__notify(t, null, array[req], auth.uid(),
      'Signed · ' || coalesce(nullif(ref, '#'), upper(p_type)), 'Ditandatangani · ' || coalesce(nullif(ref, '#'), upper(p_type)),
      left(trim(p_name), 60) || ' signed "' || s.label_en || '" (' || done || '/' || total || ').',
      left(trim(p_name), 60) || ' menandatangani "' || s.label_bm || '" (' || done || '/' || total || ').',
      'approval.dk_signed', jsonb_build_object('page', d.page, 'params', jsonb_build_object('view', d.view, 'id', p_id, 'hl', p_id), 'icon', 'ti-signature'),
      d.tbl, p_id, 'dk_sign:' || p_id);
  end if;
  return jsonb_build_object('ok', true, 'done', done, 'total', total, 'state', public.dk_sign_state(p_type, p_id));
end;
$f$;

-- Existing confirmation link keeps working and never overwrites a recorded signature.
create or replace function public.public_do_confirm(p_token text, p_name text, p_note text default null::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare l record; d record; g public.dk_signatures%rowtype; nm text := btrim(coalesce(p_name, '')); nt text := nullif(btrim(coalesce(p_note, '')), ''); sharer uuid; k int;
begin
  select * into l from public.dk__pub_link(p_token, 'do');
  if l.id is null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if length(nm) < 2 or length(nm) > 120 then return jsonb_build_object('ok', false, 'error', 'name'); end if;
  if nt is not null and length(nt) > 500 then nt := left(nt, 500); end if;
  select count(*) into k from public.dk_doc_events e
   where e.tenant_id = l.tenant_id and e.doc_type = 'do' and e.doc_id = l.doc_id and e.event = 'received' and e.created_at > now() - interval '10 minutes';
  if k >= 5 then return jsonb_build_object('ok', false, 'error', 'rate'); end if;
  select x.id, x.do_no, x.received_at, x.received_by_name into d from public.delivery_orders x
   where x.id = l.doc_id and x.tenant_id = l.tenant_id and x.deleted_at is null for update;
  if d.id is null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if not exists (select 1 from public.dk__pub_link(p_token,'do')) then return jsonb_build_object('ok',false,'error','invalid'); end if;
  if d.received_at is not null then
    return jsonb_build_object('ok', true, 'already', true, 'received_by', d.received_by_name, 'received_at', d.received_at);
  end if;
  select * into g from public.dk_signatures where tenant_id=l.tenant_id and doc_type='do' and doc_id=d.id and slot='received' and deleted_at is null;
  if g.signed_at is not null then
    -- Older in-app signature: keep that signer and only complete the delivery record.
    update public.delivery_orders set status='delivered', delivered_at=coalesce(delivered_at,g.signed_at),
      received_by_name=g.signer_name, received_at=g.signed_at, received_note=g.note
      where id=d.id and tenant_id=l.tenant_id;
    return jsonb_build_object('ok',true,'already',true,'received_by',g.signer_name,'received_at',g.signed_at);
  end if;
  update public.delivery_orders set status = 'delivered', delivered_at = coalesce(delivered_at, now()),
    received_by_name = nm, received_at = now(), received_note = nt
  where id = d.id and tenant_id = l.tenant_id;
  insert into public.dk_signatures (tenant_id, doc_type, doc_id, slot, signer_name, note, signed_at, via)
  values (l.tenant_id, 'do', d.id, 'received', nm, nt, now(), 'link')
  on conflict (tenant_id, doc_type, doc_id, slot) where deleted_at is null
  do update set signer_name=excluded.signer_name, signed_at=excluded.signed_at, note=excluded.note, via='link', signer_user_id=null,
    storage_path=null, attachment_path=null;
  update public.do_sign_links set revoked_at=now()
    where tenant_id=l.tenant_id and doc_id=d.id and slot='received' and used_at is null and revoked_at is null and deleted_at is null;
  insert into public.dk_doc_events (tenant_id, doc_type, doc_id, event, actor_name, note) values (l.tenant_id, 'do', d.id, 'received', nm, nt);
  select s.created_by into sharer from public.doc_shares s where s.tenant_id = l.tenant_id and s.doc_type = 'do' and s.doc_id = d.id
   order by s.created_at desc limit 1;
  perform public.dk__notify(l.tenant_id, array['owner', 'admin', 'manager'], case when sharer is null then null else array[sharer] end, null,
    'Delivery received: ' || coalesce(d.do_no, 'DO'), 'Penghantaran diterima: ' || coalesce(d.do_no, 'DO'),
    'Confirmed by ' || nm, 'Disahkan oleh ' || nm, 'logistics.do_received',
    jsonb_build_object('page', 'logistics', 'params', jsonb_build_object('view', 'do-detail', 'id', d.id)), 'delivery_orders', d.id);
  return jsonb_build_object('ok', true, 'received_by', nm, 'received_at', now());
end;
$f$;

create or replace function public.dk_sign_reset(p_type text, p_id uuid, p_reason text default null::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare t uuid := public.dk__tid(); n int;
begin
  if t is null or public.dk__role() not in ('owner', 'admin', 'platform_admin') then raise exception 'owner/admin only'; end if;
  if public.dk__doc_ref(p_type, p_id, t) is null then raise exception 'document not found'; end if;
  if p_type='do' then
    perform 1 from public.delivery_orders where id=p_id and tenant_id=t for update;
    if public.pv__view_only(t) then raise exception 'View-only support session'; end if;
  end if;
  update public.dk_signatures set deleted_at = now() where tenant_id = t and doc_type = p_type and doc_id = p_id and deleted_at is null;
  get diagnostics n = row_count;
  update public.dk_sign_links set revoked_at = now() where tenant_id = t and doc_type = p_type and doc_id = p_id and used_at is null and revoked_at is null;
  if p_type='do' then
    update public.do_sign_links set revoked_at=now() where tenant_id=t and doc_id=p_id and used_at is null and revoked_at is null and deleted_at is null;
    update public.doc_public_links set revoked_at=now() where tenant_id=t and doc_type='do' and doc_id=p_id and revoked_at is null and deleted_at is null;
    update public.delivery_orders set status=case when status='delivered' then 'in_transit' else status end,
      delivered_at=null, received_by_name=null, received_at=null, received_note=null
      where id=p_id and tenant_id=t and received_at is not null;
  end if;
  if public.dk__role() <> 'platform_admin' then
    insert into public.dk_doc_events (tenant_id, doc_type, doc_id, event, actor_id, note) values (t, p_type, p_id, 'reset', auth.uid(), left(p_reason, 500));
  end if;
  return jsonb_build_object('ok', true, 'cleared', n);
end;
$f$;

revoke all on function public.do_sign_state(uuid) from public, anon;
revoke all on function public.do_sign_app(uuid,text,text,text,text,text) from public, anon;
revoke all on function public.do_sign_link_create(uuid,text,text) from public, anon;
grant execute on function public.do_sign_state(uuid) to authenticated;
grant execute on function public.do_sign_app(uuid,text,text,text,text,text) to authenticated;
grant execute on function public.do_sign_link_create(uuid,text,text) to authenticated;
revoke all on function public.get_public_do_sign(text) from public;
revoke all on function public.do_sign_public(text,text,text,text,text) from public;
grant execute on function public.get_public_do_sign(text) to anon, authenticated;
grant execute on function public.do_sign_public(text,text,text,text,text) to anon, authenticated;

commit;
notify pgrst, 'reload schema';
