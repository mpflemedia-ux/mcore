-- Already run via Supabase connector on 10/12/2026; kept for traceability (idempotent).
update public.dev_roadmap_items
   set description = 'Enam template Auth, subjek BM dahulu + EN ringkas, isi BM di atas + EN di bawah garis, logo M-CORE (URL awam mpflemedia.my/email/mcore-logo.png), footer MPFLE Media. Butang teal + pautan sandaran untuk pengesahan signup, jemputan, magic link dan tukar emel; kod (bukan butang) untuk set semula kata laluan dan kod pengesahan semula. Sumber dalam supabase/templates/, dipasang melalui auth-admin-ops.yml.'
 where title = 'Template emel Auth BM + branding M-CORE';
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Kebolehhantaran emel: semakan SPF/DKIM/DMARC + logo lutsinar',
       'DNS mpflemedia.my (Hostinger): SPF include:_spf.mail.hostinger.com, DKIM hostingermail-a/b/c (CNAME ke Hostinger, a aktif), DMARC p=none, MX mx1/mx2.hostinger.com; From SMTP sejajar domain mpflemedia.my. Logo emel dijana semula RGBA lutsinar 104x97 (18.6 KB) tanpa halo, ?v=2 dalam template.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Kebolehhantaran emel: semakan SPF/DKIM/DMARC + logo lutsinar');
update public.dev_roadmap_items set stage = 'completed' where title = 'Kebolehhantaran emel: semakan SPF/DKIM/DMARC + logo lutsinar';
