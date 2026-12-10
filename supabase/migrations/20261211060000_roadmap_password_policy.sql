-- Roadmap: polisi kata laluan Auth dikukuhkan (ganti sementara leaked password protection yang perlukan pelan Pro).
-- Tetapan Auth sendiri diubah melalui workflow auth-admin-ops (action set-password-policy), bukan SQL.
insert into public.dev_roadmap_items (title, description, module, stage)
select 'Keselamatan: polisi kata laluan 8 aksara + huruf & nombor',
       'Auth: password_min_length 6 -> 8, password_required_characters -> huruf + nombor (workflow auth-admin-ops set-password-policy; setting lain disahkan tak berubah). App: _pwPolicyOk/_pwPolicyMsg/_pwPolicyHint + ralat di bawah ruangan di Daftar (termasuk jemputan staf), set semula (kod OTP & link), Settings tukar kata laluan; placeholder BM/EN; ralat server weak_password dipetakan ke mesej sama. Pengguna sedia ada tidak terjejas (polisi hanya semasa daftar/tukar kata laluan).',
       'security', 'completed'
where not exists (select 1 from public.dev_roadmap_items where title = 'Keselamatan: polisi kata laluan 8 aksara + huruf & nombor');
update public.dev_roadmap_items set stage = 'completed' where title = 'Keselamatan: polisi kata laluan 8 aksara + huruf & nombor';

update public.dev_roadmap_items
   set description = description || ' Ganti sementara: polisi kata laluan dikukuhkan (8 aksara + huruf & nombor).'
 where title = 'Keselamatan: leaked password protection + view SECURITY DEFINER'
   and position('Ganti sementara: polisi kata laluan dikukuhkan' in description) = 0;
