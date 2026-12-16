// Réglages Supabase Auth appliqués à chaque déploiement (16/12/2026) : connexions anonymes activées pour
// commander sans compte (session invitée). Limite par défaut de Supabase : 30 sessions invitées par heure et
// par adresse IP.
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

const url = `https://api.supabase.com/v1/projects/${ref}/config/auth`
const headers = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }

const before = await fetch(url, { headers })
if (!before.ok) throw new Error(`Lecture des réglages Auth refusée (${before.status}) : ${(await before.text()).slice(0, 300)}`)
const current = await before.json()
if (current.external_anonymous_users_enabled === true) {
  console.log('✓ Connexions anonymes déjà actives (commande sans compte).')
  process.exit(0)
}
const res = await fetch(url, {
  method: 'PATCH',
  headers,
  body: JSON.stringify({ external_anonymous_users_enabled: true }),
})
if (!res.ok) throw new Error(`Activation des connexions anonymes refusée (${res.status}) : ${(await res.text()).slice(0, 300)}`)
console.log('✓ Connexions anonymes activées (commande sans compte).')
