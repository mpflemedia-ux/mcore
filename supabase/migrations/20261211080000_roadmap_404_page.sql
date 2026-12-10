-- Roadmap: halaman 404 sendiri + link pendek tak sensitif huruf
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Halaman 404 sendiri + link pendek tak sensitif huruf',
       '404.html di root (fail tunggal, noindex, token landing, light/dark). Skrip awal: /TT, /Rumah, /APP, /Demo/Tempahan (apa-apa huruf besar, dengan/tanpa / hujung) -> versi huruf kecil, query + hash kekal. Laluan lain: halaman BM/EN (ikut mcore_lang / bahasa pelayar, togol BM|EN) dengan Ke laman utama (bawa ?src), WhatsApp kami (+60 12-207 3140, teks pra-isi), Saya berniaga dari rumah (/rumah/).',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Halaman 404 sendiri + link pendek tak sensitif huruf');
update public.dev_roadmap_items set stage = 'completed' where title = 'Halaman 404 sendiri + link pendek tak sensitif huruf';
