-- System Development: App Lock PIN moved server-side (completed).
insert into public.dev_roadmap_items (title, description, module, stage)
select v.t, v.d, 'Security', 'completed' from (values
  ('PIN Kunci Aplikasi: server-side (bcrypt, lockout, Lupa PIN, reset admin)',
   'PIN disimpan di server (user_pins, bcrypt) dan tak lagi boleh dibaca client (permissions.pin_hash dibuang, 5 PIN lama dipindah & dinaik taraf ke bcrypt bila login). Lockout 5 salah → 15 min, 10 → 1 jam, papar baki cubaan. Lupa PIN: sahkan kata laluan → PIN dikosongkan + loceng/push. Owner/admin boleh Set semula PIN staf (admin tak boleh reset owner); Platform Admin hanya dalam sesi Support boleh-edit tenant itu, sebab wajib, audit + loceng/push ke pengguna & owner. Nama: PIN Kunci Aplikasi / App Lock PIN.')
) as v(t, d)
where not exists (select 1 from public.dev_roadmap_items d where d.title = v.t);
update public.dev_roadmap_items set stage = 'completed' where module = 'Security' and title = 'PIN Kunci Aplikasi: server-side (bcrypt, lockout, Lupa PIN, reset admin)';
