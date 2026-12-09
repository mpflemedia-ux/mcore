-- Platform WhatsApp number change (old → 60122073140) for the platform's own tenant MP Workspace (code MPWORK24) only.
-- Updates tenants.phone and tenants.config.company_profile.phone when they hold the old number. Client tenants untouched.
-- Idempotent. Plus System Development roadmap row.
do $$
declare n_phone int; n_cfg int;
begin
  update public.tenants set phone = '0122073140'
   where upper(code) = 'MPWORK24' and regexp_replace(coalesce(phone, ''), '\D', '', 'g') in ('01169980433', '601169980433');
  get diagnostics n_phone = row_count;
  update public.tenants set config = jsonb_set(config, '{company_profile,phone}', to_jsonb('0122073140'::text))
   where upper(code) = 'MPWORK24' and regexp_replace(coalesce(config #>> '{company_profile,phone}', ''), '\D', '', 'g') in ('01169980433', '601169980433');
  get diagnostics n_cfg = row_count;
  if exists (select 1 from public.tenants where upper(code) = 'MPWORK24'
             and (regexp_replace(coalesce(phone, ''), '\D', '', 'g') ~ '69980433' or config::text ~ '6[^0-9]{0,2}9[^0-9]{0,2}9[^0-9]{0,2}8[^0-9]{0,2}0[^0-9]{0,2}4[^0-9]{0,2}3[^0-9]{0,2}3')) then
    raise exception 'ASSERT old number still on MPWORK24';
  end if;
  raise notice 'MPWORK24: phone %, config %', n_phone, n_cfg;
end $$;

insert into public.dev_roadmap_items (title, description, module, stage)
select 'Tukar nombor WhatsApp platform ke 60122073140',
       'Nombor WhatsApp/telefon platform M-CORE ditukar ke +60 12-207 3140 di landing (hero, penutup, Harga 4 pelan, Perkhidmatan 3 kad, JSON-LD) dan app (modal naik taraf/bayaran WhatsApp, CTA Content AI). Satu sumber: PLATFORM_WHATSAPP / PLATFORM_PHONE_DISPLAY / PLATFORM_PHONE_TEL. Profil tenant MP Workspace dikemas kini.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Tukar nombor WhatsApp platform ke 60122073140');
update public.dev_roadmap_items set stage = 'completed' where title = 'Tukar nombor WhatsApp platform ke 60122073140';
