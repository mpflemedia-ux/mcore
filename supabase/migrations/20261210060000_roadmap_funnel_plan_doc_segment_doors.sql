-- Roadmap: master funnel marketing plan doc + landing segment doors (T2)
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Dokumen induk: plan funnel marketing',
       'docs/marketing-funnel-plan.md: matlamat, 2 produk/segmen (M-CORE vs App Tempahan Bisnes dari Rumah), aliran funnel, item siap (PR #1198-#1217), status T1-T5, link bio rasmi 4 platform x 2 segmen, peraturan tetap.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Dokumen induk: plan funnel marketing');
update public.dev_roadmap_items set stage = 'completed' where title = 'Dokumen induk: plan funnel marketing';

insert into public.dev_roadmap_items (title, description, module, stage)
select 'Landing: pintu segmen + ?for=rumah + sumber dalam teks WhatsApp',
       'Bawah hero: "Saya ada syarikat atau kedai" (-> #pricing) / "Saya berniaga dari rumah" (-> #home-based-business). ?for=rumah buka terus seksyen app tempahan (hash eksplisit menang). ?src / utm_source (tiktok|instagram|facebook|threads, whitelist) -> teks pra-isi semua link WhatsApp + " (dari TikTok)" dsb.; disimpan sessionStorage untuk tab. EN/BM, light/dark, 380px + desktop diuji.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Landing: pintu segmen + ?for=rumah + sumber dalam teks WhatsApp');
update public.dev_roadmap_items set stage = 'completed' where title = 'Landing: pintu segmen + ?for=rumah + sumber dalam teks WhatsApp';
