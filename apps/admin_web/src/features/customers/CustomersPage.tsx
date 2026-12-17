import { CustomerEmails } from './CustomerEmails'
import { CustomerNotes } from './CustomerNotes'
import { CustomerLoyalty, LoyaltyChip } from './CustomerLoyalty'
import { useOrderPoints } from './loyaltyHooks'
import { ExportMenu } from '../../ui/ExportMenu'
import { exportName } from '../../lib/exporter'
import { Avatar } from '../../ui/ui'
import { Icon } from '../../ui/Icon'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { fcfa, type OrderStatus, STATUS_LABELS } from '../orders/ordersApi'
import {
  type CustomerSort,
  day,
  getCustomer,
  listCustomers,
  PAGE_SIZE,
  setCustomerStatus,
  SORT_LABELS,
  type CustomerRow,
} from './customersApi'

const statusLabel = (s: string) => STATUS_LABELS[s as OrderStatus] ?? s

/** Clients (lot 8.4) : liste avec recherche et tri, fiche avec indicateurs, adresses, commandes et statut. */
export function CustomersPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('customers.read')
  const [params, setParams] = useSearchParams()
  const selected = params.get('client')
  // Recherche globale (Ctrl K) : /clients?q=…
  const [search, setSearch] = useState(() => params.get('q') ?? '')
  const [query, setQuery] = useState(() => params.get('q') ?? '')
  const [sort, setSort] = useState<CustomerSort>('recent')
  const [page, setPage] = useState(0)
  const list = useQuery({
    queryKey: ['customers', query, sort, page],
    queryFn: () => listCustomers(query, sort, page),
    enabled: allowed,
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Clients ».
      </p>
    )
  }
  const total = list.data?.total ?? 0
  return (
    <section className={`mm-stack${selected ? ' v3-split' : ''}`}>
      <header className="mm-page-header">
        <h1>Clients</h1>
        <ExportMenu
          load={async () => {
            const rows: CustomerRow[] = []
            for (let pg = 0; pg < 40; pg++) {
              const part = await listCustomers(query, sort, pg)
              rows.push(...part.items)
              if (rows.length >= part.total || part.items.length === 0) break
            }
            return {
              title: 'Clients',
              subtitle: query ? `recherche « ${query} »` : `${rows.length} clients`,
              filename: exportName('clients'),
              totals: true,
              rows,
              columns: [
                { header: 'Client', value: (c) => c.name ?? c.email ?? '', width: 24 },
                { header: 'WhatsApp', value: (c) => c.whatsapp ?? '', width: 16 },
                { header: 'E-mail', value: (c) => c.email ?? '', width: 26 },
                {
                  header: 'Client depuis',
                  value: (c) =>
                    ((iso: string | null) => (iso ? new Date(iso).toLocaleDateString('fr-FR') : ''))(c.created_at),
                  width: 13,
                },
                { header: 'Commandes', value: (c) => c.orders_count, width: 11 },
                { header: 'Commandé (FCFA)', value: (c) => c.ordered_fcfa, money: true, width: 16 },
                { header: 'Encaissé (FCFA)', value: (c) => c.paid_fcfa, money: true, width: 16 },
                { header: 'Reste (FCFA)', value: (c) => c.balance_fcfa, money: true, width: 14 },
                {
                  header: 'Dernière commande',
                  value: (c) =>
                    ((iso: string | null) => (iso ? new Date(iso).toLocaleDateString('fr-FR') : ''))(c.last_order_at),
                  width: 16,
                },
              ],
            }
          }}
        />
      </header>
      <form
        className="mm-row"
        onSubmit={(e) => {
          e.preventDefault()
          setPage(0)
          setQuery(search.trim())
        }}
      >
        <input
          className="mm-input"
          aria-label="Rechercher un client"
          placeholder="Nom, e-mail, WhatsApp ou n° de commande"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <button type="submit" className="mm-button">
          Rechercher
        </button>
        <label className="mm-field">
          <span>Trier par</span>
          <select
            className="mm-input"
            value={sort}
            onChange={(e) => {
              setPage(0)
              setSort(e.target.value as CustomerSort)
            }}
          >
            {Object.entries(SORT_LABELS).map(([k, l]) => (
              <option key={k} value={k}>
                {l}
              </option>
            ))}
          </select>
        </label>
      </form>
      {list.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {list.error.message}
        </p>
      )}
      {list.data && (
        <p className="mm-muted">
          {total} client{total > 1 ? 's' : ''}
        </p>
      )}
      {list.data && (
        <div className={`mm-tile mm-table-wrap${selected ? ' v3-split__list' : ''}`}>
          <table className="mm-table">
            <thead>
              <tr>
                <th>Client</th>
                <th>WhatsApp</th>
                <th>Commandes</th>
                <th>Commandé</th>
                <th>Reste à payer</th>
                <th>Dernière commande</th>
              </tr>
            </thead>
            <tbody>
              {list.data.items.map((c) => (
                <tr
                  key={c.id}
                  aria-selected={c.id === selected}
                  onClick={() => setParams({ client: c.id })}
                  style={{ cursor: 'pointer' }}
                >
                  <td>
                    <span className="v3-cell-person">
                      <Avatar name={c.name ?? c.email} size={32} />
                      <span>
                        <b>{c.name ?? c.email ?? 'Client sans nom'}</b>{' '}
                        {c.status === 'suspended' && <span className="mm-badge mm-badge--error">Suspendu</span>}
                      </span>
                    </span>
                  </td>
                  <td>{c.whatsapp ?? '—'}</td>
                  <td>{c.orders_count}</td>
                  <td>{fcfa(c.ordered_fcfa)}</td>
                  <td>{c.balance_fcfa > 0 ? fcfa(c.balance_fcfa) : '—'}</td>
                  <td>{c.last_order_at ? day(c.last_order_at) : '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {list.data && total > PAGE_SIZE && (
        <div className="mm-row">
          <button
            type="button"
            className="mm-button mm-button--ghost"
            disabled={page === 0}
            onClick={() => setPage(page - 1)}
          >
            Précédents
          </button>
          <span className="mm-muted">
            Page {page + 1} / {Math.ceil(total / PAGE_SIZE)}
          </span>
          <button
            type="button"
            className="mm-button mm-button--ghost"
            disabled={(page + 1) * PAGE_SIZE >= total}
            onClick={() => setPage(page + 1)}
          >
            Suivants
          </button>
        </div>
      )}
      {selected && (
        <aside className="v3-split__panel" aria-label="Fiche client">
          <button type="button" className="v3-iconbtn v3-split__close" onClick={() => setParams({})}>
            <Icon name="x" label="Fermer la fiche" />
          </button>
          <CustomerPanel key={selected} id={selected} />
        </aside>
      )}
    </section>
  )
}

function CustomerPanel(props: { id: string }) {
  const queryClient = useQueryClient()
  const customer = useQuery({ queryKey: ['customer', props.id], queryFn: () => getCustomer(props.id) })
  const [confirming, setConfirming] = useState(false)
  const orderPoints = useOrderPoints(props.id)
  const status = useMutation({
    mutationFn: (suspend: boolean) => setCustomerStatus(props.id, suspend),
    onSuccess: async () => {
      setConfirming(false)
      await queryClient.invalidateQueries({ queryKey: ['customer', props.id] })
      await queryClient.invalidateQueries({ queryKey: ['customers'] })
    },
  })

  if (customer.error) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {customer.error.message}
      </p>
    )
  }
  const c = customer.data
  if (!c) return <p>Chargement…</p>
  const s = c.stats
  const suspended = c.status === 'suspended'
  return (
    <div className="mm-tile mm-stack" aria-label={`Fiche de ${c.name ?? c.email ?? 'client'}`}>
      <h2>
        {c.name ?? c.email ?? 'Client sans nom'}{' '}
        {suspended && <span className="mm-badge mm-badge--error">Suspendu</span>} <LoyaltyChip userId={props.id} />
        {(c.notes_count ?? 0) > 0 && (
          <span className="ec-pill ec-pill--warn">
            {c.notes_count} note{(c.notes_count ?? 0) > 1 ? 's' : ''}
          </span>
        )}
      </h2>
      <p className="mm-muted">
        {[
          c.email,
          c.whatsapp,
          `inscrit le ${day(c.created_at)}`,
          !c.profile_completed && 'profil incomplet',
          c.is_staff && 'membre de l’équipe',
        ]
          .filter(Boolean)
          .join(' · ')}
      </p>
      {c.whatsapp && (
        <p>
          <a href={`https://wa.me/${c.whatsapp.replace('+', '')}`} target="_blank" rel="noreferrer">
            Écrire sur WhatsApp
          </a>
        </p>
      )}
      {status.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {status.error.message}
        </p>
      )}
      <h3>En chiffres</h3>
      <dl className="mm-stats">
        <dt>Commandes</dt>
        <dd>
          {s.orders_count}
          {s.cancelled_count > 0 && ` (dont ${s.cancelled_count} annulée${s.cancelled_count > 1 ? 's' : ''})`}
        </dd>
        <dt>Montant commandé</dt>
        <dd>{fcfa(s.ordered_fcfa)}</dd>
        <dt>Montant encaissé</dt>
        <dd>{fcfa(s.paid_fcfa)}</dd>
        <dt>Reste à payer</dt>
        <dd>
          <strong>{fcfa(s.balance_fcfa)}</strong>
        </dd>
        <dt>Avis publiés</dt>
        <dd>{c.reviews_count}</dd>
      </dl>
      <p className="mm-muted">
        Montant commandé : commandes non annulées. Reste à payer : commandé non encore encaissé.
      </p>
      <CustomerNotes userId={props.id} />
      <CustomerLoyalty userId={props.id} />
      <CustomerEmails userId={props.id} />
      <h3>Adresses</h3>
      {c.addresses.length === 0 ? (
        <p className="mm-muted">Aucune adresse enregistrée.</p>
      ) : (
        <ul>
          {c.addresses.map((a) => (
            <li key={a.id}>
              {[
                a.label,
                a.city,
                a.district,
                a.sector && `secteur ${a.sector}`,
                a.landmark,
                a.phone,
                a.is_default && 'par défaut',
              ]
                .filter(Boolean)
                .join(' · ')}
            </li>
          ))}
        </ul>
      )}
      <h3>Commandes</h3>
      {c.orders.length === 0 ? (
        <p className="mm-muted">Aucune commande.</p>
      ) : (
        <ul>
          {c.orders.map((o) => (
            <li key={o.id}>
              <Link to={`/commandes?commande=${o.id}`}>{o.number}</Link> · {fcfa(o.total_fcfa)} ·{' '}
              {statusLabel(o.status)} · {day(o.created_at)} · {o.articles} article{o.articles > 1 ? 's' : ''}
              {o.status !== 'cancelled' && o.paid_fcfa < o.total_fcfa && ` · reste ${fcfa(o.total_fcfa - o.paid_fcfa)}`}
              {orderPoints(o.id) && <span className="fi-chip">{orderPoints(o.id)}</span>}
            </li>
          ))}
        </ul>
      )}
      {c.can_manage &&
        (confirming ? (
          <div className="mm-row">
            <span>
              {suspended
                ? 'Réactiver ce compte ? Le client pourra de nouveau commander.'
                : 'Suspendre ce compte ? Le client ne pourra plus commander ni publier d’avis ; ses commandes en cours ne changent pas.'}
            </span>
            <button
              type="button"
              className={suspended ? 'mm-button' : 'mm-button mm-button--danger'}
              disabled={status.isPending}
              onClick={() => status.mutate(!suspended)}
            >
              {suspended ? 'Confirmer la réactivation' : 'Confirmer la suspension'}
            </button>
            <button type="button" className="mm-button mm-button--ghost" onClick={() => setConfirming(false)}>
              Retour
            </button>
          </div>
        ) : (
          <div>
            <button
              type="button"
              className={suspended ? 'mm-button' : 'mm-button mm-button--ghost'}
              onClick={() => setConfirming(true)}
            >
              {suspended ? 'Réactiver le compte' : 'Suspendre le compte'}
            </button>
          </div>
        ))}
    </div>
  )
}
