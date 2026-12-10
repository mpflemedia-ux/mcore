#!/usr/bin/env python3
"""Builds the Supabase Auth email templates (BM first, short EN below) + subjects.json.
Run: python3 supabase/templates/build.py  ->  supabase/templates/<name>.html, subjects.json
Applied to the project by .github/workflows/auth-admin-ops.yml (action apply-email-templates).
Email-safe: table layout, inline CSS, one image (logo, public URL), bulletproof button."""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
LOGO = 'https://mpflemedia.my/email/mcore-logo.png?v=2'
NAVY, TEAL, TEAL_DARK, TEAL_LIGHT = '#0F172A', '#0E7490', '#0C6178', '#E6FAFD'
TEXT, TEXT2, TEXT3, BORDER, BG = '#0F172A', '#475569', '#94A3B8', '#D0D5DB', '#F0F2F4'
FONT = "Arial, Helvetica, sans-serif"

def button(url, bm, en):
    return f'''<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:8px auto 4px auto;">
<tr><td align="center" bgcolor="{TEAL}" style="border-radius:8px;">
<a href="{url}" target="_blank" style="display:inline-block;padding:14px 28px;font-family:{FONT};font-size:16px;font-weight:bold;line-height:20px;color:#ffffff;text-decoration:none;border-radius:8px;white-space:nowrap;">{bm}</a>
</td></tr></table>
<p style="margin:12px 0 0 0;font-family:{FONT};font-size:12px;line-height:18px;color:{TEXT2};text-align:center;">Butang tak berfungsi? Salin pautan ini ke pelayar anda:<br>
<a href="{url}" target="_blank" style="color:{TEAL};word-break:break-all;">{url}</a></p>'''

def code_box(token):
    return f'''<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:8px auto;">
<tr><td align="center" bgcolor="{TEAL_LIGHT}" style="border:1px solid {TEAL};border-radius:8px;padding:12px 24px;font-family:'Courier New',Courier,monospace;font-size:28px;font-weight:bold;letter-spacing:6px;color:{TEAL_DARK};white-space:nowrap;">{token}</td></tr></table>'''

def page(title_bm, intro_bm, action_html, notes_bm, title_en, body_en):
    p = lambda t, c=TEXT, s=15: f'<p style="margin:0 0 14px 0;font-family:{FONT};font-size:{s}px;line-height:22px;color:{c};">{t}</p>'
    notes = ''.join(p(n, TEXT2, 13) for n in notes_bm)
    return f'''<!DOCTYPE html>
<html lang="ms"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light"><meta name="supported-color-schemes" content="light"><title>M-CORE</title></head>
<body style="margin:0;padding:0;background:{BG};">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="{BG}" style="background:{BG};">
<tr><td align="center" style="padding:24px 12px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:560px;background:#ffffff;border:1px solid {BORDER};border-radius:12px;">
<tr><td align="center" bgcolor="{NAVY}" style="background:{NAVY};border-radius:12px 12px 0 0;padding:22px 16px 18px 16px;">
<img src="{LOGO}" width="64" height="60" alt="M-CORE" style="display:block;border:0;outline:none;width:64px;height:60px;margin:0 auto 8px auto;">
<div style="font-family:{FONT};font-size:18px;font-weight:bold;letter-spacing:2px;color:#22D3EE;">M-CORE</div>
<div style="font-family:{FONT};font-size:12px;color:{TEXT3};margin-top:2px;">ERP Yang Faham Bisnes Anda</div>
</td></tr>
<tr><td style="padding:28px 28px 8px 28px;">
<h1 style="margin:0 0 14px 0;font-family:{FONT};font-size:22px;line-height:28px;color:{TEXT};">{title_bm}</h1>
{p(intro_bm)}
{action_html}
<div style="height:18px;line-height:18px;">&nbsp;</div>
{notes}
</td></tr>
<tr><td style="padding:0 28px;"><div style="border-top:1px solid {BORDER};height:1px;line-height:1px;">&nbsp;</div></td></tr>
<tr><td style="padding:16px 28px 22px 28px;">
<p style="margin:0 0 6px 0;font-family:{FONT};font-size:14px;font-weight:bold;line-height:20px;color:{TEXT};">{title_en}</p>
<p style="margin:0;font-family:{FONT};font-size:13px;line-height:20px;color:{TEXT2};">{body_en}</p>
</td></tr>
</table>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:560px;">
<tr><td align="center" style="padding:16px 12px 0 12px;font-family:{FONT};font-size:12px;line-height:18px;color:{TEXT2};">
MPFLE Media · <a href="mailto:hello@mpflemedia.my" style="color:{TEAL};text-decoration:none;">hello@mpflemedia.my</a><br>
<a href="https://mpflemedia.my" target="_blank" style="color:{TEAL};text-decoration:none;">https://mpflemedia.my</a> · WhatsApp <a href="https://wa.me/60122073140" target="_blank" style="color:{TEAL};text-decoration:none;">+60 12-207 3140</a>
</td></tr></table>
</td></tr></table>
</body></html>
'''

U = '{{ .ConfirmationURL }}'
IGNORE_BM = 'Jika bukan anda yang membuat permintaan ini, abaikan emel ini. Tiada apa-apa akan berubah pada akaun anda.'
EXP_BM = 'Pautan ini luput dalam {exp}.'

