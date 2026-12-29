# RT Connect — draf emel dan tetapan Supabase Auth

**Draf sahaja. Belum digunakan.** Jangan ubah Site URL (https://mpflemedia.my/app/) dan jangan padam URL sedia ada https://mpflemedia.my/app/**.

## Sumber templat

Templat M-Core diambil daripada supabase/templates/confirmation.html dan supabase/templates/recovery.html. Laporan baca sahaja GitHub Actions (auth-config-report, run 52571726668) menunjukkan templat live mempunyai subjek, saiz bait dan jenis pautan/kod yang sama dengan fail tersebut (Confirm signup 4412 bait, Reset password 4115 bait). Laporan itu tidak mengeluarkan isi templat. Sebelum menampal, bandingkan bahagian selepas else dengan templat dalam dashboard.

## Had templat Reset password

RT Connect membuang rt_registration selepas penduduk selesai mendaftar. Oleh itu, recovery.html yang hanya menyemak .Data.rt_registration tidak akan menangkap kebanyakan penduduk RT Connect.

- Confirm signup: guna confirmation.html.
- Reset password: disyorkan recovery-recommended.html. Fail ini juga menyemak sama ada permintaan datang daripada RT Connect melalui .RedirectTo. Permintaan set semula daripada M-Core masih mendapat emel kod M-Core seperti biasa.
- M-Core menghantar **kod** set semula, manakala RT Connect hanya menerima **pautan**. Cabang RT Connect menggunakan pautan .ConfirmationURL.

## Langkah pada telefon (Android)

Jika menu dashboard tersembunyi, buka menu ⋮ dalam Chrome dan aktifkan **Desktop site**.

### A. Tambah URL pemulangan

1. Buka Chrome dan masuk ke https://supabase.com/dashboard/project/wjqhhnjlgoigoagsnsen/auth/url-configuration (Authentication → URL Configuration).
2. Pastikan **Site URL** kekal seperti asal.
3. Pada bahagian **Redirect URLs**, tekan **Add URL**.
4. Masukkan https://mpflemedia-ux.github.io/rt-connect/**
5. Tekan **Add URLs** untuk mengesahkan.
6. Pastikan senarai masih mengandungi https://mpflemedia.my/app/**.

### B. Confirm signup

1. Buka https://supabase.com/dashboard/project/wjqhhnjlgoigoagsnsen/auth/templates → **Confirm signup**. Jika ada pilihan **Source**, buka paparan HTML. Salin semua isi asal dan simpan dalam nota telefon sebagai sandaran.
2. Buka https://raw.githubusercontent.com/mpflemedia-ux/mcore/main/docs/rt-connect-auth/confirmation.html . Tekan lama pada teks, pilih **Select all**, kemudian **Copy**.
3. Kembali ke **Confirm signup** dan gantikan seluruh kandungan mesej dengan kandungan yang disalin.
4. Subjek boleh dibiarkan, atau ditukar kepada:

    {{ if .Data.rt_registration }}Sahkan emel anda untuk RT Connect{{ else }}Sahkan emel anda untuk M-CORE / Confirm your email{{ end }}

5. Tekan **Save changes**.

### C. Reset password

1. Buka https://supabase.com/dashboard/project/wjqhhnjlgoigoagsnsen/auth/templates → **Reset password**. Salin dan simpan isi asal sebagai sandaran.
2. Buka https://raw.githubusercontent.com/mpflemedia-ux/mcore/main/docs/rt-connect-auth/recovery-recommended.html (disyorkan), atau https://raw.githubusercontent.com/mpflemedia-ux/mcore/main/docs/rt-connect-auth/recovery.html (hanya menyemak rt_registration). Salin semua teks.
3. Gantikan seluruh kandungan mesej **Reset password**.
4. Subjek boleh dibiarkan, atau ditukar kepada:

    {{ if or .Data.rt_registration (eq .RedirectTo "https://mpflemedia-ux.github.io/rt-connect/") }}Set semula kata laluan RT Connect{{ else }}Kod set semula kata laluan M-CORE / Your password reset code{{ end }}

5. Tekan **Save changes**.

Jika hasil tidak seperti dijangka, tampal semula templat asal yang disimpan dan tekan **Save changes**.
