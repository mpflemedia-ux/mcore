-- Roadmap: Delivery Order PV-style signature links. Run after 20261228052000_do_sign_pv.sql.
insert into public.dev_roadmap_items (title, description, module, stage, completed_at)
select 'Delivery Order: PV-style WhatsApp signature links',
       'Separate 30-day single-use links for Delivered by and Received by, typed name, drawn signature, optional photo/PDF, signatures on print and PDF.',
       'logistics', 'completed', now()
where not exists (select 1 from public.dev_roadmap_items where title = 'Delivery Order: PV-style WhatsApp signature links');
update public.dev_roadmap_items set stage = 'completed', completed_at = coalesce(completed_at, now())
where title = 'Delivery Order: PV-style WhatsApp signature links';
