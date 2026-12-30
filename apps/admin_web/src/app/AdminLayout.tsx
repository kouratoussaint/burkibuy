import { Suspense, useEffect, useRef, useState } from 'react'
import { Link, Navigate, Outlet, useLocation } from 'react-router'
import { useQuery } from '@tanstack/react-query'
import { useSession } from './session-context'
import { useSignOut } from './SignOutDialog'
import { groupedNavItems, navItemFor, visibleNavItems, type NavBadge } from './navigation'
import { CommandPalette } from './CommandPalette'
import { supabase } from '../lib/supabase'
import { fetchConsoleHeader, fetchOverview, count } from '../features/v2/v2Api'
import { Avatar, Kbd } from '../ui/ui'
import { Icon } from '../ui/Icon'
import logoUrl from '../assets/brand/logo.png'
import { FxSettingsButton, FxToasts } from '../ui/FxLayer'
import { rememberSpace } from './space'
import '../styles/console.css'
import { showFx } from '../lib/fx'

/**
 * Coque de la console Web v3 (maquettes W3 validées le 16/12/2026) : menu sombre groupé par métier avec compteurs
 * de travail, barre haute avec titre, recherche globale (Ctrl K) et déconnexion. Le menu est filtré par les
 * permissions renvoyées par le serveur ; un compte sans rôle n'a pas accès à la console.
 */
