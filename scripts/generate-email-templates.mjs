#!/usr/bin/env node
// Génère les modèles d'e-mails Supabase Auth de MON MOOD. à partir d'une mise en page unique.
//   node scripts/generate-email-templates.mjs          → écrit supabase/templates/*.html et docs/email/apercu.html
//   node scripts/generate-email-templates.mjs --check  → échoue si les fichiers commités ne sont pas à jour
//
// Contraintes e-mail : tableaux, styles en ligne, largeur 600 px, polices de repli, pas de JavaScript.
// Couleurs du Design System Thème B ; texte #111827 sur l'orange (D2) ; tuile blanche sur #F9FAFB (UI-01).
// Le logo est le fichier officiel non retouché, servi depuis le dépôt public (jsDelivr).
import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const LOGO_URL = 'https://cdn.jsdelivr.net/gh/kouratoussaint/monmood@main/docs/brand/logo-email.png'

const c = {
  bg: '#F9FAFB',
  tile: '#FFFFFF',
  ink: '#111827',
  muted: '#4B5563',
  border: '#E5E7EB',
  primary: '#FF7A00',
  primarySoft: '#FFE7D1',
  success: '#10B981',
  warning: '#F59E0B',
}
const fontHead = "Poppins, 'Segoe UI', Roboto, Arial, sans-serif"
const fontBody = "Inter, 'Segoe UI', Roboto, Arial, sans-serif"

const p = (html) =>
  `<p style="margin:0 0 16px;font-family:${fontBody};font-size:15px;line-height:24px;color:${c.muted};">${html}</p>`

const button = (label, href = '{{ .ConfirmationURL }}') => `
<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:8px auto 24px;">
  <tr>
    <td align="center" bgcolor="${c.primary}" style="border-radius:12px;">
      <a href="${href}" target="_blank" style="display:inline-block;padding:15px 32px;font-family:${fontHead};font-size:16px;font-weight:600;line-height:20px;color:${c.ink};text-decoration:none;border-radius:12px;">${label}</a>
    </td>
  </tr>
</table>`

const code = (value = '{{ .Token }}') => `
<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:8px auto 24px;">
  <tr>
    <td align="center" style="background:${c.bg};border:1px solid ${c.border};border-radius:12px;padding:16px 28px;font-family:'Courier New',Courier,monospace;font-size:32px;font-weight:700;letter-spacing:8px;color:${c.ink};">${value}</td>
  </tr>
</table>`

const fallbackLink = (href = '{{ .ConfirmationURL }}') => `
<p style="margin:0 0 8px;font-family:${fontBody};font-size:13px;line-height:20px;color:${c.muted};">Le bouton ne fonctionne pas ? Copiez ce lien dans votre navigateur :</p>
<p style="margin:0 0 24px;font-family:${fontBody};font-size:13px;line-height:20px;word-break:break-all;"><a href="${href}" target="_blank" style="color:${c.ink};text-decoration:underline;">${href}</a></p>`

/** Encadré d'information (tuile claire avec bande de couleur). */
const note = (html, color = c.primary) => `
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:0 0 8px;">
  <tr>
    <td width="4" bgcolor="${color}" style="width:4px;border-radius:4px 0 0 4px;font-size:0;line-height:0;">&nbsp;</td>
    <td style="background:${c.bg};border-radius:0 8px 8px 0;padding:14px 16px;font-family:${fontBody};font-size:13px;line-height:20px;color:${c.muted};">${html}</td>
  </tr>
</table>`

/** Pastille ronde avec un symbole, au-dessus du titre. */
const badge = (symbol, color, bg) => `
<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:0 auto 16px;">
  <tr>
    <td align="center" width="48" height="48" style="width:48px;height:48px;border-radius:24px;background:${bg};font-family:Arial,sans-serif;font-size:22px;line-height:48px;color:${color};">${symbol}</td>
  </tr>
</table>`

