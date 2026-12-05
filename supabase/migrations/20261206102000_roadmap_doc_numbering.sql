-- System Development: document numbering collision-safe.
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Document numbering: collision-safe fallback, dead next_ref_no call removed',
       'The always-failing rpc next_ref_no call (wrong parameter name) is removed from 20 save paths; numbering stays PREFIX-0001 (max+1 per tenant, newest 1000 rows). Inserts retry on a unique-number clash (23505) up to 3 times with a fresh number, then show an EN/BM toast. POS checkout saves one round trip; receipt and stock notes now show the POS number instead of the record id. Credit notes keep their CN-<8 digit> format.',
       'core', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Document numbering: collision-safe fallback, dead next_ref_no call removed');
update public.dev_roadmap_items set stage = 'completed' where title = 'Document numbering: collision-safe fallback, dead next_ref_no call removed';
