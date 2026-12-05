-- Audit Phase 6 — journal atomicity (client-side). No schema change. System Development row only.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Journal save: no header without lines',
   '_postJournalEntry: if journal_lines fail after the header insert, the header is soft-deleted (deleted_at) and a bilingual toast shows. Manual journal (_jnlSave): new entry → header soft-deleted; edit → previous lines restored. Line deletes filtered by tenant_id.',
   'accounting')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where title = 'Journal save: no header without lines';
