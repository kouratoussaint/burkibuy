// Activation des notifications push (lot 10.2), lancée par le workflow « deploy » après les migrations.
// 1. Si le secret GitHub FIREBASE_SERVICE_ACCOUNT est présent : contrôle du JSON (projet « mon-mood »), puis copie
//    dans les secrets des fonctions Supabase. Le contenu n'est jamais affiché.
// 2. Extension pg_net, adresse de la fonction push-sender (push.sender_url), canal « push » activé.
// Sans le secret, rien n'est changé : les notifications restent visibles dans l'application.
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
const raw = (process.env.FIREBASE_SERVICE_ACCOUNT ?? '').trim()
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

if (!raw) {
  console.log('Secret FIREBASE_SERVICE_ACCOUNT absent : notifications push non activées (rien à faire).')
  process.exit(0)
}

let sa
try {
  sa = JSON.parse(raw)
} catch {
  throw new Error('FIREBASE_SERVICE_ACCOUNT n\'est pas un JSON valide : recollez le fichier entier, accolades comprises.')
}
if (sa.type !== 'service_account' || !sa.client_email || !sa.private_key) {
  throw new Error('FIREBASE_SERVICE_ACCOUNT ne ressemble pas à une clé de compte de service Firebase.')
}
if (sa.project_id !== 'mon-mood') {
  throw new Error(`Clé du projet « ${sa.project_id} » : il faut celle du projet Firebase « mon-mood ».`)
}

const api = (path, body) =>
  fetch(`https://api.supabase.com/v1/projects/${ref}${path}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  }).then(async (res) => {
    if (!res.ok) throw new Error(`${path} refusé (${res.status}) : ${(await res.text()).slice(0, 300)}`)
    return res
  })

await api('/secrets', [{ name: 'FIREBASE_SERVICE_ACCOUNT', value: raw }])
console.log(`✓ Secret FIREBASE_SERVICE_ACCOUNT enregistré (compte ${sa.client_email.replace(/^[^@]+/, '…')}).`)

const url = `https://${ref}.supabase.co/functions/v1/push-sender`
await api('/database/query', {
  query: `
    create extension if not exists pg_net with schema extensions;
    update public.app_settings set value = to_jsonb('${url}'::text) where key = 'push.sender_url';
    update public.app_settings
      set value = coalesce(value, '{}'::jsonb) || '{"push": true}'::jsonb
      where key = 'notifications.channels';`,
  read_only: false,
})
console.log('✓ pg_net actif, adresse de push-sender réglée, canal « push » activé.')
