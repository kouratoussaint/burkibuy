// Notification push de test (workflow « push-test ») : envoyée aux administrateurs qui ont un téléphone enregistré,
// puis lecture du résultat de l'envoi. N'affiche ni jeton ni adresse.
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

async function query(sql, readOnly = true) {
  const res = await fetch(`https://api.supabase.com/v1/projects/${ref}/database/query`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: sql, read_only: readOnly }),
  })
  if (!res.ok) throw new Error(`Requête refusée (${res.status}) : ${(await res.text()).slice(0, 300)}`)
  return res.json()
}

const [state] = await query(`
  select (select value from public.app_settings where key = 'notifications.channels') ->> 'push' as channel,
         (select value #>> '{}' from public.app_settings where key = 'push.sender_url') is not null as url,
         exists (select 1 from pg_extension where extname = 'pg_net') as pg_net,
         (select count(*)::int from public.device_tokens) as devices`)
console.log(`Canal push : ${state.channel} · adresse : ${state.url} · pg_net : ${state.pg_net} · téléphones : ${state.devices}`)

const sent = await query(
  `with admins as (
     select distinct t.user_id from public.device_tokens t
     join public.user_roles ur on ur.user_id = t.user_id
     join public.roles r on r.id = ur.role_id and r.code = 'super_admin'),
   n as (
     insert into public.notifications (user_id, category, title, body, push_body, data)
     select user_id, 'system', 'Test MON MOOD.', 'Les notifications push fonctionnent.',
            'Les notifications push fonctionnent.', '{"route": "/notifications"}'::jsonb from admins
     returning id)
   insert into public.notification_outbox (notification_id, channel) select id, 'push' from n returning id`,
  false,
)
if (sent.length === 0) {
  console.log('Aucun administrateur avec un téléphone enregistré : ouvrez l\'APK, connectez-vous, autorisez les notifications.')
  process.exit(1)
}
const ids = sent.map((r) => r.id).join(',')
for (let i = 0; i < 12; i++) {
  await new Promise((r) => setTimeout(r, 5000))
  const rows = await query(`select status, attempts, left(last_error, 200) as err from public.notification_outbox where id in (${ids})`)
  if (rows.every((r) => r.status !== 'pending') || i === 11) {
    for (const r of rows) console.log(`Envoi : ${r.status} (essais ${r.attempts})${r.err ? ` — ${r.err}` : ''}`)
    process.exit(rows.every((r) => r.status === 'sent') ? 0 : 1)
  }
}
