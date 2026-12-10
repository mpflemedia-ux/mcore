insert into public.dev_roadmap_items (title, description, module, stage)
select 'Notifikasi server sampai ke Telegram (sekali sahaja)',
       'notifications.telegram_sent_at: browser (NT.notify, pj-multi-remind) cop baris yang dihantar ke Telegram sendiri sebelum insert; push-send hantar Telegram untuk baris tanpa cop (trigger DB / RPC / job, cth signup__notify_admins, pv__notify, pin__notify) bila saluran Telegram ON, kemudian cop. Push OFF + Telegram ON = Telegram sahaja. Waktu senyap / role / tenant / platform.* tak berubah. Deno 17/17.',
       'Notifications', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Notifikasi server sampai ke Telegram (sekali sahaja)');
update public.dev_roadmap_items set stage = 'completed' where title = 'Notifikasi server sampai ke Telegram (sekali sahaja)';
