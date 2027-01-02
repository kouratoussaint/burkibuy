import { directionsUrl, toPlace } from '../../ui/place/place'
import { Voice } from '../../ui/place/Voice'
import { fold } from '../../lib/fold'
import { ExportMenu } from '../../ui/ExportMenu'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useMemo, useState } from 'react'
import { ConfirmDialog, DataList, type FilterValue, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { facet, groupRows } from '../../ui/list/spec'
import { useSelection } from '../../ui/list/useSelection'
import { money } from '../../ui/format'
import { LoadError } from '../../ui/LoadError'
import { Chip } from '../../ui/ui'
import { useSession } from '../../app/session-context'
import { actionLabel, STATUS_LABELS, type OrderStatus } from '../orders/ordersApi'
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

const GROUPS = [
  { id: 'courier', label: 'Livreur' },
  { id: 'city', label: 'Ville' },
  { id: 'date', label: 'Date prévue' },
  { id: 'status', label: 'Étape' },
  { id: 'none', label: 'Aucun' },
]
const SORTS = [
  { id: 'route', label: 'Ordre de la tournée' },
  { id: 'date', label: 'Date prévue' },
  { id: 'city', label: 'Adresse' },
] as const
const part = (d: Delivery, k: string) => {
  const v = d.address?.[k]
  return typeof v === 'string' ? v : ''
}
const cityOf = (d: Delivery) => part(d, 'city')
const place = (d: Delivery) =>
  ['city', 'district', 'sector', 'landmark']
    .map((k) => part(d, k))
    .filter(Boolean)
    .join(', ')
const stepOf = (d: Delivery) => STATUS_LABELS[d.status as OrderStatus] ?? d.status
const GROUP_BY: Record<string, ((d: Delivery) => { id: string; label: string }) | null> = {
  courier: (d) => ({ id: d.courier_id ?? '', label: d.courier_name ?? 'À confier' }),
  city: (d) => ({ id: cityOf(d), label: cityOf(d) || 'Sans ville' }),
  date: (d) => ({ id: d.delivery_date ?? '', label: d.delivery_date ? dayLabel(d.delivery_date) : 'Date à fixer' }),
  status: (d) => ({ id: d.status, label: stepOf(d) }),
  none: null,
}
const idOf = (d: Delivery) => d.id
const plural = (n: number) => `${n} livraison${n > 1 ? 's' : ''}`
const NONE: Delivery[] = []

/** Administration → Livraisons (lot 8.2) : par livreur, tris, filtres et sélection (lot 2). */
export function DeliveriesPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const manager = permissions.has('orders.manage')
  const allowed = manager || permissions.has('deliveries.manage')
  // Un responsable voit d'abord tout ce qui est à livrer.
  const [all, setAll] = useState(true)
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

  const items = list.data ?? NONE
  const [search, setSearch] = useState('')
  const [group, setGroup] = useState('courier')
  const [sort, setSort] = useState('route')
  const [chosen, setChosen] = useState<FilterValue>({})
  const [editing, setEditing] = useState<string | null>(null)
  const [courierFor, setCourierFor] = useState(false)
  const [courier, setCourier] = useState('')
  // « Mes livraisons » n'a qu'un livreur : la tournée reste d'un seul tenant.
  const by = !showAll && group === 'courier' ? 'none' : group
  const rows = useMemo(() => {
    const text = fold(search.trim())
    const digits = search.replace(/\D/g, '')
    const keep = (k: string, v: string) => (chosen[k]?.length ? chosen[k].includes(v) : true)
    const out = items.filter(
      (d) =>
        (!text || fold(`${d.number} ${d.customer_name ?? ''} ${place(d)}`).includes(text) || (digits.length > 3 && (d.contact_phone ?? '').includes(digits))) &&
        keep('city', cityOf(d)) &&
        keep('status', d.status) &&
        keep('courier', d.courier_id ?? ''),
    )
    if (sort === 'date') out.sort((a, b) => (a.delivery_date ?? '9').localeCompare(b.delivery_date ?? '9'))
    if (sort === 'city') out.sort((a, b) => place(a).localeCompare(place(b), 'fr'))
    return out
  }, [items, search, chosen, sort])
  const groups = useMemo(() => groupRows(rows, GROUP_BY[by] ?? null), [rows, by])
  const sel = useSelection(rows, idOf)
  const many = useMutation({
    mutationFn: async () => {
      for (const d of sel.picked) await setDelivery(d.id, courier, d.delivery_date)
      return sel.picked.length
    },
    onSuccess: (n) => {
      setCourierFor(false)
      setCourier('')
      sel.clear()
      setMessage(`${plural(n)} confiée${n > 1 ? 's' : ''}.`)
    },
    onSettled: refresh,
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Livraisons ».
      </p>
    )
  }
  const error = move.error ?? assign.error ?? route.error ?? many.error
  const spec = (items: Delivery[]): ExportSpec<Delivery> => ({
    title: 'Livraisons',
    subtitle: plural(items.length),
    filename: exportName('livraisons'),
    totals: true,
    rows: items,
    columns: [
      { header: 'Commande', value: (d) => d.number, width: 13 },
      { header: 'Date prévue', value: (d) => (d.delivery_date ? dayLabel(d.delivery_date) : ''), width: 12 },
      { header: 'Livreur', value: (d) => d.courier_name ?? 'À confier', width: 18 },
      { header: 'Client', value: (d) => d.customer_name ?? '', width: 20 },
      { header: 'Téléphone', value: (d) => d.contact_phone ?? '', width: 15 },
      { header: 'Adresse', value: (d) => place(d), width: 34 },
      { header: 'Articles', value: (d) => d.articles, width: 9 },
      { header: 'Montant (FCFA)', value: (d) => d.total_fcfa, money: true, width: 14 },
    ],
  })
  return (
    <section className="v3-page ls-page">
      <h1 className="v3-sr">Livraisons</h1>
      <div className="ls-top">
        {manager &&
          [
            { v: true, label: 'Toutes' },
            { v: false, label: 'Mes livraisons' },
          ].map((o) => (
            <Chip
              key={o.label}
              active={all === o.v}
              onClick={() => {
                setAll(o.v)
                sel.clear()
              }}
            >
              {o.label}
            </Chip>
          ))}
        <span className="v3-grow" />
        {canRoute && !showAll && !routing && items.length > 1 && (
          <button type="button" className="v3-btn" onClick={() => setRouting(true)}>
            Ordonner ma tournée
          </button>
        )}
        {items.length > 0 && <ExportMenu compact load={() => spec(rows)} />}
      </div>
      {!routing && (
        <ListBar
          search={{ placeholder: 'Commande, client, téléphone ou quartier', value: search, onChange: setSearch }}
          group={{ value: group, options: showAll ? GROUPS : GROUPS.filter((g) => g.id !== 'courier'), onChange: setGroup }}
          sort={{ value: sort, options: SORTS, onChange: setSort }}
          filters={{
            value: chosen,
            onChange: setChosen,
            sections: [
              { id: 'city', label: 'Ville', options: facet(items, (d) => (cityOf(d) ? { id: cityOf(d), label: cityOf(d) } : null)) },
              { id: 'status', label: 'Étape', options: facet(items, (d) => ({ id: d.status, label: stepOf(d) })) },
              ...(showAll
                ? [{ id: 'courier', label: 'Livreur', options: facet(items, (d) => ({ id: d.courier_id ?? '', label: d.courier_name ?? 'À confier' })) }]
                : []),
            ],
          }}
          total={list.data && plural(rows.length)}
          result={`Voir ${plural(rows.length)}`}
          onSelectAll={rows.length ? sel.toggleAll : undefined}
        />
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
      {list.isError && <LoadError error={list.error} retry={() => void list.refetch()} what="les livraisons" />}
      {list.data && rows.length === 0 && <p className="ls-empty">{items.length ? 'Aucune livraison ne correspond.' : 'Aucune livraison à faire.'}</p>}
      {routing && list.data && (
        <RouteEditor rows={list.data} busy={route.isPending} onSave={(ids) => route.mutate(ids)} onCancel={() => setRouting(false)} />
      )}
      {!routing && (
        <DataList
          label="Livraisons"
          groups={groups}
          grouped={by !== 'none'}
          expandAll={Boolean(search.trim())}
          idOf={idOf}
          nameOf={(d) => d.number}
          selection={sel}
          groupInfo={(g) => ({ count: plural(g.rows.length), total: money(g.rows.reduce((a, d) => a + d.total_fcfa, 0)) })}
          actionsWidth="236px"
          columns={[
            {
              id: 'number',
              head: 'Commande',
              width: '150px',
              cell: (d) => (
                <>
                  {!showAll && d.route_position != null && <span className="mm-muted">{d.route_position}. </span>}
                  <OrderPeek orderId={d.id} number={d.number} />
                  <small>{stepOf(d)}</small>
                </>
              ),
            },
            {
              id: 'customer',
              head: 'Client',
              width: 'minmax(0, 1fr)',
              cell: (d) => (
                <>
                  <CustomerPeek name={d.customer_name ?? 'Client'} orderId={d.id} />
                  <small>{d.contact_phone ?? 'Compte supprimé'}</small>
                </>
              ),
            },
            { id: 'place', head: 'Adresse', width: 'minmax(0, 1.2fr)', cell: (d) => <Where d={d} /> },
            {
              id: 'plan',
              head: 'Prévue',
              width: 'minmax(0, 0.9fr)',
              cell: (d) => (
                <>
                  {d.delivery_date ? dayLabel(d.delivery_date) : 'Date à fixer'}
                  {showAll && <small>{d.courier_name ?? 'Aucun livreur'}</small>}
                </>
              ),
            },
            {
              id: 'amount',
              head: 'À encaisser',
              width: '110px',
              num: true,
              cell: (d) => (
                <>
                  <b>{money(d.total_fcfa)}</b>
                  <small>
                    {d.articles} article{d.articles > 1 ? 's' : ''}
                  </small>
                </>
              ),
            },
          ]}
          actions={(d) => (
            <>
              {pending?.d.id !== d.id &&
                d.transitions
                  .filter((t) => t.to_status !== 'cancelled')
                  .map((t) => (
                    <button
                      key={t.to_status}
                      type="button"
                      className={`v3-btn v3-btn--sm${t.to_status === 'out_for_delivery' || t.to_status === 'delivered' ? ' v3-btn--primary' : ''}`}
                      disabled={move.isPending}
                      onClick={() =>
                        t.to_status === 'out_for_delivery'
                          ? move.mutate({ d, to: t.to_status, comment: null })
                          : (setComment(''), setPending({ d, to: t.to_status }))
                      }
                    >
                      {ACTION_LABELS[t.to_status] ?? actionLabel(t.to_status as OrderStatus)}
                    </button>
                  ))}
              {manager && <IconAction kind="edit" label="Livreur et date" name={d.number} onClick={() => setEditing(editing === d.id ? null : d.id)} />}
            </>
          )}
          extra={(d) =>
            (editing === d.id || pending?.d.id === d.id) && (
              <div className="ls-extra mm-stack">
                {editing === d.id && (
                  <>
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
                  </>
                )}
                {pending?.d.id === d.id && (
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
                )}
              </div>
            )
          }
        />
      )}
      <SelectionBar
        count={routing ? 0 : sel.picked.length}
        label={plural(sel.picked.length)}
        onClear={sel.clear}
        spec={() => spec(sel.picked)}
        actions={manager ? [{ kind: 'courier', onClick: () => setCourierFor(true) }] : []}
      />
      {courierFor && (
        <ConfirmDialog
          title={`Confier ${plural(sel.picked.length)}`}
          confirm="Confier"
          busy={many.isPending}
          disabled={!courier}
          error={many.error}
          onConfirm={() => many.mutate()}
          onClose={() => setCourierFor(false)}
        >
          <label className="mm-field">
            <span>Livreur</span>
            <select className="mm-input" value={courier} onChange={(e) => setCourier(e.target.value)}>
              <option value="">Choisir le livreur</option>
              {couriers.data?.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
        </ConfirmDialog>
      )}
    </section>
  )
}

/** Adresse, avec l'itinéraire et le repère vocal laissés par le client. */
function Where({ d }: { d: Delivery }) {
  const p = toPlace(d.address)
  return (
    <span className="dl-where">
      {place(d)}
      {p.lat != null && p.lng != null && (
        <a href={directionsUrl(p.lat, p.lng)} target="_blank" rel="noreferrer">
          Itinéraire
        </a>
      )}
      {p.voice && <Voice place={p} />}
    </span>
  )
}
