import { LoadError } from '../../ui/LoadError'
import { ExportMenu } from '../../ui/ExportMenu'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { Avatar, Chip, Pill } from '../../ui/ui'
import { DataList, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { groupRows } from '../../ui/list/spec'
import { useDebounced } from '../../ui/list/useDebounced'
import { useSelection } from '../../ui/list/useSelection'
import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { CustomerWindow } from './CustomerWindow'
import { useSession } from '../../app/session-context'
import {
  type CustomerFilter,
  type CustomerSort,
  listCustomers,
  PAGE_SIZE,
  SORT_LABELS,
  type CustomerRow,
} from './customersApi'
import { dateTime, money } from '../../ui/format'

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
        <CustomerWindow key={selected} id={selected} onClose={() => setParams({})} />
      )}
    </section>
  )
}
