// Logos des marques (B106). Un fichier « logos/<slug>.webp » par marque ; ne remplace jamais un logo déjà choisi dans la console.
// Lancé par le workflow « logos-marques » ; peut être relancé sans risque.
import { createHash } from 'node:crypto'
import { readdir, readFile } from 'node:fs/promises'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const { SUPABASE_PROJECT_REF: ref, SUPABASE_ACCESS_TOKEN: token } = process.env
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')
const dir = join(dirname(fileURLToPath(import.meta.url)), 'logos')
const api = (path, init = {}) =>
  fetch(`https://api.supabase.com/v1/projects/${ref}${path}`, { ...init, headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' } })
async function sql(query) {
  const res = await api('/database/query', { method: 'POST', body: JSON.stringify({ query }) })
  if (!res.ok) throw new Error(`Base : ${res.status} ${(await res.text()).slice(0, 400)}`)
  return res.json()
}

const slugs = (await readdir(dir)).filter((f) => /^[a-z0-9-]+\.webp$/.test(f)).map((f) => f.slice(0, -5))
const list = slugs.map((s) => `'${s}'`).join(', ')
const brands = await sql(`select slug, name, logo_path from public.brands where slug in (${list}) order by slug`)
for (const s of slugs) if (!brands.some((b) => b.slug === s)) console.log(`::warning::Marque absente : ${s}`)

const keysRes = await api('/api-keys?reveal=true')
if (!keysRes.ok) throw new Error(`Lecture des clés impossible (${keysRes.status}).`)
const keys = await keysRes.json()
const key = (keys.find((k) => k.type === 'secret' && k.api_key && !k.api_key.includes('·')) ?? keys.find((k) => k.name === 'service_role'))?.api_key
if (!key) throw new Error('Aucune clé serveur.')
console.log(`::add-mask::${key}`)
const auth = key.startsWith('sb_') ? { apikey: key } : { apikey: key, Authorization: `Bearer ${key}` }

for (const b of brands) {
  if (b.logo_path) {
    console.log(`gardé : ${b.name}`)
    continue
  }
  const body = await readFile(join(dir, `${b.slug}.webp`))
  const path = `marques/${b.slug}-${createHash('sha256').update(body).digest('hex').slice(0, 10)}.webp`
  const res = await fetch(`https://${ref}.supabase.co/storage/v1/object/catalog-public/${path}`, {
    method: 'POST',
    headers: { ...auth, 'Content-Type': 'image/webp', 'x-upsert': 'true', 'cache-control': '31536000' },
    body,
  })
  if (!res.ok) throw new Error(`Logo ${b.slug} refusé (${res.status}) : ${(await res.text()).slice(0, 200)}`)
  await sql(`update public.brands set logo_path = '${path}' where slug = '${b.slug}' and logo_path is null`)
  console.log(`ajouté : ${b.name}`)
}
