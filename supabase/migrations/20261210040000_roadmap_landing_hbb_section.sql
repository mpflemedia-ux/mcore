-- Roadmap: landing section for the home-based business order app package
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Landing: seksyen Pakej App Tempahan Bisnes dari Rumah',
       'Landing (index.html): seksyen #home-based-business antara Ops pilihan dan Program Referral. 3 masalah, 11 ciri (hanya yang wujud dalam app tempahan sedia ada), kad harga RM599 setup + RM49/bulan, Termasuk/Tidak termasuk, Domain sendiri: tanya kami, 4 langkah Cara mula, CTA WhatsApp demo 15 minit (teks pakej ikut bahasa, PLATFORM_WHATSAPP), slot butang demo tersembunyi. Nav App Tempahan/Order App di desktop, tablet, panel menu dan footer. EN/BM.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Landing: seksyen Pakej App Tempahan Bisnes dari Rumah');
update public.dev_roadmap_items set stage = 'completed' where title = 'Landing: seksyen Pakej App Tempahan Bisnes dari Rumah';