function layout({ preheader, badgeHtml = '', title, body }) {
  return `<!DOCTYPE html>
<html lang="fr" xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="x-apple-disable-message-reformatting">
<meta name="color-scheme" content="light">
<meta name="supported-color-schemes" content="light">
<title>MON MOOD.</title>
<style>
  @media (max-width: 620px) {
    .mm-container { width: 100% !important; }
    .mm-card { padding: 28px 20px !important; }
  }
  a { color: ${c.ink}; }
</style>
</head>
<body style="margin:0;padding:0;background:${c.bg};-webkit-text-size-adjust:100%;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:${c.bg};">${preheader}&#8202;&#847;&#8202;&#847;&#8202;&#847;&#8202;&#847;&#8202;&#847;</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="${c.bg}" style="background:${c.bg};">
  <tr>
    <td align="center" style="padding:32px 12px;">
      <table role="presentation" class="mm-container" width="600" cellpadding="0" cellspacing="0" border="0" style="width:600px;max-width:600px;">
        <tr>
          <td class="mm-card" bgcolor="${c.tile}" style="background:${c.tile};border-radius:16px;padding:28px 36px 40px;border-top:4px solid ${c.primary};box-shadow:0 1px 3px rgba(17,24,39,0.08);">
            <!-- Logo officiel (fond transparent), redimensionné pour l'e-mail : docs/brand/logo-email.png. -->
            <img src="${LOGO_URL}" width="156" alt="MON MOOD." style="display:block;margin:0 auto 20px;width:156px;max-width:156px;height:auto;border:0;outline:none;font-family:${fontHead};font-size:22px;font-weight:700;color:${c.ink};text-align:center;">
            <div style="height:1px;line-height:1px;font-size:0;background:${c.border};margin:0 0 28px;">&nbsp;</div>
            ${badgeHtml}
            <h1 style="margin:0 0 16px;font-family:${fontHead};font-size:22px;line-height:30px;font-weight:700;color:${c.ink};text-align:center;">${title}</h1>
            ${body}
          </td>
        </tr>
        <tr>
          <td align="center" style="padding:24px 16px 0;font-family:${fontBody};font-size:12px;line-height:18px;color:${c.muted};">
            <p style="margin:0 0 6px;font-family:${fontHead};font-size:13px;font-weight:600;color:${c.ink};">Crée ton style. Affiche ton mood.</p>
            <p style="margin:0 0 6px;">Vous recevez cet e-mail car l'adresse {{ .Email }} est liée à un compte MON MOOD.</p>
            <p style="margin:0;">Cet e-mail est envoyé automatiquement, merci de ne pas y répondre.</p>
          </td>
        </tr>
      </table>
    </td>
  </tr>
</table>
</body>
</html>
`
}

const ignore = note(
  "Vous n'êtes pas à l'origine de cette demande ? Ignorez simplement cet e-mail : aucune modification ne sera faite.",
)

