-- Signup alert follow-up: notify part split out (signup__notify_admins) so it can be replayed once for a tenant
-- and is dedup-safe; label shows raw src only for "Other", campaign appended.
-- Target = platform admin's current profile tenant (push-send only pushes when notification tenant = profile tenant).
-- Idempotent.

create or replace function public.signup__notify_admins(p_tenant uuid)
returns integer language plpgsql security definer set search_path = public, auth as $$
declare
  t record; s record; usr record; v_tail text; v_en text; v_bm text; v_who text; k int;
begin
  select id, name, code into t from public.tenants where id = p_tenant and deleted_at is null;
  select * into s from public.tenant_signup_sources where tenant_id = p_tenant and deleted_at is null;
  if t.id is null or s.tenant_id is null then return 0; end if;
  select u.email, u.phone into usr
    from public.user_profiles p join auth.users u on u.id = p.id
   where p.tenant_id = p_tenant and lower(coalesce(p.role, '')) = 'owner' and p.deleted_at is null
   order by p.created_at limit 1;

  v_tail := case when s.channel = 'other' then coalesce(' (' || coalesce(s.src, s.utm_source) || ')', '') else '' end
            || coalesce(' / ' || s.utm_campaign, '');
  v_en := case s.channel when 'tiktok' then 'TikTok' when 'instagram' then 'Instagram' when 'facebook' then 'Facebook'
            when 'threads' then 'Threads' when 'direct' then 'Direct' else 'Other' end || v_tail;
  v_bm := case s.channel when 'tiktok' then 'TikTok' when 'instagram' then 'Instagram' when 'facebook' then 'Facebook'
            when 'threads' then 'Threads' when 'direct' then 'Terus' else 'Lain' end || v_tail;
  v_who := concat_ws(' · ', nullif(usr.email, ''), nullif(usr.phone, ''));

  insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, ref_table, ref_id, group_key)
  select x.tid, pa.id, null,
    left(case when lower(coalesce(pa.language, '')) = 'en' then 'New signup: ' else 'Signup baru: ' end || coalesce(t.name, t.code, '-'), 200),
    left(concat_ws(' · ', nullif(v_who, ''),
         case when lower(coalesce(pa.language, '')) = 'en' then 'Source: ' || v_en else 'Sumber: ' || v_bm end), 500),
    'self', 'for_you', 'platform.signup', 1,
    jsonb_build_object('page', 'admin', 'params', jsonb_build_object('view', 'tenant', 'id', p_tenant)),
    'tenants', p_tenant, 'signup:' || p_tenant
  from public.user_profiles pa
  cross join lateral (select pa.tenant_id as tid) x
  where lower(coalesce(pa.role, '')) = 'platform_admin' and pa.deleted_at is null and coalesce(pa.is_active, true)
    and x.tid is not null
    and not exists (select 1 from public.user_profiles o where o.id = pa.id and o.tenant_id = p_tenant and lower(coalesce(o.role,'')) = 'owner')
    and not exists (select 1 from public.notifications n where n.user_id = pa.id
                      and n.type = 'platform.signup' and n.ref_id = p_tenant and n.deleted_at is null);
  get diagnostics k = row_count;
  return k;
end $$;
revoke all on function public.signup__notify_admins(uuid) from public, anon, authenticated;

create or replace function public.trg_signup_source_notify()
returns trigger language plpgsql security definer set search_path = public, auth as $$
declare
  t record; usr record; m jsonb; v_land timestamptz; v_ch text; v_ins int;
begin
  begin
    if lower(coalesce(new.role, '')) <> 'owner' or new.tenant_id is null then return new; end if;
    select id, created_at into t from public.tenants where id = new.tenant_id and deleted_at is null;
    if t.id is null or t.created_at < now() - interval '30 minutes' then return new; end if;
    if exists (select 1 from public.user_profiles p where p.tenant_id = new.tenant_id and p.id <> new.id) then return new; end if;

    select raw_user_meta_data into usr from auth.users where id = new.id;
    m := coalesce(usr.raw_user_meta_data -> 'signup_source', '{}'::jsonb);
    if jsonb_typeof(m) <> 'object' then m := '{}'::jsonb; end if;
    begin v_land := (m ->> 'landed_at')::timestamptz; exception when others then v_land := null; end;
    if v_land is not null and (v_land > now() + interval '1 day' or v_land < now() - interval '90 days') then v_land := null; end if;
    v_ch := public.signup__channel(m ->> 'src', m ->> 'utm_source');

    insert into public.tenant_signup_sources (tenant_id, channel, src, utm_source, utm_medium, utm_campaign, ref, landed_at)
    values (new.tenant_id, v_ch, public.signup__clean(m ->> 'src'), public.signup__clean(m ->> 'utm_source'),
            public.signup__clean(m ->> 'utm_medium'), public.signup__clean(m ->> 'utm_campaign'),
            public.signup__clean(m ->> 'ref'), v_land)
    on conflict (tenant_id) do nothing;
    get diagnostics v_ins = row_count;
    if v_ins = 0 then return new; end if;  -- already recorded -> no duplicate alert
    perform public.signup__notify_admins(new.tenant_id);
  exception when others then
    raise warning 'trg_signup_source_notify: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.trg_signup_source_notify() from public, anon, authenticated;
