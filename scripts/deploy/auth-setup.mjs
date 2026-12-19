// Réglages Supabase Auth appliqués à chaque déploiement.
// - 16/12/2026 : connexions anonymes activées pour commander sans compte (session invitée). Limite par défaut de
//   Supabase : 30 sessions invitées par heure et par adresse IP.
// - 16/12/2026 : l'adresse de la console Web (ADMIN_WEB_URL) est ajoutée aux adresses de retour autorisées, pour le
//   lien « Mot de passe oublié ? » de la connexion. Les adresses déjà présentes sont gardées.
// - 19/12/2026 (lot S1, F3, D115) : changer de mot de passe demande une connexion de moins de 24 h, sinon le code
//   envoyé par e-mail (l'application le demande).
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
const adminUrl = (process.env.ADMIN_WEB_URL ?? '').trim()
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

const url = `https://api.supabase.com/v1/projects/${ref}/config/auth`
const headers = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }

const before = await fetch(url, { headers })
if (!before.ok) throw new Error(`Lecture des réglages Auth refusée (${before.status}) : ${(await before.text()).slice(0, 300)}`)
const current = await before.json()

const patch = {}
if (current.external_anonymous_users_enabled === true) {
  console.log('✓ Connexions anonymes déjà actives (commande sans compte).')
} else {
  patch.external_anonymous_users_enabled = true
}

if (current.security_update_password_require_reauthentication === true) {
  console.log('✓ Changement de mot de passe protégé par un code (session de plus de 24 h).')
} else {
  patch.security_update_password_require_reauthentication = true
}

if (adminUrl) {
  const allowed = String(current.uri_allow_list ?? '')
    .split(',')
    .map((u) => u.trim())
    .filter(Boolean)
  const wanted = `${adminUrl.replace(/\/+$/, '')}/**`
  if (allowed.includes(wanted)) {
    console.log('✓ Adresse de retour de la console Web déjà autorisée.')
  } else {
    patch.uri_allow_list = [...allowed, wanted].join(',')
  }
} else {
  console.log('ℹ ADMIN_WEB_URL absent : adresse de retour de la console Web non réglée.')
}

if (Object.keys(patch).length === 0) process.exit(0)
const res = await fetch(url, { method: 'PATCH', headers, body: JSON.stringify(patch) })
if (!res.ok) throw new Error(`Mise à jour des réglages Auth refusée (${res.status}) : ${(await res.text()).slice(0, 300)}`)
if (patch.external_anonymous_users_enabled) console.log('✓ Connexions anonymes activées (commande sans compte).')
if (patch.security_update_password_require_reauthentication) {
  console.log('✓ Changement de mot de passe protégé par un code (session de plus de 24 h).')
}
if (patch.uri_allow_list) console.log('✓ Adresse de retour de la console Web autorisée (mot de passe oublié).')
