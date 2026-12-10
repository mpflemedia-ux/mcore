-- Roadmap: segment doors in the first mobile screen + blueprint.html no longer public
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Landing: pintu segmen dalam skrin pertama mobile + halang blueprint.html',
       'Pintu segmen dipindah ke dalam grid hero. <=720px: hero + CTA -> pintu (padat: tajuk + anak panah, ayat penerangan disembunyikan) -> kad pratonton; >720px susunan kekal (baris penuh bawah hero). 380x800 BM: tajuk pintu bawah y=1231/1404 -> y=558/620 (dalam skrin pertama); 360/414 x BM/EN x light/dark disahkan. blueprint.html (placeholder 582 bait yang redirect ke diri sendiri, tiada link awam) dipadam -> 404.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Landing: pintu segmen dalam skrin pertama mobile + halang blueprint.html');
update public.dev_roadmap_items set stage = 'completed' where title = 'Landing: pintu segmen dalam skrin pertama mobile + halang blueprint.html';
