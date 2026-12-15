// Vérifications après migration (lot 9.1/9.2), lancées par le workflow « deploy » sur la base distante via l'API
// de gestion Supabase (requêtes en lecture seule). Échec du déploiement si un invariant n'est pas tenu.
const ref = process.env.SUPABASE_PROJECT_REF
const token = process.env.SUPABASE_ACCESS_TOKEN
if (!ref || !token) throw new Error('SUPABASE_PROJECT_REF et SUPABASE_ACCESS_TOKEN sont requis.')

async function query(sql) {
  const res = await fetch(`https://api.supabase.com/v1/projects/${ref}/database/query`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: sql, read_only: true }),
  })
  if (!res.ok) throw new Error(`Requête refusée (${res.status}) : ${(await res.text()).slice(0, 300)}`)
  return res.json()
}

const checks = [
  {
    name: 'RLS activé sur toutes les tables du schéma public',
    sql: "select count(*)::int as n from pg_tables where schemaname = 'public' and not rowsecurity",
    ok: (r) => r[0].n === 0,
  },
  {
    name: 'Fonctions SECURITY DEFINER à search_path figé',
    sql: `select count(*)::int as n from pg_proc p join pg_namespace s on s.oid = p.pronamespace
          where s.nspname in ('public', 'private') and p.prosecdef
            and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')`,
    ok: (r) => r[0].n === 0,
  },
  {
    name: 'Suppression de compte : la fonction peut effacer un compte (auth.users)',
    sql: `select coalesce(bool_and(has_table_privilege(p.proowner, 'auth.users', 'DELETE')), false) as ok
          from pg_proc p where p.proname = 'delete_my_account'`,
    ok: (r) => r[0].ok === true,
  },
]

let failed = 0
for (const c of checks) {
  const rows = await query(c.sql)
  const ok = c.ok(rows)
  console.log(`${ok ? '✓' : '✗'} ${c.name}`)
  if (!ok) {
    failed++
    console.log(`  Résultat : ${JSON.stringify(rows)}`)
  }
}
if (failed) {
  console.log(`::error::${failed} vérification(s) en échec`)
  process.exit(1)
}
