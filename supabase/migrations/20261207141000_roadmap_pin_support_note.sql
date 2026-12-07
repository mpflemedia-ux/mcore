-- System Development: Security PIN — support-mode note + EN/BM PIN screen (completed).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'Security', 'completed' from (values
  ('PIN Keselamatan: nota mod Support + skrin PIN EN/BM',
   'Dalam mod Support Platform Admin, kad Tetapan → PIN Keselamatan papar nota "Ini PIN akaun anda sendiri (Platform Admin), bukan akaun tenant ini" (corak sama seperti kad Push); toast simpan pun jelas. Skrin PIN login (petunjuk, Sahkan PIN, Batal, ralat) EN/BM, default BM, ikut butang EN/BM. Data fix: PIN owner tenant ATASAN12 dibuang supaya owner boleh login dan tetapkan PIN baru sendiri.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where module = 'Security' and title = 'PIN Keselamatan: nota mod Support + skrin PIN EN/BM';
