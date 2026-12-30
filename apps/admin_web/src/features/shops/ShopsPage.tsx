import { LoadError } from '../../ui/LoadError'
import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { useEffect, useMemo, useState } from 'react'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { DataList, type FilterValue, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { facet, groupRows } from '../../ui/list/spec'
import { useSelection } from '../../ui/list/useSelection'
import { ShopState } from './ShopState'
import { ShopWindow } from './ShopWindow'
import { useSession } from '../../app/session-context'
import { Avatar, Chip, Pill } from '../../ui/ui'
import {
  commissionLabel,
  fetchShops,
  type Shop,
  type ShopFilter,
  SHOPS_PAGE_SIZE,
} from './shopsApi'

const FILTERS: { id: ShopFilter; label: string }[] = [
  { id: 'all', label: 'Toutes' },
  { id: 'open', label: 'Ouvertes' },
  { id: 'badge_pending', label: 'Vérification demandée' },
  { id: 'suspended', label: 'Suspendues' },
  { id: 'closed', label: 'Fermées' },
]

const GROUPS = [
  { id: 'none', label: 'Aucun' },
  { id: 'city', label: 'Ville' },
  { id: 'type', label: 'Type' },
  { id: 'status', label: 'État' },
] as const
const SORTS = [
  { id: 'new', label: 'Plus récentes' },
  { id: 'name', label: 'Nom' },
  { id: 'online', label: 'Articles en ligne' },
  { id: 'debt', label: 'Somme due' },
] as const
const STATUS_NAMES: Record<Shop['status'], string> = { open: 'Ouverte', suspended: 'Suspendue', closed: 'Fermée' }
const typeOf = (s: Shop) => (s.seller_type === 'company' ? 'Entreprise' : 'Particulier')
const GROUP_BY: Record<string, ((s: Shop) => { id: string; label: string }) | null> = {
  none: null,
  city: (s) => ({ id: s.city, label: s.city }),
  type: (s) => ({ id: s.seller_type, label: typeOf(s) }),
  status: (s) => ({ id: s.status, label: STATUS_NAMES[s.status] }),
}
const SORT_BY: Record<string, (a: Shop, b: Shop) => number> = {
  name: (a, b) => a.name.localeCompare(b.name, 'fr'),
  online: (a, b) => b.products_online - a.products_online,
  debt: (a, b) => (b.debt_fcfa ?? 0) - (a.debt_fcfa ?? 0),
}
const idOf = (s: Shop) => s.id
const plural = (n: number) => `${n} boutique${n > 1 ? 's' : ''}`
const NONE: Shop[] = []

/** Boutiques (lot 2) : tris, filtres, sélection ; cliquer une ligne ouvre la boutique par-dessus la liste. */
export function ShopsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('shops.read')
  const [input, setInput] = useState(() => new URLSearchParams(window.location.search).get('q') ?? '')
  const [search, setSearch] = useState(input.trim())
  const [filter, setFilter] = useState<ShopFilter>('all')
  const [page, setPage] = useState(0)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  useEffect(() => {
    const t = setTimeout(() => {
      setSearch(input.trim())
      setPage(0)
    }, 350)
    return () => clearTimeout(t)
  }, [input])
  const q = useQuery({
    queryKey: ['shops', 'list', search, filter, page],
    queryFn: () => fetchShops(search, filter, page),
    enabled: allowed,
    placeholderData: keepPreviousData,
  })
  const [group, setGroup] = useState('none')
  const [sort, setSort] = useState('new')
  const [chosen, setChosen] = useState<FilterValue>({})
  const items = q.data?.items ?? NONE
  const rows = useMemo(() => {
    const keep = (k: string, v: string) => (chosen[k]?.length ? chosen[k].includes(v) : true)
    const list = items.filter((s) => keep('city', s.city) && keep('type', s.seller_type) && keep('verified', s.verified ? 'yes' : 'no'))
    if (sort !== 'new') list.sort(SORT_BY[sort])
    return list
  }, [items, chosen, sort])
  const groups = useMemo(() => groupRows(rows, GROUP_BY[group] ?? null), [rows, group])
  const sel = useSelection(rows, idOf)
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande le droit « Consulter les boutiques des vendeurs ».
      </p>
    )
  }
  const current = selectedId ? items.find((s) => s.id === selectedId) : undefined
  const general = q.data?.general_rate ?? null
  const spec = (list: Shop[]): ExportSpec<Shop> => ({
    title: 'Boutiques',
    subtitle: plural(list.length),
    filename: exportName('boutiques'),
    totals: true,
    rows: list,
    columns: [
      { header: 'Boutique', value: (s) => s.name, width: 24 },
      { header: 'Propriétaire', value: (s) => s.owner_name ?? '', width: 22 },
      { header: 'Type', value: (s) => typeOf(s), width: 13 },
      { header: 'Ville', value: (s) => s.city, width: 16 },
      { header: 'WhatsApp', value: (s) => s.whatsapp ?? '', width: 16 },
      { header: 'Vérifiée', value: (s) => (s.verified ? 'Oui' : 'Non'), width: 10 },
      { header: 'État', value: (s) => STATUS_NAMES[s.status], width: 12 },
      { header: 'Articles en ligne', value: (s) => s.products_online, width: 14 },
      { header: 'Commission', value: (s) => commissionLabel(s, general), width: 14 },
      { header: 'Doit (FCFA)', value: (s) => s.debt_fcfa ?? 0, money: true, width: 13 },
    ],
  })
  return (
    <div className="v3-page ls-page">
      <div className="ls-top">
        {FILTERS.map((f) => (
          <Chip
            key={f.id}
            active={filter === f.id}
            count={q.data?.counts[f.id]}
            onClick={() => {
              setFilter(f.id)
              setPage(0)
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
            const all: Shop[] = []
            for (let pg = 0; pg < 40; pg++) {
              const part = await fetchShops(search, filter, pg)
              all.push(...part.items)
              if (part.items.length < SHOPS_PAGE_SIZE) break
            }
            return spec(all)
          }}
        />
      </div>
      <ListBar
        search={{ placeholder: 'Boutique, vendeur, ville, WhatsApp…', label: 'Rechercher une boutique', value: input, onChange: setInput }}
        group={{ value: group, options: GROUPS, onChange: setGroup }}
        sort={{ value: sort, options: SORTS, onChange: setSort }}
        filters={{
          value: chosen,
          onChange: setChosen,
          sections: [
            { id: 'city', label: 'Ville', options: facet(items, (s) => ({ id: s.city, label: s.city })) },
            { id: 'type', label: 'Type', options: facet(items, (s) => ({ id: s.seller_type, label: typeOf(s) })) },
            { id: 'verified', label: 'Vérification', options: facet(items, (s) => ({ id: s.verified ? 'yes' : 'no', label: s.verified ? 'Vérifiée' : 'Sans badge' })) },
          ],
        }}
        total={q.data && plural(rows.length)}
        result={`Voir ${plural(rows.length)}`}
        onSelectAll={rows.length ? sel.toggleAll : undefined}
      />
      {q.error && <LoadError error={q.error} retry={() => void q.refetch()} what="les boutiques" />}
      {q.isPending && <p className="ls-empty">Chargement…</p>}
      {q.data && rows.length === 0 && <p className="ls-empty">Aucune boutique ne correspond.</p>}
      <DataList
        label="Boutiques"
        groups={groups}
        grouped={group !== 'none'}
        expandAll={Boolean(search)}
        idOf={idOf}
        nameOf={(s) => s.name}
        selection={sel}
        currentId={selectedId}
        onOpen={(s) => setSelectedId(s.id)}
        groupInfo={(g) => ({ count: plural(g.rows.length) })}
        actionsWidth="92px"
        columns={[
          {
            id: 'name',
            head: 'Boutique',
            width: 'minmax(0, 1.5fr)',
            cell: (s) => (
              <span className="ls-thumbed">
                <Avatar name={s.name} size={36} />
                <span>
                  <b>{s.name}</b>
                  <small>{s.is_platform ? 'Boutique de la plateforme' : (s.owner_name ?? 'Propriétaire sans nom')}</small>
                </span>
              </span>
            ),
          },
          {
            id: 'type',
            head: 'Type et ville',
            width: 'minmax(0, 1fr)',
            cell: (s) => (
              <>
                {typeOf(s)}
                <small>{s.city}</small>
              </>
            ),
          },
          {
            id: 'badge',
            head: 'Vérification',
            width: '120px',
            cell: (s) => (s.verified ? <Pill tone="ok">Vérifiée</Pill> : s.badge_pending ? <Pill tone="warn">Demandée</Pill> : <span className="mm-muted">Sans badge</span>),
          },
          { id: 'online', head: 'En ligne', width: '72px', num: true, cell: (s) => s.products_online },
          { id: 'rate', head: 'Commission', width: '120px', cell: (s) => commissionLabel(s, general) },
          { id: 'state', head: 'État', width: '110px', cell: (s) => <ShopState shop={s} /> },
        ]}
        actions={(s) => (
          <>
            {s.whatsapp && <IconAction kind="chat" label="Écrire à" name={s.name} href={`https://wa.me/${s.whatsapp.replace(/\D/g, '')}`} />}
            <IconAction kind="view" name={s.name} onClick={() => setSelectedId(s.id)} />
          </>
        )}
      />
      {(page > 0 || items.length === SHOPS_PAGE_SIZE) && (
        <nav className="mm-pagination" aria-label="Pagination">
          <button type="button" className="v3-btn" disabled={page === 0} onClick={() => setPage(page - 1)}>
            Précédent
          </button>
          <span>Page {page + 1}</span>
          <button type="button" className="v3-btn" disabled={items.length < SHOPS_PAGE_SIZE} onClick={() => setPage(page + 1)}>
            Suivant
          </button>
        </nav>
      )}
      <SelectionBar count={sel.picked.length} label={plural(sel.picked.length)} onClear={sel.clear} spec={() => spec(sel.picked)} />
      {current && (
        <ShopWindow key={current.id} shop={current} general={general} onClose={() => setSelectedId(null)} />
      )}
    </div>
  )
}
