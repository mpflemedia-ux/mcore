-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Login language: saved choice first, EN/BM toggle, translated tagline',
   'Language = device choice (nexerp_lang) then profile language, BM only when nothing is saved; switching language now saves the choice; signup only sets BM when the profile has no language; EN/BM chips on the login card; tagline follows the language.'),
  ('Login card follows light/dark theme',
   'Login card, tabs, links, eye toggle and messages use theme tokens instead of a fixed dark card.'),
  ('Public pages: human EN/BM error states + mobile margins',
   'public-err.js on all public link pages: error cards get a 16px mobile margin, plain EN/BM copy instead of technical messages, and an EN/BM toggle.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Login language: saved choice first, EN/BM toggle, translated tagline', 'Login card follows light/dark theme', 'Public pages: human EN/BM error states + mobile margins');
