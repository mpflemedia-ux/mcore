-- Roadmap: T3 app demo segmen B (static, localStorage) + item screenshot POS (belum: tangkapan gagal, menunggu kebenaran baharu)
insert into public.dev_roadmap_items (title, description, module, stage)
select v.title, v.description, v.module, v.stage
from (values
  ('T3: App demo Kek & Kuih Mawar Lestari (Demo)',
   'Demo awam App Tempahan Bisnes dari Rumah di /demo/tempahan/ (satu fail statik, tiada panggilan rangkaian/Supabase). Pelanggan: menu 11 produk (gambar SVG lukisan sendiri), troli, ambil/hantar + tarikh, bukti bayaran (dalam pelayar sahaja / contoh), semak status. Owner (tanpa password): order + tukar status, pelanggan, jualan hari/minggu/bulan + untung rugi contoh, resit. Banner "Ini demo. Order tidak diproses." Data localStorage, reset automatik setiap hari + butang set semula. WhatsApp +60 12-207 3140 dengan sumber ?src. Landing: butang "Cuba demo" diaktifkan (bawa ?src).',
   'core', 'completed'),
  ('Landing: screenshot POS diambil semula',
   'Tangkapan semula img/landing/pos.* (tiada lencana stok pada servis) belum berjaya: skrin POS masih memuat semasa sesi login sekali-guna. Hash password demo dipulihkan dan disahkan sama. Perlu kebenaran owner baharu untuk cuba semula.',
   'core', 'planned')
) v(title, description, module, stage)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.title);
update public.dev_roadmap_items set stage = 'completed' where title = 'T3: App demo Kek & Kuih Mawar Lestari (Demo)';
