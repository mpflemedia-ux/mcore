# Brief Projek: Funnel Marketing M-CORE + App Tempahan Bisnes dari Rumah

Rujukan induk untuk semua task berkaitan funnel marketing. Kemas kini bahagian **5. Status & Barisan Task** setiap kali satu task bergerak.

_Dikemas kini: 10/12/2026_

## 1. Matlamat

Tukar trafik organik (bajet iklan RM0) dari TikTok, Instagram, Facebook dan Threads kepada pelanggan berbayar, dengan WhatsApp sebagai saluran demo & closing. Owner bekerja seorang diri — semua aliran mesti ringkas, automatik, dan mudah diurus.

## 2. Dua produk, dua segmen

### A) Owner SME (kedai runcit, F&B, servis, peniaga online) → M-CORE
- Pelan Percuma RM0 selamanya (daftar sendiri melalui "Mula percuma")
- Starter RM99/bulan + setup RM300 · Business RM199 + RM500 · Pro RM349 + RM800
- Tawaran utama dalam content: "Cuba M-CORE percuma, daftar sendiri"

### B) Peniaga yang berniaga dari rumah → Pakej App Tempahan Bisnes dari Rumah
Suri rumah: kek, kuih, frozen food, lauk, katering kecil, pakaian, kecantikan, dropship.
- Setup RM599 sekali bayar + RM49/bulan, tiada kontrak, notis 30 hari
- Siap 7 hari bekerja selepas menu, gambar dan logo diterima
- Termasuk: hosting & keselamatan, sokongan WhatsApp hari bekerja, kemas kini menu kecil sehingga 4 kali sebulan
- Tidak termasuk: payment gateway, servis penghantaran, gambar produk profesional
- Bayaran setup 2 kali (RM300 + RM299) hanya ditawarkan dalam WhatsApp — **JANGAN papar di landing**
- Nama WAJIB: **"App Tempahan Bisnes dari Rumah"** (bukan "Bisnes Rumah")
- App dibina berasaskan app tempahan sedia ada (repo rujukan `selera-lemuni-cafe`) — **JANGAN guna nama, gambar atau data client itu dalam apa-apa bahan awam**

## 3. Aliran funnel

```
Content (TikTok / Instagram / Facebook / Threads)
  │
  ▼
Link bio: https://mpflemedia.my/?src=<tiktok|instagram|facebook|threads>
          https://mpflemedia.my/?for=rumah&src=<...>   (terus ke segmen B)
  │
  ▼
Landing mpflemedia.my ── pintu segmen di bawah hero
  ├─ Segmen A "Saya ada syarikat atau kedai"
  │     → #pricing → "Mula percuma" → /app/?signup=1&src=…
  │     → Daftar → register_tenant
  │     → tenant_signup_sources + 🔔 notifikasi platform.signup ke phone owner
  │     → owner follow up melalui WhatsApp
  └─ Segmen B "Saya berniaga dari rumah"
        → #home-based-business → "WhatsApp untuk demo 15 minit"
        → demo → bayar setup → app siap 7 hari

Semua butang WhatsApp → +60 12-207 3140 (PLATFORM_WHATSAPP, satu sumber)
Teks pra-isi WhatsApp + " (dari TikTok|Instagram|Facebook|Threads)" bila ?src ada
```

## 4. Sudah siap & live (jangan buat semula, jangan regresi)

- Nombor WhatsApp platform 60122073140, satu sumber (`PLATFORM_*`) — PR #1198/#1199
- `/build/` lama dibuang + redirect — PR #1200
- Landing: istilah "Bayaran diterima", hero betul, audit UI/UX, header mobile ☰ 61px, KPI satu baris — PR #1201/#1202
- Funnel signup: deep link Daftar (`?signup=1`), sumber trafik (`tenant_signup_sources`), notifikasi signup + ringkasan bila ramai, push platform ke semua peranti super admin — PR #1205/#1206
- `register_tenant` dikeraskan (uid/anon ≤15 min, plan free oleh server, had 20/10 min, kod ralat BM/EN) — PR #1207–#1209
- Had emel Auth 100/jam, 4 link bio diuji — PR #1210
- 6 template emel Auth BM + branding, logo RGBA `?v=2`, SPF/DKIM/DMARC disahkan — PR #1211–#1215
- Seksyen landing "App Tempahan Bisnes dari Rumah" + nav — PR #1216 (butang demo tersembunyi)
- Borang Daftar pendek BM-first (T1) — PR #1217
- Pintu segmen, `?for=rumah`, sumber dalam teks WhatsApp (T2) — PR dokumen ini

