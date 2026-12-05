-- System Development: payroll journal backfill (18) + send-email auth-before-config.
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Payroll journals backfilled for 18 records (Clore 09/2026, Maju 11/2026, Phion 10/2026)',
   'Server-side backfill (migration 20261206100000) mirroring _backfillHistoricalJournals → _postPayrollJournal → _postJournalEntry: same default account keys and line rules, Payroll MM/YYYY, entry date = pay date, JNL fallback ref, created_by = tenant owner, audit log per entry. Asserted 18 entries, each balanced; no payroll record left without an active journal.',
   'hr'),
  ('send-email: auth before config check',
   'send-email checks the caller (service-role or same-tenant user JWT, Phion only) before reading RESEND_API_KEY, so anon callers get 401 instead of a config message. Leave slip email shows clear EN/BM toasts on 401/403/503.',
   'Security')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed'
where title in ('Payroll journals backfilled for 18 records (Clore 09/2026, Maju 11/2026, Phion 10/2026)', 'send-email: auth before config check');
