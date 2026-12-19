import { ExportMenu } from '../../ui/ExportMenu'
import { exportName } from '../../lib/exporter'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { fcfa, STATUS_LABELS, type OrderStatus } from '../orders/ordersApi'
import {
  ACTION_LABELS,
  dayLabel,
  type Delivery,
  listCouriers,
  listDeliveries,
  moveDelivery,
  setDelivery,
  setRouteOrder,
} from './deliveriesApi'
import { CustomerPeek, OrderPeek } from '../peek/Peek'
import { RouteEditor } from './RouteEditor'

const today = () => new Date().toISOString().slice(0, 10)

/** Administration → Livraisons (lot 8.2). */
export function DeliveriesPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const manager = permissions.has('orders.manage')
  const allowed = manager || permissions.has('deliveries.manage')
  const [all, setAll] = useState(false)
  const showAll = all && manager
  const list = useQuery({ queryKey: ['deliveries', showAll], queryFn: () => listDeliveries(showAll), enabled: allowed })
  const couriers = useQuery({ queryKey: ['couriers'], queryFn: listCouriers, enabled: manager })
  const [pending, setPending] = useState<{ d: Delivery; to: string } | null>(null)
  const [comment, setComment] = useState('')
  const [message, setMessage] = useState<string | null>(null)
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['deliveries'] })
  const move = useMutation({
    mutationFn: (v: { d: Delivery; to: string; comment: string | null }) => moveDelivery(v.d, v.to, v.comment),
    onSuccess: (_, v) => {
      setPending(null)
      setComment('')
      setMessage(`Commande ${v.d.number} : ${STATUS_LABELS[v.to as OrderStatus] ?? v.to}.`)
      return refresh()
    },
  })
  const canRoute = permissions.has('deliveries.manage')
  const [routing, setRouting] = useState(false)
  const route = useMutation({
    mutationFn: (ids: string[]) => setRouteOrder(ids),
    onSuccess: () => {
      setRouting(false)
      setMessage('Tournée enregistrée.')
      return refresh()
    },
  })
  const assign = useMutation({
    mutationFn: (v: { d: Delivery; courier: string | null; date: string | null }) =>
      setDelivery(v.d.id, v.courier, v.date),
    onSuccess: (_, v) => {
      setMessage(`Livraison de ${v.d.number} mise à jour.`)
      return refresh()
    },
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Livraisons ».
      </p>
    )
  }
  const error = list.error ?? move.error ?? assign.error ?? route.error
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Livraisons</h1>
        {list.data && list.data.length > 0 && (
          <ExportMenu
            load={() => ({
              title: 'Livraisons',
              subtitle: `${list.data?.length ?? 0} livraisons`,
              filename: exportName('livraisons'),
              totals: true,
              rows: list.data ?? [],
              columns: [
                { header: 'Commande', value: (d) => d.number, width: 13 },
                {
                  header: 'Date prévue',
                  value: (d) => (d.delivery_date ? d.delivery_date.split('-').reverse().join('/') : ''),
                  width: 12,
                },
                { header: 'Livreur', value: (d) => d.courier_name ?? 'À confier', width: 18 },
                { header: 'Client', value: (d) => d.customer_name ?? '', width: 20 },
                { header: 'Téléphone', value: (d) => d.contact_phone ?? '', width: 15 },
                {
                  header: 'Adresse',
                  value: (d) =>
                    ['city', 'district', 'landmark']
                      .map((k) => d.address?.[k])
                      .filter((v) => typeof v === 'string' && v)
                      .join(' · '),
                  width: 34,
                },
                { header: 'Articles', value: (d) => d.articles, width: 9 },
                { header: 'Montant (FCFA)', value: (d) => d.total_fcfa, money: true, width: 14 },
              ],
            })}
          />
        )}
      </header>
      {manager && (
        <div className="mm-row" role="group" aria-label="Livraisons affichées">
          {[
            { v: false, label: 'Mes livraisons' },
            { v: true, label: 'Toutes' },
          ].map((o) => (
            <button
              key={o.label}
              type="button"
              aria-pressed={all === o.v}
              className={all === o.v ? 'mm-button' : 'mm-button mm-button--secondary'}
              onClick={() => setAll(o.v)}
            >
              {o.label}
            </button>
          ))}
        </div>
      )}
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {list.data?.length === 0 && <p className="mm-tile">Aucune livraison à faire.</p>}
      {canRoute && !showAll && !routing && (list.data?.length ?? 0) > 1 && (
        <div className="mm-row">
          <button type="button" className="mm-button mm-button--secondary" onClick={() => setRouting(true)}>
            Ordonner ma tournée
          </button>
        </div>
      )}
      {routing && list.data && (
        <RouteEditor
          rows={list.data}
          busy={route.isPending}
          onSave={(ids) => route.mutate(ids)}
          onCancel={() => setRouting(false)}
        />
      )}
      {!routing &&
        list.data?.map((d) => {
        const a = (d.address ?? {}) as Record<string, string | undefined>
        return (
          <article key={d.id} className="mm-tile mm-stack" aria-label={`Livraison ${d.number}`}>
            <h2>
              {!showAll && d.route_position != null && <span className="mm-muted">{d.route_position}. </span>}
              <OrderPeek orderId={d.id} number={d.number} />{' '}
              <small className="mm-muted">— {STATUS_LABELS[d.status as OrderStatus] ?? d.status}</small>
            </h2>
            <p>
              <CustomerPeek name={d.customer_name ?? 'Client'} orderId={d.id} /> · {d.articles} article
              {d.articles > 1 ? 's' : ''} · {d.contact_phone ?? 'compte supprimé'}
            </p>
            <p>{[a.city, a.district, a.sector, a.landmark].filter(Boolean).join(' · ')}</p>
            <p>
              <strong>À encaisser : {fcfa(d.total_fcfa)}</strong>
              {' · '}
              {d.delivery_date ? `prévue le ${dayLabel(d.delivery_date)}` : 'date à fixer'}
              {showAll && ` · ${d.courier_name ? `livreur : ${d.courier_name}` : 'aucun livreur'}`}
            </p>
            {manager && (
              <div className="mm-row">
                <label className="mm-field">
                  <span>Livreur</span>
                  <select
                    className="mm-input"
                    value={d.courier_id ?? ''}
                    disabled={assign.isPending}
                    onChange={(e) => assign.mutate({ d, courier: e.target.value || null, date: d.delivery_date })}
                  >
                    <option value="">Aucun livreur</option>
                    {couriers.data?.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.name}
                      </option>
                    ))}
                  </select>
                </label>
                <label className="mm-field">
                  <span>Date prévue</span>
                  <input
                    className="mm-input"
                    type="date"
                    min={today()}
                    value={d.delivery_date ?? ''}
                    disabled={assign.isPending}
                    onChange={(e) => assign.mutate({ d, courier: d.courier_id, date: e.target.value || null })}
                  />
                </label>
              </div>
            )}
            {pending?.d.id === d.id ? (
              <div className="mm-stack">
                <label className="mm-field">
                  <span>{pending.to === 'delivered' ? 'Note (facultatif)' : 'Motif'}</span>
                  <input
                    className="mm-input"
                    value={comment}
                    maxLength={500}
                    onChange={(e) => setComment(e.target.value)}
                  />
                </label>
                <div className="mm-row">
                  <button
                    type="button"
                    className="mm-button"
                    disabled={move.isPending || (pending.to !== 'delivered' && !comment.trim())}
                    onClick={() => move.mutate({ d, to: pending.to, comment: comment.trim() || null })}
                  >
                    Valider : {ACTION_LABELS[pending.to]}
                  </button>
                  <button type="button" className="mm-button mm-button--ghost" onClick={() => setPending(null)}>
                    Retour
                  </button>
                </div>
              </div>
            ) : (
              <div className="mm-row">
                {d.transitions
                  .filter((t) => t.to_status !== 'cancelled')
                  .map((t) => (
                    <button
                      key={t.to_status}
                      type="button"
                      className="mm-button mm-button--secondary"
                      disabled={move.isPending}
                      onClick={() =>
                        t.to_status === 'out_for_delivery'
                          ? move.mutate({ d, to: t.to_status, comment: null })
                          : (setComment(''), setPending({ d, to: t.to_status }))
                      }
                    >
                      {ACTION_LABELS[t.to_status] ?? t.to_status}
                    </button>
                  ))}
              </div>
            )}
          </article>
        )
      })}
    </section>
  )
}