## 5. Status & barisan task

| # | Task | Status | Nota |
|---|------|--------|------|
| T1 | Borang Daftar app: 4 ruangan (Nama penuh, Nama bisnes, Emel, Kata laluan), buang "Sahkan kata laluan", kod jemputan di sebalik "Ada kod jemputan?", BM penuh skrin auth, butang Daftar kelihatan pada 380px | **SIAP** | PR #1217. Disahkan live 10/12/2026 pada 380px: 4 input, tiada "Sahkan kata laluan", butang Daftar dalam skrin pertama. |
| T2 | Landing: pintu segmen bawah hero, link `?for=rumah` (terus ke `#home-based-business`), sumber platform dalam teks pra-isi semua link WhatsApp | **SIAP** | `index.html`: `.seg-doors` (A → `#pricing`, B → `#home-based-business`), `?for=rumah` (hash eksplisit menang), `?src`/`utm_source` whitelist 4 platform → " (dari TikTok)" dsb., disimpan dalam `sessionStorage` tab. Diuji 380px + 1280px, light + dark. |
| T3 | App demo segmen B dengan nama syarikat contoh rekaan → aktifkan butang demo tersembunyi (`data-hbb-demo`) | **BELUM** | MENUNGGU owner pilih nama syarikat demo. Jangan mula. |
| T4 | QR yang buka link order (ciri baru app tempahan) | **BELUM** | Kemudian. |
| T5 | Akaun demo M-CORE awam auto-reset harian | **BELUM** | Ditangguh — pelan Percuma sudah menggantikan keperluan ini. (Fungsi Reset Demo manual `reseed_demo_data` sudah wujud untuk tenant demo.) |

**Owner sendiri (bukan tugas CC):** semak pelan mailbox Hostinger (had harian); semak header emel Gmail SPF/DKIM/DMARC = PASS.

### Link bio rasmi

| Platform | Segmen A (umum) | Segmen B (berniaga dari rumah) |
|---|---|---|
| TikTok | https://mpflemedia.my/?src=tiktok | https://mpflemedia.my/?for=rumah&src=tiktok |
| Instagram | https://mpflemedia.my/?src=instagram | https://mpflemedia.my/?for=rumah&src=instagram |
| Facebook | https://mpflemedia.my/?src=facebook | https://mpflemedia.my/?for=rumah&src=facebook |
| Threads | https://mpflemedia.my/?src=threads | https://mpflemedia.my/?for=rumah&src=threads |

## 6. Peraturan tetap (wajib setiap task)

- Teks kepada pelanggan guna "anda" (bukan "kau"). BM santai tapi profesional; segmen B lebih mesra, elak istilah teknikal.
- Jangan guna "kutip", "kutipan", "tagih", "hutang" — guna "bayaran diterima", "susulan pembayaran", "reminder bayaran".
- Jangan sentuh topik agama, politik, kaum. Tiada testimoni, angka atau review rekaan. Tiada janji keterlaluan. Hanya senaraikan ciri yang benar-benar wujud.
- i18n EN/BM penuh, tiada string hardcode. Ikut design system sedia ada (token, butang, dark/light). Mobile-first 320–1440px, tap ≥44px, butang satu baris.
- Kaedah kerja: audit dulu (8 perkara termasuk UI/UX & notifikasi), SATU penyelesaian, jalankan semua fasa tanpa berhenti, SQL dijalankan melalui Supabase connector (`wjqhhnjlgoigoagsnsen`) + simpan sebagai migration baru, PR + merge sendiri, kemas kini `dev_roadmap_items`, ringkasan akhir dengan semua SQL dalam satu code block.
- Data ujian: emel `signup-test+<tarikh>@mpflemedia.my`, soft delete selepas ujian. Akaun ujian M-CORE: `demo.owner@mpflemedia.my` — jangan cipta akaun ujian lain, jangan minta password dalam chat.