/** Modèles Supabase Auth (noms de fichiers = clés de config.toml). */
const templates = [
  {
    file: 'confirmation.html',
    key: 'auth.email.template.confirmation',
    dashboard: 'Confirm sign up',
    subject: 'Confirmez votre adresse e-mail – MON MOOD.',
    html: layout({
      preheader: 'Une dernière étape pour activer votre compte MON MOOD.',
      badgeHtml: badge('&#9993;', c.primary, c.primarySoft),
      title: 'Bienvenue chez MON MOOD.',
      body:
        p('Merci pour votre inscription ! Confirmez votre adresse e-mail pour activer votre compte et commencer à personnaliser vos vêtements et accessoires.') +
        button('Confirmer mon adresse e-mail') +
        fallbackLink() +
        note('Ce lien est valable <strong style="color:#111827;">1 heure</strong>. Ouvrez-le de préférence sur le téléphone où l\'application MON MOOD. est installée.') +
        ignore,
    }),
  },
  {
    file: 'recovery.html',
    key: 'auth.email.template.recovery',
    dashboard: 'Reset password',
    subject: 'Réinitialisez votre mot de passe – MON MOOD.',
    html: layout({
      preheader: 'Choisissez un nouveau mot de passe pour votre compte MON MOOD.',
      badgeHtml: badge('&#128273;', c.primary, c.primarySoft),
      title: 'Nouveau mot de passe',
      body:
        p('Vous avez demandé à réinitialiser le mot de passe de votre compte MON MOOD. Appuyez sur le bouton ci-dessous pour en choisir un nouveau.') +
        button('Choisir un nouveau mot de passe') +
        fallbackLink() +
        note('Ce lien est valable <strong style="color:#111827;">1 heure</strong> et ne peut servir qu\'une seule fois. Votre mot de passe doit contenir au moins 8 caractères, dont une majuscule, une minuscule et un chiffre.') +
        note("Vous n'avez rien demandé ? Ignorez cet e-mail : votre mot de passe actuel reste valable.", c.warning),
    }),
  },
  {
    file: 'email_change.html',
    key: 'auth.email.template.email_change',
    dashboard: 'Change email address',
    subject: 'Confirmez votre nouvelle adresse e-mail – MON MOOD.',
    html: layout({
      preheader: 'Confirmez le changement d\'adresse e-mail de votre compte.',
      badgeHtml: badge('&#9993;', c.primary, c.primarySoft),
      title: 'Changement d\'adresse e-mail',
      body:
        p('Vous avez demandé à remplacer l\'adresse <strong style="color:#111827;">{{ .Email }}</strong> par <strong style="color:#111827;">{{ .NewEmail }}</strong> sur votre compte MON MOOD.') +
        button('Confirmer le changement') +
        fallbackLink() +
        note('Pour votre sécurité, le changement doit être confirmé depuis l\'ancienne et la nouvelle adresse.') +
        note("Vous n'êtes pas à l'origine de cette demande ? Ne cliquez pas sur le lien et changez votre mot de passe depuis l'application.", c.warning),
    }),
  },
  {
    file: 'invite.html',
    key: 'auth.email.template.invite',
    dashboard: 'Invite user',
    subject: 'Vous êtes invité(e) à rejoindre MON MOOD.',
    html: layout({
      preheader: 'Votre accès à MON MOOD. vous attend.',
      badgeHtml: badge('&#9733;', c.primary, c.primarySoft),
      title: 'Vous êtes invité(e)',
      body:
        p('Un administrateur vous a invité(e) à rejoindre MON MOOD. Acceptez l\'invitation pour créer votre accès.') +
        button('Accepter l\'invitation') +
        fallbackLink() +
        note('Cette invitation est personnelle. Si vous ne vous attendiez pas à la recevoir, ignorez cet e-mail.'),
    }),
  },
  {
    file: 'magic_link.html',
    key: 'auth.email.template.magic_link',
    dashboard: 'Magic link',
    subject: 'Votre lien de connexion – MON MOOD.',
    html: layout({
      preheader: 'Connectez-vous à MON MOOD. en un appui.',
      badgeHtml: badge('&#10148;', c.primary, c.primarySoft),
      title: 'Connexion à MON MOOD.',
      body:
        p('Appuyez sur le bouton ci-dessous pour vous connecter, ou saisissez ce code dans l\'application :') +
        code() +
        button('Me connecter') +
        fallbackLink() +
        note('Ce lien et ce code sont valables <strong style="color:#111827;">1 heure</strong> et ne servent qu\'une fois.') +
        ignore,
    }),
  },
  {
    file: 'reauthentication.html',
    key: 'auth.email.template.reauthentication',
    dashboard: 'Reauthentication',
    subject: 'Votre code de vérification – MON MOOD.',
    html: layout({
      preheader: 'Votre code de vérification MON MOOD.',
      badgeHtml: badge('&#128274;', c.primary, c.primarySoft),
      title: 'Code de vérification',
      body:
        p('Pour confirmer cette action sensible sur votre compte, saisissez ce code dans l\'application :') +
        code() +
        note('Ce code est valable <strong style="color:#111827;">1 heure</strong>. Ne le communiquez à personne : l\'équipe MON MOOD. ne vous le demandera jamais.') +
        ignore,
    }),
  },
  {
    file: 'password_changed_notification.html',
    key: 'auth.email.notification.password_changed',
    dashboard: 'Password changed',
    subject: 'Votre mot de passe a été modifié – MON MOOD.',
    notification: true,
    html: layout({
      preheader: 'Le mot de passe de votre compte vient d\'être modifié.',
      badgeHtml: badge('&#10003;', c.tile, c.success),
      title: 'Mot de passe modifié',
      body:
        p('Le mot de passe de votre compte MON MOOD. (<strong style="color:#111827;">{{ .Email }}</strong>) vient d\'être modifié. Si c\'est bien vous, vous n\'avez rien à faire.') +
        note('Ce n\'était pas vous ? Ouvrez l\'application, appuyez sur « Mot de passe oublié ? » pour reprendre la main sur votre compte, puis changez aussi le mot de passe de votre messagerie.', c.warning),
    }),
  },
  {
    file: 'email_changed_notification.html',
    key: 'auth.email.notification.email_changed',
    dashboard: 'Email address changed',
    subject: 'Votre adresse e-mail a été modifiée – MON MOOD.',
    notification: true,
    html: layout({
      preheader: 'L\'adresse e-mail de votre compte vient d\'être modifiée.',
      badgeHtml: badge('&#10003;', c.tile, c.success),
      title: 'Adresse e-mail modifiée',
      body:
        p('L\'adresse e-mail de votre compte MON MOOD. est passée de <strong style="color:#111827;">{{ .OldEmail }}</strong> à <strong style="color:#111827;">{{ .Email }}</strong>.') +
        note('Ce n\'était pas vous ? Votre compte est peut-être compromis : changez votre mot de passe depuis l\'application dès que possible.', c.warning),
    }),
  },
]

