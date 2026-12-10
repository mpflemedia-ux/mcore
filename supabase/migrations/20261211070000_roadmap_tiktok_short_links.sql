-- Roadmap: link pendek TikTok /tt dan /rumah (halaman redirect statik, tiada perubahan DB lain)
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Link pendek TikTok: /tt dan /rumah',
       'Halaman redirect ringan (meta refresh + location.replace, noindex): mpflemedia.my/tt -> /?src=tiktok; mpflemedia.my/rumah -> /?for=rumah&src=tiktok. /tt dan /tt/ disokong (Pages 301 ke /tt/), query/hash tambahan dikekalkan. Logik landing tak berubah: WhatsApp "(dari TikTok)", Daftar /app/?signup=1&src=tiktok, Cuba demo ?src=tiktok.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Link pendek TikTok: /tt dan /rumah');
update public.dev_roadmap_items set stage = 'completed' where title = 'Link pendek TikTok: /tt dan /rumah';
