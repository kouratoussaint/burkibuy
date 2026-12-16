import { useEffect, useState } from 'react'
import { Navigate, NavLink, Outlet, useLocation } from 'react-router'
import { useQuery } from '@tanstack/react-query'
import { useSession } from './session-context'
import { usePersonalizationEnabled } from '../lib/features'
import { groupedNavItems, navItemFor, visibleNavItems, type NavBadge } from './navigation'
import { CommandPalette } from './CommandPalette'
import { fetchConsoleHeader, fetchOverview, count } from '../features/v2/v2Api'
import { Avatar, Kbd } from '../ui/ui'
import { Icon } from '../ui/Icon'
import logoUrl from '../assets/brand/logo.png'

/**
 * Coque de la console Web v3 (maquettes W3 validées le 16/12/2026) : menu sombre groupé par métier avec compteurs
 * de travail, barre haute avec titre, recherche globale (Ctrl K) et déconnexion. Le menu est filtré par les
 * permissions renvoyées par le serveur ; un compte sans rôle n'a pas accès à la console.
 */
export function AdminLayout() {
  const { session, loading, permissions, permissionsLoading, signOut } = useSession()
  const personalization = usePersonalizationEnabled()
  const location = useLocation()
  const [paletteOpen, setPaletteOpen] = useState(false)
  // Le tiroir du menu (tablette) se referme dès qu'on change de page.
  const [menuAt, setMenuAt] = useState<string | null>(null)
  const menuOpen = menuAt === location.pathname
  const setMenuOpen = (open: boolean) => setMenuAt(open ? location.pathname : null)
  const staff = permissions.size > 0

  const overview = useQuery({
    queryKey: ['console_overview'],
    queryFn: fetchOverview,
    enabled: staff,
    refetchInterval: 60_000,
  })
  const header = useQuery({
    queryKey: ['console_header'],
    queryFn: fetchConsoleHeader,
    enabled: staff,
    refetchInterval: 120_000,
  })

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
  if (!staff) {
    return (
      <main className="mm-center mm-stack">
        <h1>Accès réservé à l'équipe</h1>
        <p>Ce compte n'a aucun rôle d'administration. Contactez un administrateur.</p>
        <button type="button" className="mm-button mm-button--secondary" onClick={() => void signOut()}>
          Se déconnecter
        </button>
      </main>
    )
  }

  const items = visibleNavItems(permissions, { personalization })
  const current = navItemFor(location.pathname)
  const badgeValue = (badge: NavBadge | undefined): number | null => {
    if (!badge) return null
    const n = badge === 'returns_open' ? (header.data?.returns_open ?? null) : count(overview.data, badge)
    return n && n > 0 ? n : null
  }
  const name = header.data?.name ?? session.user.email ?? ''
  const role = header.data?.roles?.join(' · ') ?? ''

  return (
    <div className={`v3-shell${menuOpen ? ' v3-shell--menu' : ''}`}>
      <aside className="v3-sidebar" aria-label="Navigation principale">
        <div className="v3-brand">
          <span className="v3-brand__logo">
            <img src={logoUrl} alt="MON MOOD." height={28} />
          </span>
          <span className="v3-brand__name">
            Console
            <br />
            <b>Boutique</b>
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
                      <NavLink to={item.path} className="v3-nav__link">
                        <Icon name={item.icon} />
                        <span className="v3-nav__label">{item.label}</span>
                        {n != null && (
                          <span className="v3-nav__badge" aria-label={`${n} à traiter`}>
                            {n}
                          </span>
                        )}
                      </NavLink>
                    </li>
                  )
                })}
              </ul>
            </div>
          ))}
        </nav>
        <div className="v3-me">
          <Avatar name={name} size={34} tint="#FF7A00" />
          <span className="v3-me__text">
            <b>{name}</b>
            <span>{role}</span>
          </span>
          <button
            type="button"
            className="v3-iconbtn v3-iconbtn--dark"
            onClick={() => void signOut()}
            title="Se déconnecter"
          >
            <Icon name="logout" label="Se déconnecter" />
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
          {/* Une nouvelle recherche globale (?q=) recharge la page ouverte avec ce texte. */}
          <Outlet key={new URLSearchParams(location.search).get('q') ?? ''} />
        </main>
      </div>
      {paletteOpen && <CommandPalette items={items} onClose={() => setPaletteOpen(false)} />}
    </div>
  )
}
