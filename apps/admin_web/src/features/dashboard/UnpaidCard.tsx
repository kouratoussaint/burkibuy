import { useQuery } from '@tanstack/react-query'
import { CustomerPeek, OrderPeek } from '../peek/Peek'
import { useState } from 'react'
import { Pill } from '../../ui/ui'
import { useSession } from '../../app/session-context'
import { Card, CardTitle, Chip } from '../../ui/ui'
import { money } from '../../ui/format'
import { type OrderStatus, STATUS_LABELS } from '../orders/ordersApi'
import { dm } from './dashboardApi'
import { getUnpaidOrders } from './unpaidApi'

/**
 * Tableau de bord › Pas encore encaissées : toutes les commandes non annulées dont le payé est inférieur au total,
 * les commandes déjà remises d'abord. Chaque ligne ouvre la commande pour encaisser.
 */
export function UnpaidCard() {
  const { permissions } = useSession()
  const allowed = permissions.has('stats.finance') || permissions.has('payments.record')
  const [onlyHanded, setOnlyHanded] = useState(false)
  const q = useQuery({ queryKey: ['unpaid_orders'], queryFn: () => getUnpaidOrders(100), enabled: allowed })
  if (!allowed) return null
  const d = q.data
  const rows = (d?.items ?? []).filter((r) => !onlyHanded || r.handed_over)
  return (
    <Card>
      <CardTitle icon="wallet" right={d ? <b>{money(d.total_fcfa)}</b> : undefined}>
        Pas encore encaissées{d ? ` (${d.count})` : ''}
      </CardTitle>
      {q.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {q.error.message}
        </p>
      )}
      {d && d.count === 0 && <p className="v3-hint">Toutes les commandes sont encaissées.</p>}
      {d && d.count > 0 && (
        <>
          <div className="v3-dash__unpaid-chips">
            <Chip active={!onlyHanded} onClick={() => setOnlyHanded(false)}>
              Toutes · {d.count}
            </Chip>
            <Chip active={onlyHanded} onClick={() => setOnlyHanded(true)}>
              Déjà remises · {d.handed_over_count}
            </Chip>
          </div>
          <table className="st-table v3-dash__unpaid">
            <thead>
              <tr>
                <th>Commande</th>
                <th>Client</th>
                <th>Étape</th>
                <th>Total</th>
                <th>Payé</th>
                <th>Reste</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id}>
                  <td>
                    <OrderPeek orderId={r.id} number={r.number} />
                    <small className="v3-hint"> · {dm(r.created_at.slice(0, 10))}</small>
                  </td>
                  <td>
                    <CustomerPeek name={r.customer} orderId={r.id} />
                  </td>
                  <td>
                    {/* Remise mais pas payée : en attente d'argent (ambre), pas un problème (rouge réservé). */}
                    <Pill tone={r.handed_over ? 'warn' : 'mute'} icon={r.handed_over ? 'hour' : 'box'}>
                      {STATUS_LABELS[r.status as OrderStatus] ?? r.status}
                    </Pill>
                  </td>
                  <td>{money(r.total_fcfa)}</td>
                  <td>{money(r.paid_fcfa)}</td>
                  <td>
                    <b>{money(r.balance_fcfa)}</b>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {d.count > d.items.length && (
            <p className="v3-hint">
              {d.items.length} commandes affichées sur {d.count} (les plus anciennes d’abord, les commandes déjà remises
              en tête).
            </p>
          )}
        </>
      )}
    </Card>
  )
}
