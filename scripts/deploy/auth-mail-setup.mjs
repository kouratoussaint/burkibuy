// E-mails de compte par Brevo (D96, maquette EC-M-Compte validée le 17/12/2026) : confirmation de l'adresse, mot de
// passe oublié, changement d'adresse, en français, avec le logo officiel, même mise en page que les autres e-mails.
// Lancé par le workflow « deploy » après les migrations. Deux cas :
// - SMTP déjà réglé à la main dans Supabase (17/12/2026 : Brevo configuré par le porteur de projet) : ses réglages
//   (serveur, identifiant, clé, expéditeur) sont gardés tels quels ; seuls les modèles en français avec le logo sont posés.
// - Secret GitHub BREVO_SMTP_KEY présent : le SMTP Brevo est réglé par ce script, puis les modèles.
// Sinon, rien n'est changé. Textes fixes (non modifiables dans la console : il faudrait donner au serveur une clé
// d'administration de tout le projet).
// Identifiant SMTP lu dans le compte Brevo avec BREVO_API_KEY ; adresse d'expédition : celle réglée dans la console
// (Paramètres › E-mails à l'administrateur). Clé SMTP jamais affichée.
// Essai local du rendu : node scripts/deploy/auth-mail-setup.mjs --dry
import { emailHtml } from '../../supabase/functions/admin-mailer/render.ts'

const dry = process.argv.includes('--dry')
const consoleUrl = (process.env.ADMIN_WEB_URL ?? 'https://fasosoft.com/projets/monmood/admin/').trim().replace(/\/+$/, '')

/** Modèles Supabase Auth : le lien est {{ .ConfirmationURL }}, remplacé par Supabase à l'envoi. */
export function templates(hours) {
  const validity = `Ce lien est valable ${hours} heure${hours > 1 ? 's' : ''}. Si vous n’avez rien demandé, ignorez cet e-mail.`
  const page = (subject, body, button) =>
    emailHtml({
      subject,
      body: `${body}\n\n${validity}`,
      link: '{{ .ConfirmationURL }}',
      button,
      logo: `${consoleUrl}/email/logo.png`,
      footer: 'MON MOOD.',
      notice: 'E-mail de sécurité de votre compte.',
    })
  return {
    mailer_subjects_confirmation: 'MON MOOD. · Confirmez votre adresse e-mail',
    mailer_templates_confirmation_content: page(
      'Confirmez votre adresse e-mail',
      'Bonjour,\nPour terminer la création de votre compte MON MOOD., confirmez votre adresse e-mail.',
      'Confirmer mon adresse',
    ),
    mailer_subjects_recovery: 'MON MOOD. · Nouveau mot de passe',
    mailer_templates_recovery_content: page(
      'Choisissez un nouveau mot de passe',
      'Bonjour,\nVous avez demandé à changer le mot de passe de votre compte MON MOOD.',
      'Choisir un mot de passe',
    ),
    mailer_subjects_email_change: 'MON MOOD. · Confirmez votre adresse e-mail',
    mailer_templates_email_change_content: page(
      'Confirmez votre adresse e-mail',
      'Bonjour,\nPour relier cette adresse à votre compte MON MOOD. (création du compte ou changement d’adresse), confirmez-la.',
      'Confirmer mon adresse',
    ),
  }
}

if (dry) {
  const t = templates(1)
  for (const [k, v] of Object.entries(t)) console.log(`== ${k}\n${v}\n`)
  process.exit(0)
}

const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
const smtpKey = (process.env.BREVO_SMTP_KEY ?? '').trim()
const apiKey = (process.env.BREVO_API_KEY ?? '').trim()
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

const supa = (path, init = {}) =>
  fetch(`https://api.supabase.com/v1/projects/${ref}${path}`, {
    ...init,
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
  }).then(async (res) => {
    if (!res.ok) throw new Error(`${path} refusé (${res.status}) : ${(await res.text()).slice(0, 300)}`)
    return res.json()
  })
const query = (sql) => supa('/database/query', { method: 'POST', body: JSON.stringify({ query: sql, read_only: false }) })
const markBrevo = () => query("update public.app_settings set value = 'true' where key = 'client_email.account_smtp'")

const current = await supa('/config/auth')
const hours = Math.max(1, Math.round(Number(current.mailer_otp_exp ?? 3600) / 3600))

if (!smtpKey) {
  if (!current.smtp_host) {
    console.log('Ni SMTP réglé dans Supabase ni secret BREVO_SMTP_KEY : e-mails de compte par défaut (rien à faire).')
    process.exit(0)
  }
  // SMTP réglé à la main : on n'y touche pas, on pose seulement les modèles.
  await supa('/config/auth', { method: 'PATCH', body: JSON.stringify(templates(hours)) })
  if (/brevo|sendinblue/i.test(String(current.smtp_host))) await markBrevo()
  console.log(`✓ SMTP déjà réglé (${current.smtp_host}) : gardé ; modèles des e-mails de compte en français avec le logo.`)
  process.exit(0)
}
console.log(`::add-mask::${smtpKey}`)
if (!apiKey) throw new Error('BREVO_API_KEY est requis pour lire l’identifiant SMTP du compte Brevo.')

const account = await fetch('https://api.brevo.com/v3/account', { headers: { 'api-key': apiKey, Accept: 'application/json' } })
if (!account.ok) throw new Error(`Compte Brevo illisible (${account.status}).`)
const relay = (await account.json()).relay?.data ?? {}
if (!relay.userName) throw new Error('Identifiant SMTP introuvable dans le compte Brevo (SMTP et API › SMTP).')

const rows = await query("select value #>> '{}' as sender from public.app_settings where key = 'admin_email.sender'")
const sender = rows?.[0]?.sender
if (!sender) {
  console.log('ℹ Adresse d’expédition non réglée dans la console (E-mails à l’administrateur) : e-mails de compte inchangés.')
  process.exit(0)
}

await supa('/config/auth', {
  method: 'PATCH',
  body: JSON.stringify({
    smtp_admin_email: sender,
    smtp_sender_name: 'MON MOOD.',
    smtp_host: relay.relay || 'smtp-relay.brevo.com',
    smtp_port: String(relay.port || 587),
    smtp_user: relay.userName,
    smtp_pass: smtpKey,
    ...templates(hours),
  }),
})
await markBrevo()
console.log(`✓ E-mails de compte envoyés par Brevo depuis ${sender}, en français avec le logo.`)
