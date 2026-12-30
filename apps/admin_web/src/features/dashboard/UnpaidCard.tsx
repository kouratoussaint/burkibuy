import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { money } from '../../ui/format'
import { Card, CardTitle, Pill } from '../../ui/ui'
import { type OrderStatus, STATUS_LABELS } from '../orders/ordersApi'
import { dm } from './dashboardApi'
import { getUnpaidOrders } from './unpaidApi'

const SHORT = 5

/**
 * Tableau de bord › Pas encore encaissées (lot 3, maquette L3-1) : les commandes déjà remises d'abord, en rouge ;
 * les autres seront payées à la livraison. Chaque ligne ouvre la commande pour encaisser.
 */
export function UnpaidCard() {
  const { permissions } = useSession()
  const allowed = permissions.has('stats.finance') || permissions.has('payments.record')
  const [all, setAll] = useState(false)
  const q = useQuery({ queryKey: ['unpaid_orders'], queryFn: () => getUnpaidOrders(100), enabled: allowed })
  if (!allowed) return null
  const d = q.data
  const rows = all ? (d?.items ?? []) : (d?.items ?? []).slice(0, SHORT)
  return (
    <Card>
      <CardTitle
        right={
          d && d.count > SHORT ? (
            <button type="button" className="v3-link" aria-expanded={all} onClick={() => setAll(!all)}>
              {all ? 'Moins' : `Les ${d.count}`}, {money(d.total_fcfa)}
            </button>
          ) : (
            d && d.count > 0 && <b>{money(d.total_fcfa)}</b>
          )
        }
      >
        Pas encore encaissées
      </CardTitle>
      {q.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {q.error.message}
        </p>
      )}
      {d && d.count === 0 && <p className="v3-hint">Toutes les commandes sont encaissées.</p>}
      <div className="wn-list">
        {rows.map((r) => (
          <Link key={r.id} to={`/commandes/${r.id}`} className="wn-line">
            <span className="v3-grow">
              <b>{r.customer}</b>
              <small>
                {r.number}, {(STATUS_LABELS[r.status as OrderStatus] ?? r.status).toLowerCase()}, du {dm(r.created_at.slice(0, 10))}
              </small>
            </span>
            <b className="wn-amount">{money(r.balance_fcfa)}</b>
            {r.handed_over ? <Pill tone="bad">Remise, pas payée</Pill> : <Pill tone="info">À la livraison</Pill>}
          </Link>
        ))}
      </div>
      {all && d && d.count > d.items.length && <p className="v3-hint">Les {d.items.length} premières sont affichées.</p>}
    </Card>
  )
}
