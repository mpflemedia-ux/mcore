-- Closing batch: roadmap rows (Task 1–4). Task 6 row was added with its own change.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Cuti tahunan ikut Akta Kerja 1955 s.60E (tempoh khidmat)',
   'Fallback 14 hari diganti: <2 tahun = 8, 2–5 tahun = 12, 5 tahun ke atas = 16, dikira dari tarikh mula kerja (tiada tarikh = 8). employees.annual_leave_days yang diisi tetap menang. Baki cuti, bawa ke hadapan dan tooltip ikut tahun; borang pekerja papar "Ikut Akta Kerja: X hari berdasarkan tempoh khidmat" / "Per Employment Act: X days based on length of service". Tiada migrasi data.',
   'HR'),
  ('Cetakan Salary Disbursement: logo syarikat + warna kertas tetap',
   'sd-mobile-view.js: header cetakan #sdm-print guna logo yang sama dengan invois/slip gaji (tenants.logo_url, fallback huruf awal) dan token warna tetap .pdoc (latar putih, teks gelap) dalam tema cerah dan gelap.',
   'HR'),
  ('Slip gaji: butang Cetak sama dengan Ctrl+P (disahkan)',
   'printNow dan Ctrl+P diuji di live (cerah/gelap, EN/BM): kertas putih + hex tetap, tiada banner/FAB/bar, tiada kolum terpotong, satu halaman; nama dalam PDF melalui _pdocTranslit. Tiada perubahan kod diperlukan.',
   'HR'),
  ('UI mobile: input kad Salary Disbursement + link kembali 44px',
   'sd-mobile-cards.js: input/select kad SD 32px -> 44px pada <=900px (laptop kekal padat). MOBILE BASE: link "← Kembali" (div inline) jadi baris 44px. Disemak 375/390 x cerah/gelap x EN/BM pada SD, slip gaji dan butiran pelanggan: tiada skrol mendatar.',
   'UI')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in (
  'Cuti tahunan ikut Akta Kerja 1955 s.60E (tempoh khidmat)',
  'Cetakan Salary Disbursement: logo syarikat + warna kertas tetap',
  'Slip gaji: butang Cetak sama dengan Ctrl+P (disahkan)',
  'UI mobile: input kad Salary Disbursement + link kembali 44px');
