// Lecture seule : comptes et oui/non, ni nom de personne, ni adresse.
const { SUPABASE_PROJECT_REF: ref, SUPABASE_ACCESS_TOKEN: token } = process.env
const q = async (label, query) => {
  const res = await fetch(`https://api.supabase.com/v1/projects/${ref}/database/query`, { method: 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ query, read_only: true }) })
  console.log(`--- ${label}`)
  if (!res.ok) return console.log(`refusé (${res.status})`)
  for (const r of await res.json()) console.log(JSON.stringify(r))
}
await q('Boutiques', `select row_number() over (order by s.created_at) as n, s.is_platform as officielle, s.status, s.owner_id is null as sans_proprietaire, exists (select 1 from public.user_roles u where u.user_id = s.owner_id) as proprietaire_equipe from public.shops s limit 20`)
await q('Administrateurs', `select count(distinct u.user_id)::int as n, count(distinct u.user_id) filter (where exists (select 1 from public.shops s where s.owner_id = u.user_id and s.status <> 'closed'))::int as avec_boutique from public.user_roles u join public.role_permissions rp on rp.role_id = u.role_id where rp.permission_code = 'users.manage'`)
await q('Fonction', `select pg_get_functiondef('public.my_shop()'::regprocedure) like '%s.owner_id = (select auth.uid())%' as proprietaire_seulement`)
