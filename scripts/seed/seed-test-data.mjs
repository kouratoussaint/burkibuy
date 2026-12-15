// Données de test sur staging (demande du 15/12/2026) : appelle public.seed_test_tshirts() avec la clé serveur,
// puis dépose les photos renvoyées dans le bucket catalog-public. Lancé par le workflow « seed-staging » ;
// la clé serveur est lue via l'API de gestion Supabase dans le runner et n'est jamais écrite ni affichée.
import { readFile } from 'node:fs/promises'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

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
let result
for (const k of candidates) {
  const res = await fetch(`${base}/rest/v1/rpc/seed_test_tshirts`, {
    method: 'POST',
    headers: { ...headersFor(k), 'Content-Type': 'application/json' },
    body: '{}',
  })
  if (res.ok) {
    key = k
    result = await res.json()
    break
  }
  console.log(`Clé refusée (${res.status}) : ${(await res.text()).slice(0, 200)}`)
}
if (!key) throw new Error('Aucune clé serveur acceptée.')
console.log(`Articles créés : ${result.created} ; photos à déposer : ${result.uploads.length}`)

const here = dirname(fileURLToPath(import.meta.url))
const images = {}
for (const i of [1, 2, 3]) images[i] = await readFile(join(here, 'images', `test-${i}.webp`))

let done = 0
for (const u of result.uploads) {
  const res = await fetch(`${base}/storage/v1/object/catalog-public/${u.path}`, {
    method: 'POST',
    headers: { ...headersFor(key), 'Content-Type': 'image/webp', 'x-upsert': 'true', 'cache-control': '3600' },
    body: images[u.image],
  })
  if (!res.ok) throw new Error(`Dépôt de ${u.path} refusé (${res.status}) : ${(await res.text()).slice(0, 200)}`)
  done++
}
console.log(`Photos déposées : ${done}`)
