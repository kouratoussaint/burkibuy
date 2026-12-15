// Lot 9.2 : effacement des fichiers des comptes supprimés. La clé serveur est lue via l'API de gestion Supabase
// dans le runner (masquée dans les journaux), jamais écrite.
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

let key
let pending
for (const k of candidates) {
  const res = await fetch(`${base}/rest/v1/rpc/pending_file_erasures`, {
    method: 'POST',
    headers: { ...headersFor(k), 'Content-Type': 'application/json' },
    body: '{}',
  })
  if (res.ok) {
    key = k
    pending = await res.json()
    break
  }
  console.log(`Clé refusée (${res.status}).`)
}
if (!key) throw new Error('Aucune clé serveur acceptée.')
console.log(`Fichiers à effacer : ${pending.length}`)
if (pending.length === 0) process.exit(0)

const done = []
const byBucket = Object.groupBy(pending, (f) => f.bucket)
for (const [bucket, files] of Object.entries(byBucket)) {
  // Un fichier déjà absent compte comme effacé (l'API ne renvoie que les fichiers trouvés).
  const res = await fetch(`${base}/storage/v1/object/${bucket}`, {
    method: 'DELETE',
    headers: { ...headersFor(key), 'Content-Type': 'application/json' },
    body: JSON.stringify({ prefixes: files.map((f) => f.path) }),
  })
  if (!res.ok) {
    console.log(`::warning::Effacement refusé dans ${bucket} (${res.status}) : ${(await res.text()).slice(0, 200)}`)
    continue
  }
  done.push(...files.map((f) => f.id))
}

const res = await fetch(`${base}/rest/v1/rpc/file_erasures_done`, {
  method: 'POST',
  headers: { ...headersFor(key), 'Content-Type': 'application/json' },
  body: JSON.stringify({ p_ids: done }),
})
if (!res.ok) throw new Error(`Marquage impossible (${res.status}).`)
console.log(`Fichiers effacés : ${done.length} / ${pending.length}`)
if (done.length < pending.length) process.exit(1)
