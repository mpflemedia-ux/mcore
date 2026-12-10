-- Roadmap: demo tempahan selaras dengan ciri app sebenar
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Demo tempahan: selaras dengan ciri app sebenar',
       'demo/tempahan: untung rugi ikut app sebenar (Jualan tidak termasuk caj hantar − Belanja yang owner rekod ikut kategori Bahan mentah / Pembungkusan / Gas & utiliti, + Margin); baris "Kos bahan (anggaran)" dan kos per produk dibuang. "Produk paling laku" (tiada dalam app) diganti "Senarai masak" (ada dalam app). Pelanggan: nama, telefon, alamat sahaja (kolum jumlah belian/order terakhir dibuang). Label status diselaraskan (Menunggu pengesahan, Sedang dimasak).',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Demo tempahan: selaras dengan ciri app sebenar');
update public.dev_roadmap_items set stage = 'completed' where title = 'Demo tempahan: selaras dengan ciri app sebenar';
