// Dépose le paquet AAB sur Google Play (API Android Publisher v3). Lancé par le workflow « play-store », à la main.
// PLAY_SERVICE_ACCOUNT : JSON du compte de service, jamais affiché. Usage : node play-store.mjs <paquet.aab>
import { createSign } from 'node:crypto'
import { readFileSync } from 'node:fs'

const APP = 'com.fasosoft.burkibuy'
const { CANAL: track = 'internal', STATUT: status = 'draft', NOUVEAUTES: news = '' } = process.env
const raw = (process.env.PLAY_SERVICE_ACCOUNT ?? '').trim()
if (!raw) throw new Error('Secret PLAY_SERVICE_ACCOUNT absent : le compte de service Google Play n’est pas encore branché.')
if (!['internal', 'alpha', 'production'].includes(track) || !['draft', 'completed'].includes(status)) throw new Error('Canal ou statut inconnu.')
if (news.length > 500) throw new Error('Nouveautés : 500 caractères au plus.')
let sa
try {
  sa = JSON.parse(raw)
} catch {
  throw new Error('PLAY_SERVICE_ACCOUNT n’est pas un JSON valide : recollez le fichier entier.')
}
if (sa.type !== 'service_account' || !sa.client_email || !sa.private_key) throw new Error('PLAY_SERVICE_ACCOUNT n’est pas une clé de compte de service.')

const b64 = (x) => Buffer.from(typeof x === 'string' ? x : JSON.stringify(x)).toString('base64url')
const now = Math.floor(Date.now() / 1000)
const head = `${b64({ alg: 'RS256', typ: 'JWT' })}.${b64({
  iss: sa.client_email,
  scope: 'https://www.googleapis.com/auth/androidpublisher',
  aud: 'https://oauth2.googleapis.com/token',
  iat: now,
  exp: now + 3600,
})}`
const assertion = `${head}.${createSign('RSA-SHA256').update(head).sign(sa.private_key, 'base64url')}`

async function call(label, url, init) {
  const res = await fetch(url, init)
  if (!res.ok) throw new Error(`${label} refusé (${res.status}) : ${(await res.text()).slice(0, 400)}`)
  return res.json()
}
const { access_token } = await call('Connexion à Google', 'https://oauth2.googleapis.com/token', {
  method: 'POST',
  body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
})
if (process.env.GITHUB_ACTIONS) console.log(`::add-mask::${access_token}`)
const auth = { Authorization: `Bearer ${access_token}` }
const json = (method, body) => ({ method, headers: { ...auth, 'Content-Type': 'application/json' }, body: JSON.stringify(body ?? {}) })
const base = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${APP}/edits`

const edit = await call('Ouverture de la version', base, json('POST'))
const bundle = await call(
  'Envoi du paquet',
  `https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/${APP}/edits/${edit.id}/bundles?uploadType=media`,
  { method: 'POST', headers: { ...auth, 'Content-Type': 'application/octet-stream' }, body: readFileSync(process.argv[2]) },
)
await call(
  'Choix du canal',
  `${base}/${edit.id}/tracks/${track}`,
  json('PUT', {
    track,
    releases: [
      { versionCodes: [String(bundle.versionCode)], status, ...(news.trim() ? { releaseNotes: [{ language: 'fr-FR', text: news.trim() }] } : {}) },
    ],
  }),
)
await call('Validation', `${base}/${edit.id}:commit`, json('POST'))
console.log(`✓ Version ${bundle.versionCode} déposée sur Google Play (${track}, ${status === 'draft' ? 'brouillon' : 'lancée'}).`)
