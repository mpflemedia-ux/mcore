insert into public.dev_roadmap_items (title, description, module, stage)
select 'Push platform ke telefon platform admin tanpa ikut tenant aktif',
       'push-send: notifikasi type platform.* kepada platform_admin dihantar ke SEMUA push subscription aktif miliknya (mana-mana tenant, satu push setiap peranti). Satu baris loceng sahaja. Jenis lain kekal peraturan tenant sama. Workflow deploy-push-send.yml (unit test + deploy).',
       'Notifications', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Push platform ke telefon platform admin tanpa ikut tenant aktif');
update public.dev_roadmap_items set stage = 'completed', module = 'Notifications'
 where title = 'Push platform ke telefon platform admin tanpa ikut tenant aktif';
