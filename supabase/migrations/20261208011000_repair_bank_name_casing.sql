-- Data repair 2/3: standard bank-name casing by exact whole-value match (lower(trim)), active rows only.
-- Tables: employees, suppliers, payment_vouchers, payment_voucher_batch_lines. Values that are not an exact
-- match (with account numbers, branch text, other banks) are never touched. Counts only; asserts in-transaction.
do $$
declare t text; n_pre int; n_upd int; n_left int;
begin
  create temp table _bank(k text primary key, v text not null) on commit drop;
  insert into _bank values ('cimb','CIMB'),('rhb','RHB'),('ambank','AmBank'),('hsbc','HSBC'),('ocbc','OCBC'),('uob','UOB'),
    ('bsn','BSN'),('mbsb','MBSB'),('kfh','KFH'),('maybank','Maybank'),('public bank','Public Bank'),('bank islam','Bank Islam'),
    ('bank rakyat','Bank Rakyat'),('hong leong bank','Hong Leong Bank'),('affin bank','Affin Bank'),('alliance bank','Alliance Bank'),
    ('agrobank','Agrobank');
  foreach t in array array['employees','suppliers','payment_vouchers','payment_voucher_batch_lines'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    execute format('select count(*) from public.%I x join _bank b on lower(trim(x.bank_name)) = b.k where x.deleted_at is null and x.bank_name <> b.v', t) into n_pre;
    execute format('update public.%I x set bank_name = b.v from _bank b where lower(trim(x.bank_name)) = b.k and x.deleted_at is null and x.bank_name <> b.v', t);
    get diagnostics n_upd = row_count;
    execute format('select count(*) from public.%I x join _bank b on lower(trim(x.bank_name)) = b.k where x.deleted_at is null and x.bank_name <> b.v', t) into n_left;
    if n_upd <> n_pre or n_left <> 0 then raise exception 'ASSERT % fixed % of %, left %', t, n_upd, n_pre, n_left; end if;
    raise notice 'bank casing %: fixed %', t, n_upd;
  end loop;
end $$;
