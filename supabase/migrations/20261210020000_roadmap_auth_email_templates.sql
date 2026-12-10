insert into public.dev_roadmap_items (title, description, module, stage)
select 'Template emel Auth BM + branding M-CORE',
       'Enam template Auth (pengesahan signup, jemputan, magic link, set semula kata laluan, tukar emel, kod pengesahan semula): subjek BM dahulu + EN ringkas, isi BM di atas + EN di bawah garis, logo M-CORE (URL awam mpflemedia.my/email/mcore-logo.png), butang teal + pautan sandaran, footer MPFLE Media. Sumber dalam supabase/templates/, dipasang melalui auth-admin-ops.yml.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Template emel Auth BM + branding M-CORE');
update public.dev_roadmap_items set stage = 'completed' where title = 'Template emel Auth BM + branding M-CORE';
