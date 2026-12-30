// Reprise des boutiques et articles de l'ancien burkibuy.com. Lancé par le workflow « reprise-boutiques ».
// L'e-mail du vendeur vient du formulaire de lancement : il n'est ni écrit dans le dépôt ni affiché.
import { readFile } from 'node:fs/promises'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const { SUPABASE_PROJECT_REF: ref, SUPABASE_ACCESS_TOKEN: token, GITHUB_EVENT_PATH: event } = process.env
if (!ref || !token || !event) throw new Error('SUPABASE_PROJECT_REF, SUPABASE_ACCESS_TOKEN et GITHUB_EVENT_PATH sont requis.')
const { inputs } = JSON.parse(await readFile(event, 'utf8'))
const email = inputs.vendeur.trim()
console.log(`::add-mask::${email}`)

const here = dirname(fileURLToPath(import.meta.url))
const file = inputs.liste === 'complement' ? 'complement.json' : 'articles.json'
const data = JSON.parse(await readFile(join(here, file), 'utf8'))
const template = await readFile(join(here, 'import.sql'), 'utf8')

// Numéro de la boutique sur l'ancien site, utilisé seulement si le profil du vendeur n'en a pas.
const digits = String(inputs.whatsapp ?? '').replace(/\D/g, '')
const whatsapp = digits.length >= 8 ? `+226${digits.slice(-8)}` : ''
if (whatsapp) console.log(`::add-mask::${whatsapp}`)

const api = (path, init = {}) =>
  fetch(`https://api.supabase.com/v1/projects/${ref}${path}`, { ...init, headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' } })
async function run(action) {
  const literal = `'${JSON.stringify({ ...data, action, email, whatsapp }).replaceAll("'", "''")}'::jsonb`
  const res = await api('/database/query', { method: 'POST', body: JSON.stringify({ query: template.replace('{{DONNEES}}', () => literal) }) })
  if (!res.ok) throw new Error(`Base : ${res.status} ${(await res.text()).slice(0, 400)}`)
  return (await res.json())[0].r
}

console.log('Vérification :', JSON.stringify(await run('verifier')))
if (inputs.action === 'accord') console.log('Accord :', JSON.stringify(await run('accord')))
if (inputs.action === 'marquer-test') {
  // Jamais les articles repris de l'ancien site : ce sont de vrais articles.
  if (inputs.liste !== 'complement') throw new Error('Seule la liste « complement » peut être marquée comme test.')
  console.log('Test :', JSON.stringify(await run('marquer-test')))
}
if (inputs.action !== 'importer') process.exit(0)

const articles = await run('importer')
const keysRes = await api('/api-keys?reveal=true')
if (!keysRes.ok) throw new Error(`Lecture des clés impossible (${keysRes.status}).`)
const keys = await keysRes.json()
const key = (keys.find((k) => k.type === 'secret' && k.api_key && !k.api_key.includes('·')) ?? keys.find((k) => k.name === 'service_role'))?.api_key
if (!key) throw new Error('Aucune clé serveur.')
console.log(`::add-mask::${key}`)
const auth = key.startsWith('sb_') ? { apikey: key } : { apikey: key, Authorization: `Bearer ${key}` }
for (const a of articles) {
  for (const photo of a.photos) {
    const res = await fetch(`https://${ref}.supabase.co/storage/v1/object/catalog-public/products/${a.id}/${photo}.webp`, {
      method: 'POST',
      headers: { ...auth, 'Content-Type': 'image/webp', 'x-upsert': 'true', 'cache-control': '31536000' },
      body: await readFile(join(here, 'photos', `${photo}.webp`)),
    })
    if (!res.ok) throw new Error(`Photo ${photo} refusée (${res.status}) : ${(await res.text()).slice(0, 200)}`)
  }
}
for (const a of await run('publier')) console.log(`${a.etat} : ${a.nom}`)
