// Lot FI : tâche quotidienne de la fidélité (et des e-mails, D96) (points expirés, préavis « vos points expirent le … »), par
// public.loyalty_daily() avec la clé serveur. La clé est lue via l'API de gestion Supabase dans le runner (masquée
// dans les journaux), jamais écrite.
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

const keysRes = await fetch(`https://api.supabase.com/v1/projects/${ref}/api-keys?reveal=true`, {
  headers: { Authorization: `Bearer ${token}` },
})
if (!keysRes.ok) throw new Error(`Lecture des clés impossible (${keysRes.status}).`)
const keys = await keysRes.json()
const candidates = [
  ...keys.filter((k) => k.type === 'secret' && k.api_key && !k.api_key.includes('·')).map((k) => k.api_key),
  ...keys.filter((k) => k.name === 'service_role' && k.api_key).map((k) => k.api_key),
]
for (const k of candidates) console.log(`::add-mask::${k}`)
const base = `https://${ref}.supabase.co`
const headersFor = (key) => (key.startsWith('sb_') ? { apikey: key } : { apikey: key, Authorization: `Bearer ${key}` })

for (const k of candidates) {
  const res = await fetch(`${base}/rest/v1/rpc/loyalty_daily`, {
    method: 'POST',
    headers: { ...headersFor(k), 'Content-Type': 'application/json' },
    body: '{}',
  })
  if (res.ok) {
    const r = await res.json()
    console.log(`Points expirés : ${r.expired_points} · préavis envoyés : ${r.notices}`)
    // E-mails (D96) : historique de plus de 12 mois effacé, puis réveil de l'expéditeur (promotions reportées la veille).
    const mail = await fetch(`${base}/rest/v1/rpc/mail_daily`, {
      method: 'POST',
      headers: { ...headersFor(k), 'Content-Type': 'application/json' },
      body: '{}',
    })
    if (mail.ok) {
      const m = await mail.json()
      // Lot S1 (M2) : la base réveille elle-même l'expéditeur, avec son secret (plus d'appel direct ici).
      console.log(`E-mails : ${m.purged} anciens effacés · ${m.pending} en attente · expéditeur réveillé par la base`)
    } else console.log(`mail_daily refusé (${mail.status}).`)
    // Lot S1 (F1) : imports d'images jamais enregistrés depuis 24 h → file d'effacement (tâche erase-files).
    const uploads = await fetch(`${base}/rest/v1/rpc/uploads_daily`, {
      method: 'POST',
      headers: { ...headersFor(k), 'Content-Type': 'application/json' },
      body: '{}',
    })
    if (uploads.ok) console.log(`Imports abandonnés à effacer : ${(await uploads.json()).orphans}`)
    else console.log(`uploads_daily refusé (${uploads.status}).`)
    process.exit(0)
  }
  console.log(`Clé refusée (${res.status}).`)
}
throw new Error('Aucune clé serveur acceptée.')
