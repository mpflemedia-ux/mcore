-- Audit Phase 8 — cleanup. No schema change. System Development rows only.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Telegram link code: crypto random',
   '_tgCreateLinkCode uses crypto.randomUUID (24 hex chars) instead of Math.random.',
   'security'),
  ('Login page: dark background + 380px padding',
   'With no saved theme the app follows the device dark/light setting, so the login grid matches the dark card. On screens up to 420px the login page gets 16px side padding and the card 28px/20px.',
   'ui'),
  ('HANDOFF.md moved to mcore',
   'HANDOFF.md points to github.com/mpflemedia-ux/mcore and mpflemedia.my/app; architecture + SQL workflow updated; EPF ringgit rounding (L6) noted, no calculation change.',
   'docs')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed'
where title in ('Telegram link code: crypto random', 'Login page: dark background + 380px padding', 'HANDOFF.md moved to mcore');
