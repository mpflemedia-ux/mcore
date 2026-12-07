-- System Development: PV print signed-only slots, PDF transliteration, payee master match + PV-0016 fix (completed).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'vouchers', 'completed' from (values
  ('PV print: slot tandatangan hanya untuk yang dah ditandatangani',
   'Cetak/PDF PV & PVD: hanya peranan dengan tandatangan aktif dicetak (imej, nama, tarikh). Tiada tandatangan = tiada blok tandatangan. Nama sama digabung satu slot.'),
  ('PDF/nama fail: transliterasi aksara (ı, é, ×, →) — tiada huruf hilang',
   '_pdocTranslit/_pdocPdfText: aksara bukan ASCII ditukar ke padanan ASCII (bukan dibuang) dalam PDF PV/PVD, slip gaji, dokumen, resit bayaran, resit POS dan nama fail.'),
  ('PV: nama penerima ikut rekod master bila padan + data fix PV-0016',
   'Teks bebas yang padan tepat 1 pekerja/pembekal aktif: chip "guna rekod ini?" (ditekan sahaja baru link + ejaan master; bank ditawar, tak diisi automatik). Banyak rekod sama nama: pilih dari senarai. Dipilih dari senarai: simpan nama master. Data fix PV-0016 (penerima dipaut ke rekod pekerja).')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where module = 'vouchers' and title in (
  'PV print: slot tandatangan hanya untuk yang dah ditandatangani',
  'PDF/nama fail: transliterasi aksara (ı, é, ×, →) — tiada huruf hilang',
  'PV: nama penerima ikut rekod master bila padan + data fix PV-0016');
