insert into public.dev_roadmap_items (title, description, module, stage)
select 'Persediaan funnel kempen: had emel + link bio',
       'Had emel Auth Supabase 30 -> 100 sejam (bawah had harian mailbox Hostinger Mail); 2 akaun auth ujian signup di-soft-delete (Admin API) + profil; 4 link bio (?src=tiktok/instagram/facebook/threads) diuji hingga /app/?signup=1 dan WhatsApp.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Persediaan funnel kempen: had emel + link bio');
update public.dev_roadmap_items set stage = 'completed' where title = 'Persediaan funnel kempen: had emel + link bio';
