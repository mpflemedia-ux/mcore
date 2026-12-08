-- System Development: title-case opt-in + data repair (completed).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Title-case opt-in for master names only (no timer, no synthetic events)',
   'Auto Title Case hanya pada nama induk (Pekerja, Pelanggan, Pembekal, Carta Akaun) selepas pengguna menaip. Huruf besar penuh kekal (SDN, BHD, KWSP, CIMB), bin/binti/a/l/a/p ikut apa ditaip. Medan lain (alamat, keterangan, tajuk, nota) disimpan tepat seperti ditaip. Tiada pemasa, tiada event sintetik — pautan pelanggan invois dan tajuk PVD tak lagi terganggu.', 'UI'),
  ('Data repair: invoice customer links, bank name casing, acronyms',
   'Pautan pelanggan invois disambung semula hanya bila nama padan tepat satu pelanggan aktif; nama bank diseragamkan (CIMB, RHB, AmBank, Maybank, Public Bank, dll.) untuk pekerja, pembekal, PV dan baris PVD; akronim KWSP, PERKESO, SOCSO, EIS, LHDN, PCB, SST, EPF dipulihkan dalam tajuk PVD dan keterangan PV/PVD. Nama penerima tidak disentuh.', 'core')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed'
 where title in ('Title-case opt-in for master names only (no timer, no synthetic events)', 'Data repair: invoice customer links, bank name casing, acronyms');
