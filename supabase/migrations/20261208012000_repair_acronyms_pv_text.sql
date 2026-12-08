-- Data repair 3/3: restore acronyms KWSP, PERKESO, SOCSO, EIS, LHDN, PCB, SST, EPF as whole words (any casing → upper)
-- in PVD titles and PV / PVD line descriptions, active rows only. Payee names are never touched. Counts only.
do $$
declare re text := '\m(kwsp|perkeso|socso|eis|lhdn|pcb|sst|epf)\M'; n1 int; n2 int; n3 int; u1 int; u2 int; u3 int; l int;
begin
  create or replace function pg_temp.acr(s text) returns text language plpgsql immutable as $f$
  declare o text := s; w text;
  begin
    foreach w in array array['KWSP','PERKESO','SOCSO','EIS','LHDN','PCB','SST','EPF'] loop
      o := regexp_replace(o, '\m' || w || '\M', w, 'gi');
    end loop;
    return o;
  end $f$;
  select count(*) into n1 from public.payment_voucher_batches where deleted_at is null and title ~* re and title <> pg_temp.acr(title);
  select count(*) into n2 from public.payment_vouchers where deleted_at is null and description ~* re and description <> pg_temp.acr(description);
  select count(*) into n3 from public.payment_voucher_batch_lines where deleted_at is null and description ~* re and description <> pg_temp.acr(description);
  update public.payment_voucher_batches set title = pg_temp.acr(title) where deleted_at is null and title ~* re and title <> pg_temp.acr(title);
  get diagnostics u1 = row_count;
  update public.payment_vouchers set description = pg_temp.acr(description) where deleted_at is null and description ~* re and description <> pg_temp.acr(description);
  get diagnostics u2 = row_count;
  update public.payment_voucher_batch_lines set description = pg_temp.acr(description) where deleted_at is null and description ~* re and description <> pg_temp.acr(description);
  get diagnostics u3 = row_count;
  if u1 <> n1 or u2 <> n2 or u3 <> n3 then raise exception 'ASSERT 1 counts'; end if;
  select (select count(*) from public.payment_voucher_batches where deleted_at is null and title <> pg_temp.acr(title))
       + (select count(*) from public.payment_vouchers where deleted_at is null and description <> pg_temp.acr(description))
       + (select count(*) from public.payment_voucher_batch_lines where deleted_at is null and description <> pg_temp.acr(description)) into l;
  if l <> 0 then raise exception 'ASSERT 2 left %', l; end if;
  raise notice 'acronyms: PVD titles %, PV descriptions %, PVD line descriptions %', u1, u2, u3;
end $$;