def build(exp_bm='1 jam', exp_en='1 hour'):
    T = {
      'confirmation': (
        'Sahkan emel anda untuk M-CORE / Confirm your email',
        page('Sahkan emel anda',
             'Terima kasih kerana mendaftar M-CORE. Klik butang di bawah untuk mengesahkan emel anda dan mula guna akaun anda.',
             button(U, 'Sahkan emel', 'Confirm email'),
             ['Anda terima emel ini kerana alamat ini digunakan untuk mendaftar di M-CORE.', EXP_BM.format(exp=exp_bm), IGNORE_BM],
             'Confirm your email',
             f'Thanks for signing up to M-CORE. Use the button above (“Sahkan emel”) to confirm your email. The link expires in {exp_en}. If you did not sign up, ignore this email.')),
      'invite': (
        'Jemputan ke M-CORE / You are invited to M-CORE',
        page('Anda dijemput ke M-CORE',
             'Anda telah dijemput untuk menyertai M-CORE. Klik butang di bawah untuk terima jemputan dan tetapkan akaun anda.',
             button(U, 'Terima jemputan', 'Accept invite'),
             ['Anda terima emel ini kerana seseorang menjemput alamat ini ke M-CORE.', EXP_BM.format(exp=exp_bm), 'Jika anda tidak menjangka jemputan ini, abaikan emel ini.'],
             'You are invited to M-CORE',
             f'Use the button above (“Terima jemputan”) to accept the invite and set up your account. The link expires in {exp_en}. If you were not expecting this, ignore this email.')),
      'magic_link': (
        'Pautan log masuk M-CORE / Your M-CORE sign-in link',
        page('Log masuk ke M-CORE',
             'Klik butang di bawah untuk log masuk ke akaun M-CORE anda. Pautan ini hanya boleh digunakan sekali.',
             button(U, 'Log masuk', 'Sign in'),
             ['Anda terima emel ini kerana pautan log masuk diminta untuk alamat ini.', EXP_BM.format(exp=exp_bm), IGNORE_BM],
             'Sign in to M-CORE',
             f'Use the button above (“Log masuk”) to sign in. The link works once and expires in {exp_en}. If you did not request it, ignore this email.')),
      'recovery': (
        'Kod set semula kata laluan M-CORE / Your password reset code',
        page('Set semula kata laluan',
             'Kami terima permintaan untuk set semula kata laluan akaun M-CORE anda. Masukkan kod di bawah pada skrin set semula kata laluan dalam M-CORE, kemudian pilih kata laluan baru.',
             code_box('{{ .Token }}'),
             ['Anda terima emel ini kerana permintaan set semula kata laluan dibuat untuk alamat ini.', 'Kod ini luput dalam ' + exp_bm + '. Jangan kongsi kod ini dengan sesiapa.', 'Jika bukan anda yang meminta, abaikan emel ini. Kata laluan anda kekal sama.'],
             'Reset your password',
             f'Enter the code above on the M-CORE password reset screen, then choose a new password. The code expires in {exp_en}. Never share it. If you did not ask for this, ignore this email; your password stays the same.')),
      'email_change': (
        'Sahkan emel baru anda / Confirm your new email',
        page('Sahkan emel baru anda',
             'Anda meminta untuk menukar emel akaun M-CORE daripada <strong>{{ .Email }}</strong> kepada <strong>{{ .NewEmail }}</strong>. Klik butang di bawah untuk sahkan pertukaran ini.',
             button(U, 'Sahkan emel baru', 'Confirm new email'),
             ['Anda terima emel ini kerana pertukaran emel diminta untuk akaun M-CORE anda.', EXP_BM.format(exp=exp_bm), 'Jika bukan anda yang meminta, abaikan emel ini dan tukar kata laluan anda.'],
             'Confirm your new email',
             f'Use the button above (“Sahkan emel baru”) to confirm changing your email from {{{{ .Email }}}} to {{{{ .NewEmail }}}}. The link expires in {exp_en}. If this was not you, ignore this email and change your password.')),
      'reauthentication': (
        'Kod pengesahan M-CORE / Your verification code',
        page('Kod pengesahan anda',
             'Masukkan kod di bawah dalam M-CORE untuk sahkan tindakan anda.',
             code_box('{{ .Token }}'),
             ['Anda terima emel ini kerana tindakan dalam akaun M-CORE anda memerlukan pengesahan.', 'Kod ini luput dalam ' + exp_bm + '. Jangan kongsi kod ini dengan sesiapa.', IGNORE_BM],
             'Your verification code',
             f'Enter the code above in M-CORE to confirm your action. It expires in {exp_en}. Never share this code. If this was not you, ignore this email.')),
    }
    subjects = {}
    for k, (subj, html) in T.items():
        with open(os.path.join(HERE, k + '.html'), 'w', encoding='utf-8') as f: f.write(html)
        subjects[k] = subj
    with open(os.path.join(HERE, 'subjects.json'), 'w', encoding='utf-8') as f:
        json.dump(subjects, f, ensure_ascii=False, indent=2); f.write('\n')

if __name__ == '__main__':
    build()
