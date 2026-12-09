-- Signup funnel: traffic source per new tenant + new-signup alert to platform admin (bell + push).
-- Source comes from auth signUp metadata (raw_user_meta_data.signup_source), written server-side by a trigger,
-- so no new anon-callable RPC. Own table (not tenants.config) so RLS can limit reads to platform admin + that tenant's owner.
-- Idempotent. Never blocks registration (trigger swallows its own errors).

create table if not exists public.tenant_signup_sources (
  tenant_id    uuid primary key references public.tenants(id) on delete cascade,
  channel      text not null default 'direct',
  src          text,
  utm_source   text,
  utm_medium   text,
  utm_campaign text,
  ref          text,
  landed_at    timestamptz,
  created_at   timestamptz not null default now(),
  deleted_at   timestamptz
);
alter table public.tenant_signup_sources enable row level security;
revoke all on public.tenant_signup_sources from anon;
revoke insert, update, delete on public.tenant_signup_sources from authenticated;
grant select on public.tenant_signup_sources to authenticated;

drop policy if exists tss_select on public.tenant_signup_sources;
create policy tss_select on public.tenant_signup_sources for select to authenticated
  using (
    public.is_platform_admin()
    or exists (select 1 from public.user_profiles u
               where u.id = auth.uid() and u.tenant_id = tenant_signup_sources.tenant_id
                 and lower(coalesce(u.role, '')) = 'owner' and u.deleted_at is null)
  );

create or replace function public.signup__clean(p text, p_len int default 64)
returns text language sql immutable as $$
  select nullif(left(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9_.\-]', '', 'g'), p_len), '')
$$;

create or replace function public.signup__channel(p_src text, p_utm text)
returns text language sql immutable as $$
  select case
    when v is null then 'direct'
    when v ~ '^(tiktok|tt|tik_tok)' then 'tiktok'
    when v ~ '^(instagram|ig|insta)' then 'instagram'
    when v ~ '^(facebook|fb|meta)' then 'facebook'
    when v ~ '^(threads|th)$' or v ~ '^threads' then 'threads'
    else 'other' end
  from (select lower(coalesce(public.signup__clean(p_src), public.signup__clean(p_utm))) v) x
$$;

create or replace function public.trg_signup_source_notify()
returns trigger language plpgsql security definer set search_path = public, auth as $$
declare
  t record; usr record; m jsonb; v_land timestamptz; v_ch text; v_ins int; v_who text; v_lbl_en text; v_lbl_bm text;
begin
  begin
    if lower(coalesce(new.role, '')) <> 'owner' or new.tenant_id is null then return new; end if;
    select id, name, code, created_at into t from public.tenants where id = new.tenant_id and deleted_at is null;
    if t.id is null or t.created_at < now() - interval '30 minutes' then return new; end if;
    if exists (select 1 from public.user_profiles p where p.tenant_id = new.tenant_id and p.id <> new.id) then return new; end if;

    select email, phone, raw_user_meta_data into usr from auth.users where id = new.id;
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

    v_lbl_en := case v_ch when 'tiktok' then 'TikTok' when 'instagram' then 'Instagram' when 'facebook' then 'Facebook'
                 when 'threads' then 'Threads' when 'direct' then 'Direct' else 'Other' end
                || coalesce(' (' || coalesce(public.signup__clean(m ->> 'src'), public.signup__clean(m ->> 'utm_source')) || ')', '');
    v_lbl_bm := replace(replace(v_lbl_en, 'Direct', 'Terus'), 'Other', 'Lain');
    v_who := concat_ws(' · ', nullif(usr.email, ''), nullif(usr.phone, ''));

    insert into public.notifications (tenant_id, user_id, actor_id, title, body, category, kind, type, priority, link, ref_table, ref_id, group_key)
    select pa.tenant_id, pa.id, null,
      left(case when lower(coalesce(pa.language, '')) = 'en' then 'New signup: ' else 'Signup baru: ' end || coalesce(t.name, t.code, '-'), 200),
      left(concat_ws(' · ', nullif(v_who, ''),
           case when lower(coalesce(pa.language, '')) = 'en' then 'Source: ' || v_lbl_en else 'Sumber: ' || v_lbl_bm end), 500),
      'self', 'for_you', 'platform.signup', 1,
      jsonb_build_object('page', 'admin', 'params', jsonb_build_object('view', 'tenant', 'id', new.tenant_id)),
      'tenants', new.tenant_id, 'signup:' || new.tenant_id
    from public.user_profiles pa
    where lower(coalesce(pa.role, '')) = 'platform_admin' and pa.deleted_at is null and coalesce(pa.is_active, true)
      and pa.tenant_id is not null and pa.id <> new.id;
  exception when others then
    raise warning 'trg_signup_source_notify: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.trg_signup_source_notify() from public, anon, authenticated;

drop trigger if exists trg_signup_source_notify on public.user_profiles;
create trigger trg_signup_source_notify after insert on public.user_profiles
  for each row execute function public.trg_signup_source_notify();
