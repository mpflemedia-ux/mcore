-- Roadmap: landing senarai ciri App Tempahan selaras app sebenar
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Landing: senarai ciri App Tempahan selaras app sebenar',
       '#home-based-business "Apa yang anda dapat" dikumpul ikut "Untuk pelanggan" (8) / "Untuk anda" (6). Diubah: bukti bayaran dimuat naik selepas order; untung rugi (jualan tolak belanja). Ditambah: sebut harga caj hantar sebelum bayaran; rekod belanja dengan snap gambar resit (AI isi); senarai masak ikut tarikh. BM/EN.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Landing: senarai ciri App Tempahan selaras app sebenar');
update public.dev_roadmap_items set stage = 'completed' where title = 'Landing: senarai ciri App Tempahan selaras app sebenar';
