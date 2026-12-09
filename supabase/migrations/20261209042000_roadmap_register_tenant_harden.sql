insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, v.m, 'completed' from (values
  ('Keselamatan register_tenant: semakan pengguna, plan oleh server, had kadar',
   'register_tenant (signature sama): sesi mesti = p_user_id; anon hanya untuk user auth baru (<=15 min, belum log masuk); ALREADY_REGISTERED; plan free ditetapkan server untuk API; nama 2-120, kod A-Z0-9 + cuba semula; had 20 tenant / 10 min (RATE_LIMIT + satu amaran platform / 10 min). Klien Daftar + Onboarding papar mesej BM/EN ikut kod.',
   'Security'),
  ('Notifikasi signup: ringkasan bila >5 dalam 10 minit',
   'signup__notify_admins: signup ke-6 dan seterusnya dalam 10 minit masuk loceng sahaja (tiada push) + satu ringkasan platform.signup_digest setiap 10 minit (kiraan dikemas kini). Amaran platform.signup_rate_limit bila had pendaftaran dicapai.',
   'Notifications')
) as v(t, d, m)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed'
 where title in ('Keselamatan register_tenant: semakan pengguna, plan oleh server, had kadar',
                 'Notifikasi signup: ringkasan bila >5 dalam 10 minit');