export function AdminLayout() {
  const { session, loading, permissions, permissionsLoading } = useSession()
  const out = useSignOut()
  const location = useLocation()
  const [paletteOpen, setPaletteOpen] = useState(false)
  // Le tiroir du menu (tablette) se referme dès qu'on change de page.
  const [menuAt, setMenuAt] = useState<string | null>(null)
  const menuOpen = menuAt === location.pathname
  const setMenuOpen = (open: boolean) => setMenuAt(open ? location.pathname : null)
  const staff = permissions.size > 0
  useEffect(() => {
    if (staff) rememberSpace('console')
  }, [staff])

  const overview = useQuery({
    queryKey: ['console_overview'],
    queryFn: fetchOverview,
    enabled: staff,
    // Lot R3 : relevé toutes les 30 s, même onglet en arrière-plan, pour le carillon des nouvelles commandes.
    refetchInterval: 30_000,
    refetchIntervalInBackground: true,
  })
  const header = useQuery({
    queryKey: ['console_header'],
    queryFn: fetchConsoleHeader,
    enabled: staff,
    refetchInterval: 120_000,
  })
  // Réglage public : « sans délai de retour » ne doit jamais rester allumé par oubli (B79).
  const noDelay = useQuery({
    queryKey: ['setting', 'returns.no_delay'],
    queryFn: async () => {
      const { data } = await supabase.from('app_settings').select('value').eq('key', 'returns.no_delay').maybeSingle()
      return data?.value === true
    },
    staleTime: 60_000,
  })

  // Lot R3 : nouvelle commande ou nouvelle capture pendant que la console est ouverte → carillon et bandeau.
  const seen = useRef<{ at: string | null; proofs: number | null } | null>(null)
  useEffect(() => {
    const data = overview.data
    if (!data) return
    const recent = (Array.isArray(data.recent) ? data.recent : []) as {
      id: string
      number: string
      created_at: string
      customer: string
    }[]
    const latest = recent[0]?.created_at ?? null
    const proofs = count(data, 'proofs')
    const before = seen.current
    seen.current = { at: latest ?? before?.at ?? null, proofs }
    if (!before) return
    const fresh = recent.filter((o) => before.at == null || o.created_at > before.at)
    if (fresh.length > 0) {
      const o = fresh[0]!
      showFx(
        {
          kind: 'order',
          title: fresh.length > 1 ? `${fresh.length} nouvelles commandes` : `Nouvelle commande ${o.number}`,
          body: fresh.length > 1 ? fresh.map((f) => f.number).join(', ') : o.customer,
          to: fresh.length > 1 ? '/commandes' : `/commandes/${o.id}`,
        },
        'order',
      )
    } else if (proofs != null && before.proofs != null && proofs > before.proofs) {
      showFx(
        {
          kind: 'info',
          title: proofs - before.proofs > 1 ? 'Nouvelles captures à vérifier' : 'Nouvelle capture à vérifier',
          to: '/captures',
        },
        'tap',
      )
    }
  }, [overview.data])

  // Compteurs du menu : petit rebond quand un nombre augmente (état ajusté au rendu, sans effet).
  const counts: Partial<Record<NavBadge, number>> = {}
  for (const k of ['to_confirm', 'proofs', 'low_stock'] as const) {
    const n = count(overview.data, k)
    if (n != null) counts[k] = n
  }
  // Commandes : celles de BurkiBuy à confirmer, et celles que leur vendeur laisse sans réponse.
  const late = count(overview.data, 'late_sellers') ?? 0
  if (late > 0) counts.to_confirm = (counts.to_confirm ?? 0) + late
  for (const k of ['returns_open', 'reports_open', 'badges_pending', 'brands_pending', 'payouts_pending'] as const) {
    const n = header.data?.[k]
    if (n != null) counts[k] = n
  }
  const countsKey = JSON.stringify(counts)
  const [lastCounts, setLastCounts] = useState<{ key: string; values: typeof counts; up: ReadonlySet<string> }>({
    key: countsKey,
    values: counts,
    up: new Set(),
  })
  if (lastCounts.key !== countsKey) {
    const up = new Set<string>()
    for (const [k, n] of Object.entries(counts)) {
      const prev = lastCounts.values[k as NavBadge]
      if (prev != null && n > prev) up.add(k)
    }
    setLastCounts({ key: countsKey, values: counts, up })
  }
  const bumped = lastCounts.up

  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault()
        setPaletteOpen((open) => !open)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])

  if (loading || permissionsLoading) return <p className="mm-center">Chargement…</p>
  if (!session) return <Navigate to="/connexion" replace />
  // Un client n'a pas de console : il est sur le site.
  if (!staff) return <Navigate to="/" replace />

  const items = visibleNavItems(permissions)
  const current = navItemFor(location.pathname)
  const badgeValue = (badge: NavBadge | undefined): number | null => {
    if (!badge) return null
    const n = counts[badge]
    return n && n > 0 ? n : null
  }
  const name = header.data?.name ?? session.user.email ?? ''
  const role = header.data?.roles?.join(' · ') ?? ''

  return (
    <div className={`v3-shell${menuOpen ? ' v3-shell--menu' : ''}`}>
      <aside className="v3-sidebar" aria-label="Navigation principale">
        <div className="v3-brand">
          <span className="v3-brand__logo">
            <img src={logoUrl} alt="BurkiBuy" height={28} />
          </span>
          <span className="v3-brand__name">
            Console
            <br />
            <b>BurkiBuy</b>
          </span>
        </div>
        <nav className="v3-nav">
          {groupedNavItems(items).map(({ group, items: groupItems }) => (
            <div key={group} className="v3-nav__group">
              <span className="v3-nav__title">{group}</span>
              <ul>
                {groupItems.map((item) => {
                  const n = badgeValue(item.badge)
                  return (
                    <li key={item.path}>
                      <Link to={item.path} className={`v3-nav__link${item.path === current?.path ? ' active' : ''}`} aria-current={item.path === current?.path ? 'page' : undefined}>
                        <Icon name={item.icon} />
                        <span className="v3-nav__label">{item.label}</span>
                        {n != null && (
                          <span
                            key={`${item.path}-${n}`}
                            className={`v3-nav__badge${item.badge && bumped.has(item.badge) ? ' is-bump' : ''}`}
                            aria-label={`${n} à traiter`}
                          >
                            {n}
                          </span>
                        )}
                      </Link>
                    </li>
                  )
                })}
              </ul>
            </div>
          ))}
        </nav>
        <div className="v3-me">
          <Avatar name={name} size={34} tint="#306E35" />
          <span className="v3-me__text">
            <b>{name}</b>
            <span>{role}</span>
          </span>
        </div>
        {/* Sous la photo et le nom : trois icônes sur une ligne, leur nom au survol (demande du 30/12/2026 à 15:26, B99). */}
        {out.dialog}
        <div className="v3-me__actions">
          <Link to="/" className="v3-me__action" title="Voir le site" onClick={() => rememberSpace('site')}>
            <Icon name="eye" size={20} label="Voir le site" />
          </Link>
          <FxSettingsButton />
          <button type="button" className="v3-me__action" title="Se déconnecter" onClick={out.ask}>
            <Icon name="logout" size={20} label="Se déconnecter" />
          </button>
        </div>
      </aside>
      <button type="button" className="v3-scrim" aria-label="Fermer le menu" onClick={() => setMenuOpen(false)} />
      <div className="v3-body">
        <header className="v3-topbar">
          <button type="button" className="v3-iconbtn v3-menu-toggle" onClick={() => setMenuOpen(true)}>
            <Icon name="menu" label="Ouvrir le menu" />
          </button>
          <div className="v3-topbar__title">
            {current && <span className="v3-crumb">{current.group}</span>}
            <span className="v3-topbar__h">{current?.label ?? 'Console'}</span>
          </div>
          <button type="button" className="v3-search" onClick={() => setPaletteOpen(true)}>
            <Icon name="search" />
            <span>Commande, client, téléphone, article…</span>
            <Kbd>Ctrl K</Kbd>
          </button>
        </header>
        <main className="v3-content" id="contenu">
          {noDelay.data && (
            <p className="mm-banner mm-banner--warning" role="status" data-testid="no-delay-alert">
              Délai de retour désactivé (tests) : l’argent des vendeurs est disponible dès la livraison.
            </p>
          )}
          {/* Une nouvelle recherche globale (?q=) recharge la page ouverte avec ce texte. */}
          <Suspense fallback={<p>Chargement…</p>}>
            <Outlet key={new URLSearchParams(location.search).get('q') ?? ''} />
          </Suspense>
        </main>
      </div>
      <FxToasts />
      {paletteOpen && <CommandPalette items={items} onClose={() => setPaletteOpen(false)} />}
    </div>
  )
}
