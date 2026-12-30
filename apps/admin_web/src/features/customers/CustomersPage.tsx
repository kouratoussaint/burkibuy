import { LoadError } from '../../ui/LoadError'
import { OrderPeek } from '../peek/Peek'
import { CustomerEmails } from './CustomerEmails'
import { CustomerNotes } from './CustomerNotes'
import { CustomerLoyalty, LoyaltyChip } from './CustomerLoyalty'
import { useOrderPoints } from './loyaltyHooks'
import { ExportMenu } from '../../ui/ExportMenu'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { Avatar, Chip, Pill } from '../../ui/ui'
import { DataList, Drawer, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { groupRows } from '../../ui/list/spec'
import { useDebounced } from '../../ui/list/useDebounced'
import { useSelection } from '../../ui/list/useSelection'
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { fcfa, type OrderStatus, STATUS_LABELS } from '../orders/ordersApi'
import {
  type CustomerFilter,
  type CustomerSort,
  day,
  getCustomer,
  listCustomers,
  PAGE_SIZE,
  setCustomerStatus,
  SORT_LABELS,
  type CustomerRow,
} from './customersApi'
import { dateTime, money } from '../../ui/format'

const statusLabel = (s: string) => STATUS_LABELS[s as OrderStatus] ?? s

const FILTERS: { id: CustomerFilter; label: string }[] = [
  { id: 'all', label: 'Tous' },
  { id: 'buyers', label: 'Ont commandé' },
  { id: 'owing', label: 'Reste à payer' },
  { id: 'suspended', label: 'Suspendus' },
]
const SORTS = Object.entries(SORT_LABELS).map(([id, label]) => ({ id, label }))
const idOf = (c: CustomerRow) => c.id
const nameOf = (c: CustomerRow) => c.name ?? c.email ?? 'Client sans nom'
const plural = (n: number) => `${n} client${n > 1 ? 's' : ''}`
const waOf = (c: CustomerRow) => (c.whatsapp ? `https://wa.me/${c.whatsapp.replace(/\D/g, '')}` : null)
const NONE: CustomerRow[] = []

/** Clients (lot 8.4 ; tris, filtres et sélection : lot 2). La fiche s'ouvre par-dessus la liste. */
export function CustomersPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('customers.read')
  const [params, setParams] = useSearchParams()
  const selected = params.get('client')
  // Recherche globale (Ctrl K) : /clients?q=…
  const [input, setInput] = useState(() => params.get('q') ?? '')
  const query = useDebounced(input)
  const [filter, setFilter] = useState<CustomerFilter>('all')
  const [sort, setSort] = useState<CustomerSort>('recent')
  const key = `${query}|${filter}|${sort}`
  const [paging, setPaging] = useState({ key, page: 0 })
  const page = paging.key === key ? paging.page : 0
  const list = useQuery({
    queryKey: ['customers', key, page],
    queryFn: () => listCustomers(query, sort, page, filter),
    enabled: allowed,
    placeholderData: keepPreviousData,
  })
  const rows = list.data?.items ?? NONE
  const sel = useSelection(rows, idOf)

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Clients ».
      </p>
    )
  }
  const total = list.data?.total ?? 0
  const open = (id: string) => setParams({ client: id })
  const spec = (items: CustomerRow[]): ExportSpec<CustomerRow> => ({
    title: 'Clients',
    subtitle: query ? `recherche « ${query} »` : plural(items.length),
    filename: exportName('clients'),
    totals: true,
    rows: items,
    columns: [
      { header: 'Client', value: (c) => c.name ?? c.email ?? '', width: 24 },
      { header: 'WhatsApp', value: (c) => c.whatsapp ?? '', width: 16 },
      { header: 'E-mail', value: (c) => c.email ?? '', width: 26 },
      { header: 'Client depuis', value: (c) => (c.created_at ? dateTime(c.created_at) : ''), width: 13 },
      { header: 'Commandes', value: (c) => c.orders_count, width: 11 },
      { header: 'Commandé (FCFA)', value: (c) => c.ordered_fcfa, money: true, width: 16 },
      { header: 'Encaissé (FCFA)', value: (c) => c.paid_fcfa, money: true, width: 16 },
      { header: 'Reste (FCFA)', value: (c) => c.balance_fcfa, money: true, width: 14 },
      { header: 'Dernière commande', value: (c) => (c.last_order_at ? dateTime(c.last_order_at) : ''), width: 16 },
    ],
  })
  const wa = sel.picked.length === 1 ? waOf(sel.picked[0]!) : null
  return (
    <section className="v3-page ls-page">
      <h1 className="v3-sr">Clients</h1>
      <div className="ls-top">
        {FILTERS.map((f) => (
          <Chip
            key={f.id}
            active={filter === f.id}
            onClick={() => {
              setFilter(f.id)
              sel.clear()
            }}
          >
            {f.label}
          </Chip>
        ))}
        <span className="v3-grow" />
        <ExportMenu
          compact
          load={async () => {
            const all: CustomerRow[] = []
            for (let pg = 0; pg < 40; pg++) {
              const part = await listCustomers(query, sort, pg, filter)
              all.push(...part.items)
              if (all.length >= part.total || part.items.length === 0) break
            }
            return spec(all)
          }}
        />
      </div>
      <ListBar
        search={{ placeholder: 'Nom, e-mail, WhatsApp ou n° de commande', label: 'Rechercher un client', value: input, onChange: setInput }}
        sort={{ value: sort, options: SORTS, onChange: (v) => setSort(v as CustomerSort) }}
        total={list.data && plural(total)}
        onSelectAll={rows.length ? sel.toggleAll : undefined}
      />
      {list.error && <LoadError error={list.error} retry={() => void list.refetch()} what="les clients" />}
      {list.isPending && <p className="ls-empty">Chargement…</p>}
      {list.data && rows.length === 0 && <p className="ls-empty">Aucun client ici.</p>}
      <DataList
        label="Clients"
        groups={groupRows(rows, null)}
        grouped={false}
        idOf={idOf}
        nameOf={nameOf}
        selection={sel}
        currentId={selected}
        onOpen={(c) => open(c.id)}
        actionsWidth="92px"
        columns={[
          {
            id: 'name',
            head: 'Client',
            width: 'minmax(0, 1.5fr)',
            cell: (c) => (
              <span className="ls-thumbed">
                <Avatar name={c.name ?? c.email} size={36} />
                <span>
                  <b>{nameOf(c)}</b>{' '}
                  {c.status === 'suspended' && (
                    <Pill tone="bad" icon="lock">
                      Suspendu
                    </Pill>
                  )}
                  <small>{c.whatsapp ?? 'Sans WhatsApp'}</small>
                </span>
              </span>
            ),
          },
          { id: 'orders', head: 'Commandes', width: '92px', num: true, cell: (c) => c.orders_count },
          { id: 'amount', head: 'Commandé', width: '120px', num: true, cell: (c) => <b>{money(c.ordered_fcfa)}</b> },
          { id: 'balance', head: 'Reste à payer', width: '120px', num: true, cell: (c) => (c.balance_fcfa > 0 ? money(c.balance_fcfa) : <span className="mm-muted">Rien</span>) },
          { id: 'last', head: 'Dernière commande', width: '160px', cell: (c) => (c.last_order_at ? dateTime(c.last_order_at) : <span className="mm-muted">Aucune</span>) },
        ]}
        actions={(c) => {
          const chat = waOf(c)
          return (
            <>
              {chat && <IconAction kind="chat" label="Écrire à" name={nameOf(c)} href={chat} />}
              <IconAction kind="view" name={nameOf(c)} onClick={() => open(c.id)} />
            </>
          )
        }}
      />
      {list.data && total > PAGE_SIZE && (
        <nav className="mm-pagination" aria-label="Pagination">
          <button type="button" className="v3-btn" disabled={page === 0} onClick={() => setPaging({ key, page: page - 1 })}>
            Précédents
          </button>
          <span>
            Page {page + 1} / {Math.ceil(total / PAGE_SIZE)}
          </span>
          <button type="button" className="v3-btn" disabled={(page + 1) * PAGE_SIZE >= total} onClick={() => setPaging({ key, page: page + 1 })}>
            Suivants
          </button>
        </nav>
      )}
      <SelectionBar
        count={sel.picked.length}
        label={plural(sel.picked.length)}
        onClear={sel.clear}
        spec={() => spec(sel.picked)}
        actions={wa ? [{ kind: 'chat', onClick: () => window.open(wa, '_blank', 'noopener') }] : []}
      />
      {selected && (
        <Drawer wide title="Fiche client" onClose={() => setParams({})}>
          <CustomerPanel key={selected} id={selected} />
        </Drawer>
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
        {suspended && <Pill tone="bad" icon="lock">Suspendu</Pill>} <LoyaltyChip userId={props.id} />
        {(c.notes_count ?? 0) > 0 && (
          <Pill tone="warn">
            {c.notes_count} note{(c.notes_count ?? 0) > 1 ? 's' : ''}
          </Pill>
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
              <OrderPeek orderId={o.id} number={o.number} /> · {fcfa(o.total_fcfa)} ·{' '}
              {statusLabel(o.status)} · {day(o.created_at)} · {o.articles} article{o.articles > 1 ? 's' : ''}
              {o.status !== 'cancelled' && o.paid_fcfa < (o.due_fcfa ?? o.total_fcfa) && ` · reste ${fcfa((o.due_fcfa ?? o.total_fcfa) - o.paid_fcfa)}`}
              {orderPoints(o.id) && <Pill tone="info" icon="star">{orderPoints(o.id)}</Pill>}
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
