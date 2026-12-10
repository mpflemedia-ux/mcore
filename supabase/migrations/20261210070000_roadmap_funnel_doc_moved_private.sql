-- Roadmap: funnel plan doc moved out of the public repo; /docs/ etc. no longer served by Pages
update public.dev_roadmap_items
set description = 'Dokumen induk plan funnel marketing dipindahkan ke lokasi private (bukan repo). Fail docs/marketing-funnel-plan.md dipadam dari repo public; Pages tidak lagi menghidang docs/, supabase/, scripts/, tools/, .claude/ dan nota dalaman (_config.yml exclude). Rujukan plan diberi terus oleh owner dalam prompt.',
    stage = 'completed'
where title = 'Dokumen induk: plan funnel marketing';
