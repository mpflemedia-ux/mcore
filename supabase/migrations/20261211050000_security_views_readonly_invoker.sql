-- Keselamatan: 4 view SECURITY DEFINER (advisor security_definer_view) + leaked password protection (roadmap).
-- Idempotent. Tiada definisi view berubah; hanya reloptions + GRANT/REVOKE.
--
-- employees_secure & sd_platform_admins: view mudah (auto-updatable) milik postgres (BYPASSRLS) dan
-- authenticated ada INSERT/UPDATE/DELETE -> tulis melalui view memintas RLS table asas
-- (disahkan dengan ujian rollback: staff biasa boleh DELETE employees tenant sendiri dan UPDATE/DELETE
-- baris user_profiles platform admin). App hanya BACA view ini (emp-secure.js GET/HEAD, sd-pa.js select).
-- -> Kekal definer (perlu: employees_secure = masking lajur yang authenticated tiada akses table;
--    sd_platform_admins = cari platform admin merentas tenant untuk loceng SD), jadikan BACA SAHAJA.
-- bkpay_pub: kekal definer (akses anon bertoken header x-bkpay; anon tiada RLS pada invoices/bookings/
--    payment_claims). Tidak boleh dikemas kini; lajur dipakai halaman bayaran awam. Hanya SELECT.
-- dev_roadmap_stats: kiraan dev_roadmap_items (RLS platform_admin sahaja). Pengguna tunggal = kad
--    System Development (platform admin). security_invoker -> keputusan sama untuk platform admin;
--    anon/bukan admin dapat 0. Revoke anon.

do $$
declare v text;
begin
  foreach v in array array['employees_secure','sd_platform_admins','bkpay_pub','dev_roadmap_stats'] loop
    if to_regclass('public.'||v) is not null then
      execute format('revoke insert, update, delete, truncate, trigger, references on public.%I from public, anon, authenticated', v);
    end if;
  end loop;
  if to_regclass('public.employees_secure') is not null then
    revoke all on public.employees_secure from public, anon;
    grant select on public.employees_secure to authenticated, service_role;
  end if;
  if to_regclass('public.sd_platform_admins') is not null then
    revoke all on public.sd_platform_admins from public, anon;
    grant select on public.sd_platform_admins to authenticated, service_role;
  end if;
  if to_regclass('public.bkpay_pub') is not null then
    grant select on public.bkpay_pub to anon, authenticated, service_role;
  end if;
  if to_regclass('public.dev_roadmap_stats') is not null then
    alter view public.dev_roadmap_stats set (security_invoker = true);
    revoke all on public.dev_roadmap_stats from public, anon;
    grant select on public.dev_roadmap_stats to authenticated, service_role;
  end if;
end $$;

-- Roadmap (leaked password protection TERSEKAT: Supabase HTTP 402, hanya pelan Pro ke atas -> in_progress)
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Keselamatan: leaked password protection + view SECURITY DEFINER',
       'SIAP: view employees_secure & sd_platform_admins kekal definer tetapi BACA SAHAJA (revoke INSERT/UPDATE/DELETE: tulis melalui view memintas RLS); bkpay_pub kekal definer (akses awam bertoken), SELECT sahaja; dev_roadmap_stats -> security_invoker, anon revoke. Mesej BM/EN "kata laluan bocor" dalam daftar/set semula/tukar kata laluan; action workflow auth-admin-ops enable-leaked-password-protection. TERSEKAT: Supabase pulang HTTP 402 - leaked password protection (HaveIBeenPwned) hanya untuk pelan Pro ke atas. Jalankan semula action selepas naik taraf pelan. pg_net dalam public: lapor sahaja.',
       'security', 'in_progress'
where not exists (select 1 from public.dev_roadmap_items where title = 'Keselamatan: leaked password protection + view SECURITY DEFINER');

-- Screenshot POS landing (cubaan kedua berjaya)
update public.dev_roadmap_items set stage = 'completed',
  description = 'img/landing/pos.webp (27 KB) + pos.jpg (50 KB), 560x919, BM light: troli 3 barang fizikal RM 320.00, tiada lencana stok pada servis. Cubaan kedua: tunggu grid dimuat (9.8 s). Hash password demo dipulihkan dan disahkan sama.'
 where title = 'Landing: screenshot POS diambil semula';
