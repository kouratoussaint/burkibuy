// État des notifications push, en lecture seule : comptes et codes d'erreur, ni jeton, ni nom, ni adresse.
const { SUPABASE_PROJECT_REF: ref, SUPABASE_ACCESS_TOKEN: token } = process.env
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')
const q = async (label, query) => {
  const res = await fetch(`https://api.supabase.com/v1/projects/${ref}/database/query`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query, read_only: true }),
  })
  console.log(`--- ${label}`)
  if (!res.ok) return console.log(`refusé (${res.status})`)
  for (const r of await res.json()) console.log(JSON.stringify(r))
}
await q('Canaux', `select value from public.app_settings where key = 'notifications.channels'`)
await q('Téléphones', `select count(*)::int as n, count(distinct user_id)::int as comptes, max(last_seen_at) as dernier, max(created_at) as dernier_nouveau,
  count(*) filter (where exists (select 1 from public.user_roles u where u.user_id = t.user_id))::int as equipe from public.device_tokens t`)
await q('Envois par jour', `select created_at::date as jour, status, count(*)::int as n, max(attempts) as essais from public.notification_outbox where channel = 'push' group by 1, 2 order by 1 desc, 2 limit 30`)
await q('Erreurs', `select substring(last_error from '^[0-9]{3}') as code, substring(last_error from '"(?:status|errorCode)": "([A-Z_]+)"') as statut, left(regexp_replace(last_error, '\\s+', ' ', 'g'), 130) as debut, status, count(*)::int as n, max(created_at) as dernier
  from public.notification_outbox where channel = 'push' and last_error is not null group by 1, 2, 3, 4 order by max(created_at) desc limit 12`)
await q('Notifications sans envoi push', `select n.created_at::date as jour, count(*)::int as total, count(o.id)::int as avec_push from public.notifications n
  left join public.notification_outbox o on o.notification_id = n.id and o.channel = 'push' group by 1 order by 1 desc limit 6`)
await q('Push coupé par la personne', `select count(*) filter (where not push)::int as coupe, count(*)::int as total from public.notification_preferences`)
await q('Dernières notifications', `select n.created_at, n.template_code, o.status, o.attempts, o.sent_at, (select count(*)::int from public.device_tokens t where t.user_id = n.user_id) as telephones
  from public.notifications n left join public.notification_outbox o on o.notification_id = n.id and o.channel = 'push' order by n.created_at desc limit 15`)
await q('Réveils (pg_net)', `select status_code, timed_out, left(error_msg, 100) as erreur, count(*)::int as n, max(created) as dernier from net._http_response group by 1, 2, 3 order by max(created) desc limit 8`)
await q('Tâches planifiées', `select jobname, schedule, active from cron.job where command ilike '%push%' or command ilike '%wake%'`)
