import { useLocation } from 'react-router'
import { NAV_ITEMS } from '../../app/navigation'

/** Module prévu à un jalon ultérieur : aucune fausse donnée n'est affichée. */
export function PendingPage() {
  const { pathname } = useLocation()
  const item = NAV_ITEMS.find((i) => i.path === pathname)
  return (
    <section className="mm-stack">
      <h1>{item?.label ?? 'Module'}</h1>
      <p className="mm-muted">
        Ce module sera livré au jalon {item?.milestone ?? 'suivant'}. Aucune donnée de démonstration n'est affichée ici.
      </p>
    </section>
  )
}
