// Activation des e-mails à l'administrateur (Brevo), lancée par le workflow « deploy » après les migrations.
// 1. Si le secret GitHub BREVO_API_KEY est présent : copie dans les secrets des fonctions Supabase (jamais affiché).
// 2. Extension pg_net, adresse de la fonction admin-mailer, adresse de la console pour les liens des e-mails.
// Sans le secret, rien n'est changé : aucun e-mail ne part.
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
const key = (process.env.BREVO_API_KEY ?? '').trim()
const consoleUrl = (process.env.ADMIN_WEB_URL ?? '').trim()
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

if (!key) {
  console.log('Secret BREVO_API_KEY absent : e-mails à l\'administrateur non activés (rien à faire).')
  process.exit(0)
}
if (!/^xkeysib-[A-Za-z0-9-]{20,}$/.test(key)) {
  throw new Error('BREVO_API_KEY ne ressemble pas à une clé API Brevo (elle commence par « xkeysib- »).')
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

await api('/secrets', [{ name: 'BREVO_API_KEY', value: key }])
console.log('✓ Secret BREVO_API_KEY enregistré.')

const url = `https://${ref}.supabase.co/functions/v1/admin-mailer`
const quote = (s) => `'${s.replace(/'/g, "''")}'`
await api('/database/query', {
  query: `
    create extension if not exists pg_net with schema extensions;
    update public.app_settings set value = to_jsonb(${quote(url)}::text) where key = 'admin_email.sender_url';
    ${consoleUrl ? `update public.app_settings set value = to_jsonb(${quote(consoleUrl)}::text) where key = 'admin_email.console_url';` : ''}`,
  read_only: false,
})
console.log('✓ pg_net actif, adresse de admin-mailer et lien de la console réglés.')
