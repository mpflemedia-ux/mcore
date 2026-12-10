-- Roadmap: shorter BM-first sign-up form, invite code behind a link
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Borang Daftar: pendek, BM penuh, kod jemputan tersembunyi',
       'Skrin auth app: halaman auth kini skrol sendiri (html/body overflow:hidden untuk shell sebelum ini memotong borang di phone). Daftar 4 ruangan (Nama penuh, Nama bisnes, Emel, Kata laluan + tunjuk/sembunyi); Sahkan kata laluan dibuang; kod jemputan di sebalik "Ada kod jemputan?" (buka sendiri bila link jemputan). Label, placeholder, butang dan mesej ralat Log Masuk/Daftar/Lupa kata laluan/Kod reset/Reset link dalam BM/EN. Butang Daftar 380px: y=855 -> y=683 (skrin 760).',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Borang Daftar: pendek, BM penuh, kod jemputan tersembunyi');
update public.dev_roadmap_items set stage = 'completed' where title = 'Borang Daftar: pendek, BM penuh, kod jemputan tersembunyi';
