// Configuration Firebase de l'application Android, prise dans le secret GitHub GOOGLE_SERVICES_JSON (contenu du fichier
// google-services.json) au moment de construire l'APK. Rien n'est écrit dans le dépôt, aucune valeur n'est affichée.
// Usage : node scripts/deploy/firebase-app.mjs <fichier dart-define à écrire> <dossier res Android>
// Sans le secret : fichier vide, l'application démarre sans notifications sur le téléphone.
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const APP = 'com.fasosoft.burkibuy'

/** Valeurs utiles du fichier ; erreur claire si ce n'est pas le bon. */
export function readConfig(raw) {
  let j
  try {
    j = JSON.parse(raw)
  } catch {
    throw new Error('GOOGLE_SERVICES_JSON n’est pas un JSON valide : recollez le fichier google-services.json entier.')
  }
  if (j.type === 'service_account') {
    throw new Error('GOOGLE_SERVICES_JSON contient la clé du compte de service : inversez les deux secrets.')
  }
  const client = (j.client ?? []).find((c) => c.client_info?.android_client_info?.package_name === APP)
  if (!client) throw new Error(`GOOGLE_SERVICES_JSON ne contient pas l’application Android ${APP}.`)
  const v = {
    apiKey: client.api_key?.[0]?.current_key,
    appId: client.client_info.mobilesdk_app_id,
    senderId: j.project_info?.project_number,
    projectId: j.project_info?.project_id,
    bucket: j.project_info?.storage_bucket ?? '',
  }
  if (!v.apiKey || !v.appId || !v.senderId || !v.projectId) throw new Error('GOOGLE_SERVICES_JSON est incomplet.')
  return v
}

const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/'/g, "\\'")

/** Mêmes noms que ceux du greffon google-services : Firebase démarre aussi quand l'application est fermée. */
export const androidValues = (v) => `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="google_app_id" translatable="false">${esc(v.appId)}</string>
    <string name="gcm_defaultSenderId" translatable="false">${esc(v.senderId)}</string>
    <string name="google_api_key" translatable="false">${esc(v.apiKey)}</string>
    <string name="project_id" translatable="false">${esc(v.projectId)}</string>
${v.bucket ? `    <string name="google_storage_bucket" translatable="false">${esc(v.bucket)}</string>\n` : ''}</resources>
`

if (process.argv[2]) {
  const [, , defines, res] = process.argv
  const raw = (process.env.GOOGLE_SERVICES_JSON ?? '').trim()
  if (!raw) {
    writeFileSync(defines, '{}')
    console.log('Secret GOOGLE_SERVICES_JSON absent : APK sans notifications sur le téléphone.')
  } else {
    const v = readConfig(raw)
    if (process.env.GITHUB_ACTIONS) console.log(`::add-mask::${v.apiKey}`)
    writeFileSync(
      defines,
      JSON.stringify({
        FIREBASE_API_KEY: v.apiKey,
        FIREBASE_APP_ID: v.appId,
        FIREBASE_SENDER_ID: v.senderId,
        FIREBASE_PROJECT_ID: v.projectId,
        FIREBASE_STORAGE_BUCKET: v.bucket,
      }),
    )
    mkdirSync(join(res, 'values'), { recursive: true })
    writeFileSync(join(res, 'values', 'firebase.xml'), androidValues(v))
    console.log(`✓ Notifications Firebase actives dans l’APK (${APP}).`)
  }
}
