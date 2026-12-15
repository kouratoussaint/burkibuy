import { Navigate, NavLink, Outlet } from 'react-router'
import { useSession } from './session-context'
import { usePersonalizationEnabled } from '../lib/features'
import { visibleNavItems } from './navigation'
import logoUrl from '../assets/brand/logo.png'

/**
 * Mise en page de l'admin (maquette 10) : barre latérale sombre filtrée par
 * permissions. Un compte sans aucune permission n'a pas accès à l'admin.
 */
export function AdminLayout() {
  const { session, loading, permissions, permissionsLoading, signOut } = useSession()
  const personalization = usePersonalizationEnabled()

  if (loading || permissionsLoading) return <p className="mm-center">Chargement…</p>
  if (!session) return <Navigate to="/connexion" replace />
  if (permissions.size === 0) {
    return (
      <main className="mm-center mm-stack">
        <h1>Accès réservé à l'équipe</h1>
        <p>Ce compte n'a aucun rôle d'administration. Contactez un super administrateur.</p>
        <button type="button" className="mm-button mm-button--secondary" onClick={() => void signOut()}>
          Se déconnecter
        </button>
      </main>
    )
  }

  const items = visibleNavItems(permissions, { personalization })
  return (
    <div className="mm-shell">
      <aside className="mm-sidebar" aria-label="Navigation principale">
        <div className="mm-sidebar__brand">
          <span className="mm-logo-tile">
            <img src={logoUrl} alt="MON MOOD." className="mm-logo" height={72} />
          </span>
          <span className="mm-sidebar__product">Administration Web</span>
        </div>
        <nav>
          <ul>
            {items.map((item) => (
              <li key={item.path}>
                <NavLink to={item.path} end={item.path === '/'} className="mm-nav-link">
                  {item.label}
                </NavLink>
              </li>
            ))}
          </ul>
        </nav>
        <div className="mm-sidebar__footer">
          <span className="mm-muted">{session.user.email}</span>
          <button type="button" className="mm-button mm-button--ghost" onClick={() => void signOut()}>
            Se déconnecter
          </button>
        </div>
      </aside>
      <main className="mm-main">
        <Outlet />
      </main>
    </div>
  )
}
