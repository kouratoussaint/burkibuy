// État de l'envoi des e-mails. RELANCE=1 réveille d'abord l'expéditeur, comme la base à chaque nouvel e-mail.
// Le dépôt est public : on n'affiche que des nombres, des oui/non et
// des codes de réponse. Jamais d'adresse, de clé, d'objet, de message d'erreur ni d'extrait de journal.
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

async function query(sql, readOnly = true) {
  const res = await fetch(`https://api.supabase.com/v1/projects/${ref}/database/query`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: sql, read_only: readOnly }),
  })
  if (!res.ok) throw new Error(`Lecture refusée (${res.status}).`)
  return res.json()
}

/** Seuls un nombre, un oui/non ou un état connu passent ; tout autre texte est remplacé. */
const states = ['pending', 'sent', 'failed', 'skipped', 'ok']
const safe = (v) =>
  v === null || typeof v === 'boolean' || Number.isFinite(Number(v)) || states.includes(v) || /^[0-9A-Z]{5}$/.test(v) ? String(v) : '(masqué)'
async function show(title, sql, readOnly = true) {
  console.log(`== ${title}`)
  try {
    const rows = await query(sql, readOnly)
    for (const r of rows) console.log(Object.entries(r).map(([k, v]) => `${k}=${safe(v)}`).join(' | '))
    if (!rows.length) console.log('(rien)')
  } catch {
    console.log('indisponible')
  }
}

if (process.env.RELANCE === '1') {
  // Même appel que private.wake_url, mais le code d'erreur est rendu au lieu d'être ignoré.
  // Trois appels : celui de la base avec le code d'erreur rendu, puis le même depuis un compte connecté (comme la console),
  // puis private.wake_url tel quel. « file » compte les appels mis en file par chacun.
  await show('Réveil', `
    begin;
    create or replace function pg_temp.mail_wake() returns text language plpgsql security definer set search_path = '' as $f$
    begin
      perform net.http_post(url := (select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url'), body := '{}'::jsonb,
        headers := jsonb_build_object('Content-Type', 'application/json', 'x-mm-wake', (select value from private.security_secrets where name = 'wake')));
      return 'ok';
    exception when others then return sqlstate;
    end $f$;
    create temp table t_wake (ordre int, resultat text, file int) on commit drop;
    grant all on t_wake to public;
    insert into t_wake select 1, pg_temp.mail_wake(), 0;
    update t_wake set file = (select count(*) from net.http_request_queue) where ordre = 1;
    set local role authenticated;
    insert into t_wake select 2, pg_temp.mail_wake(), 0;
    reset role;
    update t_wake set file = (select count(*) from net.http_request_queue) where ordre = 2;
    insert into t_wake select 3, coalesce(private.wake_url((select value #>> '{}' from public.app_settings where key = 'admin_email.sender_url'))::text, 'ok'), 0;
    update t_wake set resultat = 'ok', file = (select count(*) from net.http_request_queue) where ordre = 3;
    select * from t_wake order by ordre;
    `, false)
  await new Promise((r) => setTimeout(r, 15_000))
}

const set = (key) => `coalesce((select nullif(value #>> '{}', '') is not null from public.app_settings where key = '${key}'), false)`
await show('Réglages', `select ${set('admin_email.sender')} as expediteur, ${set('admin_email.sender_url')} as adresse_fonction,
  (select jsonb_array_length(value) from public.app_settings where key = 'admin_email.recipients') as destinataires,
  exists (select 1 from private.security_secrets where name = 'wake') as secret_reveil,
  exists (select 1 from pg_extension where extname = 'pg_net') as pg_net`)
for (const t of ['admin_email_outbox', 'client_email_outbox'])
  await show(`File ${t}`, `select status, attempts as essais, count(*)::int as nombre, count(last_error)::int as avec_erreur,
    max(substring(last_error from '^Brevo ([0-9]{3})'))::int as code_brevo,
    round(extract(epoch from now() - max(created_at)) / 60)::int as dernier_il_y_a_min
    from private.${t} group by 1, 2 order by 1, 2`)
await show('Réponses de la fonction', `select status_code as code, coalesce(timed_out, false) as delai_depasse,
  error_msg is not null as erreur_reseau, coalesce(content like '%"configured":true%', false) as configuree,
  coalesce(content like '%unauthorized%', false) as refusee, round(extract(epoch from now() - created) / 60)::int as il_y_a_min
  from net._http_response order by created desc limit 8`)
await show('Appels en attente', 'select count(*)::int as nombre from net.http_request_queue')
await show('Réveil par la base', `select
  exists (select 1 from pg_trigger where tgrelid = 'private.admin_email_outbox'::regclass and not tgisinternal and tgenabled <> 'D') as declencheur,
  (select pg_get_userbyid(proowner) = 'postgres' from pg_proc where oid = 'private.wake_url(text)'::regprocedure) as proprietaire_postgres,
  has_schema_privilege('postgres', 'net', 'usage') as acces_schema,
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'net' and proname = 'http_post') as fonctions_http_post,
  (select bool_and(has_function_privilege('postgres', p.oid, 'execute')) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'net' and proname = 'http_post') as droit_http_post,
  (select bool_and(prosecdef) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'net' and proname = 'http_post') as http_post_definer,
  has_table_privilege('postgres', 'net.http_request_queue', 'insert') as droit_file,
  (select count(*)::int from pg_stat_activity where backend_type like 'pg_net%') as processus_pg_net,
  (select (string_to_array(extversion, '.'))[2]::int from pg_extension where extname = 'pg_net') as version_mineure`)
