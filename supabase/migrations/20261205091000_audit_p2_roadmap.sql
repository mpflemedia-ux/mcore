-- Audit Phase 2 — edge function auth (send-email, telegram-send). No schema change. System Development row only.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('send-email / telegram-send: require caller auth',
   'send-email: caller JWT must belong to the Phion tenant (or service role); anon key refused (401). telegram-send: service role unchanged; app users need a JWT, raw chat_id refused, tenant must match caller (platform_admin or platform-admin target excepted). App Telegram owner alerts use subject lookup.',
   'security')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'send-email / telegram-send: require caller auth';
