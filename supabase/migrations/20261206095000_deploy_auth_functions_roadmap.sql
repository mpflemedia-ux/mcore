-- System Development: auth edge functions (send-email, telegram-send) deployed via GitHub Actions.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Auth edge functions deployed via GitHub Actions',
   'send-email (verify_jwt on) and telegram-send (verify_jwt off, auth checked inside: service-role bearer or user JWT) from PR #1139 deployed by .github/workflows/deploy-auth-functions.yml (workflow_dispatch + push on their paths). supabase/config.toml pins the verify_jwt settings.',
   'Security')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Auth edge functions deployed via GitHub Actions';
