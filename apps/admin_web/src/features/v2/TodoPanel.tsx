import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router'
import { count, fetchOverview, fcfa } from './v2Api'

const TASKS = [
  { key: 'to_confirm', label: 'À confirmer', to: '/commandes?statut=received' },
  { key: 'to_prepare', label: 'À préparer', to: '/commandes?statut=approved' },
  { key: 'ready', label: 'Prêtes', to: '/commandes' },
  { key: 'unassigned', label: 'Sans livreur', to: '/livraisons' },
  { key: 'proofs', label: 'Captures à vérifier', to: '/captures' },
  { key: 'low_stock', label: 'Stock bas', to: '/catalogue' },
] as const

/** « À traiter » et montants du jour (lot 10.8), comme l'accueil de la console Android. */
export function TodoPanel() {
  const overview = useQuery({ queryKey: ['console-overview'], queryFn: fetchOverview })
  const o = overview.data
  const tasks = TASKS.filter((t) => count(o, t.key) !== null)
  const cashed = count(o, 'cashed_today')
  if (!o) return null
  return (
    <section className="mm-stack" aria-label="À traiter">
      <h2>À traiter</h2>
      <div className="mm-kpis">
        {cashed !== null && (
          <div className="mm-kpi">
            <span className="mm-muted">Encaissé aujourd’hui</span>
            <strong>{fcfa(cashed)}</strong>
          </div>
        )}
        {tasks.map((t) => (
          <Link key={t.key} to={t.to} className="mm-kpi">
            <span className="mm-muted">{t.label}</span>
            <strong>{count(o, t.key)}</strong>
          </Link>
        ))}
      </div>
    </section>
  )
}