// ---------------------------------------------------------------------------
// Aperçu : une page qui affiche chaque modèle avec des valeurs d'exemple
// et permet de copier l'objet et le HTML à coller dans le tableau de bord Supabase.
// ---------------------------------------------------------------------------
const sample = {
  '{{ .ConfirmationURL }}': 'https://exemple.supabase.co/auth/v1/verify?token=abc123&type=signup&redirect_to=monmood://auth-callback',
  '{{ .Token }}': '482915',
  '{{ .Email }}': 'awa.ouedraogo@exemple.bf',
  '{{ .NewEmail }}': 'awa.o@exemple.bf',
  '{{ .OldEmail }}': 'ancienne.adresse@exemple.bf',
}
const fillSample = (html) => Object.entries(sample).reduce((acc, [k, v]) => acc.split(k).join(v), html)
const esc = (s) => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

function preview() {
  const tabs = templates
    .map((t, i) => `<button class="tab${i === 0 ? ' on' : ''}" data-i="${i}">${t.dashboard}</button>`)
    .join('')
  const panels = templates
    .map(
      (t, i) => `<section class="panel${i === 0 ? ' on' : ''}" data-i="${i}">
  <div class="meta">
    <div><span class="lbl">Modèle Supabase</span><strong>${t.dashboard}</strong>${t.notification ? ' <em>(notification de sécurité, à activer)</em>' : ''}</div>
    <div><span class="lbl">Objet</span><span class="subject">${esc(t.subject)}</span> <button class="copy" data-kind="subject" data-i="${i}">Copier l'objet</button></div>
    <div><button class="copy primary" data-kind="html" data-i="${i}">Copier le HTML</button> <span class="lbl">Fichier : supabase/templates/${t.file}</span></div>
  </div>
  <iframe title="${esc(t.dashboard)}" srcdoc="${esc(fillSample(t.html))}"></iframe>
</section>`,
    )
    .join('\n')
  const data = JSON.stringify(templates.map((t) => ({ subject: t.subject, html: t.html }))).replace(/</g, '\\u003c')
  return `<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>MON MOOD. – Modèles d'e-mails</title>
<style>
  :root { --ink:#111827; --muted:#4B5563; --bg:#F9FAFB; --tile:#FFFFFF; --orange:#FF7A00; --border:#E5E7EB; }
  * { box-sizing: border-box; }
  body { margin:0; background:var(--bg); color:var(--ink); font-family: Inter, 'Segoe UI', Roboto, Arial, sans-serif; }
  header { padding:20px 16px 8px; max-width:960px; margin:0 auto; }
  h1 { font-family: Poppins, 'Segoe UI', Arial, sans-serif; font-size:22px; margin:0 0 4px; }
  header p { margin:0; color:var(--muted); font-size:14px; }
  nav { display:flex; gap:8px; overflow-x:auto; padding:12px 16px; max-width:960px; margin:0 auto; }
  .tab { flex:0 0 auto; border:1px solid var(--border); background:var(--tile); color:var(--ink); border-radius:999px; padding:8px 14px; font:500 14px Inter, Arial, sans-serif; cursor:pointer; }
  .tab.on { background:var(--orange); border-color:var(--orange); font-weight:600; }
  main { max-width:960px; margin:0 auto; padding:0 16px 32px; }
  .panel { display:none; }
  .panel.on { display:block; }
  .meta { background:var(--tile); border-radius:16px; padding:16px; margin-bottom:14px; display:grid; gap:10px; font-size:14px; box-shadow:0 1px 3px rgba(17,24,39,.08); }
  .lbl { color:var(--muted); font-size:12px; margin-right:8px; }
  .subject { font-weight:600; }
  .copy { border:1px solid var(--border); background:var(--tile); border-radius:10px; padding:6px 12px; font:500 13px Inter, Arial, sans-serif; cursor:pointer; color:var(--ink); }
  .copy.primary { background:var(--orange); border-color:var(--orange); font-weight:600; }
  iframe { width:100%; height:980px; border:0; border-radius:16px; background:var(--bg); box-shadow:0 1px 3px rgba(17,24,39,.08); }
  .toast { position:fixed; top:16px; left:50%; transform:translateX(-50%); background:var(--tile); border-left:4px solid #10B981; border-radius:12px; padding:12px 16px; box-shadow:0 4px 12px rgba(17,24,39,.15); font-size:14px; display:none; }
</style>
</head>
<body>
<header>
  <h1>Modèles d'e-mails MON MOOD.</h1>
  <p>Aperçu avec des valeurs d'exemple. « Copier le HTML » copie le modèle réel, avec les variables Supabase, à coller dans Authentication → Emails.</p>
</header>
<nav>${tabs}</nav>
<main>
${panels}
</main>
<div class="toast" role="status"></div>
<script>
  const DATA = ${data};
  const toast = document.querySelector('.toast');
  function show(msg) { toast.textContent = msg; toast.style.display = 'block'; clearTimeout(show.t); show.t = setTimeout(() => (toast.style.display = 'none'), 2200); }
  function copy(text) {
    const done = () => show('Copié dans le presse-papiers');
    if (navigator.clipboard && window.isSecureContext) return navigator.clipboard.writeText(text).then(done, () => legacy(text, done));
    legacy(text, done);
  }
  function legacy(text, done) {
    const ta = document.createElement('textarea'); ta.value = text; ta.style.position = 'fixed'; ta.style.opacity = '0';
    document.body.appendChild(ta); ta.select();
    try { document.execCommand('copy'); done(); } catch (e) { show('Copie impossible : utilisez le fichier du dépôt'); }
    ta.remove();
  }
  document.querySelectorAll('.tab').forEach((b) => b.addEventListener('click', () => {
    document.querySelectorAll('.tab, .panel').forEach((el) => el.classList.toggle('on', el.dataset.i === b.dataset.i));
  }));
  document.querySelectorAll('.copy').forEach((b) => b.addEventListener('click', () => {
    const t = DATA[Number(b.dataset.i)]; copy(b.dataset.kind === 'html' ? t.html : t.subject);
  }));
</script>
</body>
</html>
`
}

// ---------------------------------------------------------------------------
const outputs = templates.map((t) => [join(root, 'supabase/templates', t.file), t.html])
outputs.push([join(root, 'docs/email/apercu.html'), preview()])
outputs.push([
  join(root, 'docs/email/objets.json'),
  JSON.stringify(Object.fromEntries(templates.map((t) => [t.file, { modele: t.dashboard, objet: t.subject, cle_config: t.key }])), null, 2) + '\n',
])

const check = process.argv.includes('--check')
let stale = 0
for (const [path, content] of outputs) {
  if (check) {
    if (!existsSync(path) || readFileSync(path, 'utf8') !== content) {
      console.error(`✗ ${path.replace(root + '/', '')} n'est pas à jour : exécuter node scripts/generate-email-templates.mjs`)
      stale++
    }
  } else {
    mkdirSync(dirname(path), { recursive: true })
    writeFileSync(path, content)
  }
}
if (check && stale) process.exit(1)
if (!check) console.log(`${templates.length} modèles et l'aperçu générés.`)
export { templates }
