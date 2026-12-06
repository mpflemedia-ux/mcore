-- System Development: UI audit roadmap items (module UI).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'UI', 'completed' from (values
  ('Human EN/BM error messages instead of raw ''Error: ...''',
   '_errMsg(err) maps Supabase/network errors (duplicate, linked record, permission/RLS, session expired, not set up, timeout, offline) to plain EN/BM text; 107 raw ''Error: ''+message toasts converted; 24 hardcoded English toasts made bilingual.'),
  ('Themed confirm/prompt dialogs (EN/BM, keyboard, destructive styling)',
   '_confirmSheet/_promptSheet/_alertSheet replace native confirm/prompt/alert: same answers (true/false, text/null), Esc cancels, Enter confirms, focus trapped, Cancel focused for destructive actions, red action button, bottom sheet on mobile. All index.html sites (Sales, Purchasing, Accounting, HR, POS, Admin) plus patch modules where safe.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title in ('Human EN/BM error messages instead of raw ''Error: ...''', 'Themed confirm/prompt dialogs (EN/BM, keyboard, destructive styling)');
