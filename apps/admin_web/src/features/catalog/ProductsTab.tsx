import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useMemo, useState } from 'react'
import { Link } from 'react-router'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { dateTime, money } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { type BarAction, ConfirmDialog, DataList, type FilterValue, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { groupRows } from '../../ui/list/spec'
import { useDebounced } from '../../ui/list/useDebounced'
import { useSelection } from '../../ui/list/useSelection'
import { LoadError } from '../../ui/LoadError'
import { Chip, Pill } from '../../ui/ui'
import { QuickPeek } from '../peek/QuickPeek'
import {
  type BulkAction,
  bulkProducts,
  listCategories,
  listProducts,
  type ProductFilter,
  type ProductRow,
  type ProductSort,
  publicUrl,
} from './api'
import { CategoryOptions } from './CategoryOptions'
import { RemoveDialog } from './RemoveDialog'
import { STATUS_LABELS, treeOrder } from './helpers'
import { optionsLabel } from './stockApi'

const TABS: { id: ProductFilter; label: string }[] = [
  { id: 'all', label: 'Tous' },
  { id: 'published', label: 'En ligne' },
  { id: 'draft', label: 'Brouillons' },
  { id: 'out', label: 'En rupture' },
  { id: 'no_category', label: 'Sans catégorie' },
  { id: 'archived', label: 'Archivés' },
]
const GROUPS = [
  { id: 'none', label: 'Aucun' },
  { id: 'category', label: 'Catégorie' },
  { id: 'shop', label: 'Boutique' },
] as const
const SORTS: { id: ProductSort; label: string }[] = [
  { id: 'recent', label: 'Modifiés récemment' },
  { id: 'name', label: 'Nom' },
  { id: 'price_desc', label: 'Prix, du plus cher' },
  { id: 'price_asc', label: 'Prix, du moins cher' },
  { id: 'stock', label: 'Stock, du plus bas' },
]
const PAGE = 50
/** Regroupés, les articles se lisent d'un coup : un groupe coupé entre deux pages induirait en erreur. */
const PAGE_GROUPED = 200

const DONE: Record<Exclude<BulkAction, 'delete'>, [string, string]> = {
  publish: ['mis en ligne', 'mis en ligne'],
  draft: ['passé en brouillon', 'passés en brouillon'],
  archive: ['archivé', 'archivés'],
  restore: ['restauré en brouillon', 'restaurés en brouillon'],
  category: ['changé de catégorie', 'changés de catégorie'],
  duplicate: ['dupliqué', 'dupliqués'],
}
const idOf = (p: ProductRow) => p.id
const plural = (n: number) => `${n} article${n > 1 ? 's' : ''}`

function State({ p }: { p: ProductRow }) {
  if (p.withdrawn) return <Pill tone="bad">Retiré</Pill>
  if (p.status === 'archived') return <Pill tone="mute">Archivé</Pill>
  if (p.status === 'draft') return <Pill tone="mute">Brouillon</Pill>
  if (p.available <= 0) return <Pill tone="bad">Rupture</Pill>
  return <Pill tone="ok">En ligne</Pill>
}

/** Articles de toutes les boutiques (lot 2, maquettes L2-4 et L2-5) : tris, filtres, icônes par ligne, sélection. */
export function ProductsTab() {
  const queryClient = useQueryClient()
  // Recherche globale (Ctrl K) : /catalogue?q=…
  const [input, setInput] = useState(() => new URLSearchParams(window.location.search).get('q') ?? '')
  const search = useDebounced(input)
  const [status, setStatus] = useState<ProductFilter>('all')
  const [group, setGroup] = useState('none')
  const [sort, setSort] = useState<ProductSort>('recent')
  const [filter, setFilter] = useState<FilterValue>({})
  const limit = group === 'none' ? PAGE : PAGE_GROUPED
  // La page revient au début dès que la recherche, le tri ou un filtre change.
  const key = JSON.stringify([search, status, group, sort, filter])
  const [paging, setPaging] = useState({ key, page: 0 })
  const page = paging.key === key ? paging.page : 0
  const query = { search, status, sort, shops: filter['shop'], categories: filter['category'] }
  const products = useQuery({
    queryKey: ['catalog', 'products', key, page],
    queryFn: () => listProducts({ ...query, limit, offset: page * limit }),
    placeholderData: keepPreviousData,
  })
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories })
  const rows = useMemo(() => products.data?.items ?? [], [products.data])
  const groups = useMemo(
    () =>
      groupRows(
        rows,
        group === 'shop'
          ? (p) => ({ id: p.shop_id, label: p.shop_name })
          : group === 'category'
            ? (p) => ({ id: p.category_id ?? '', label: p.category ?? 'Sans catégorie' })
            : null,
      ),
    [rows, group],
  )
  const sel = useSelection(rows, idOf)
  const mine = sel.picked.filter((p) => p.can_edit)
  const locked = sel.picked.length - mine.length
  const [message, setMessage] = useState<string | null>(null)
  const [removing, setRemoving] = useState<ProductRow[] | null>(null)
  const [moving, setMoving] = useState(false)
  const [category, setCategory] = useState('')

  const run = useMutation({
    mutationFn: (v: { ids: string[]; action: BulkAction; category?: string | null }) => bulkProducts(v.ids, v.action, v.category ?? null),
    onSuccess: async (r, v) => {
      const s = r.skipped.length > 1 ? 's' : ''
      const parts =
        v.action === 'delete'
          ? [r.done > 0 && `${plural(r.done)} supprimé${r.done > 1 ? 's' : ''}`, r.archived > 0 && `${plural(r.archived)} archivé${r.archived > 1 ? 's' : ''}`]
          : [`${plural(r.done)} ${DONE[v.action][r.done > 1 ? 1 : 0]}`]
      setMessage(
        `${parts.filter(Boolean).join(', ')}.${
          r.skipped.length
            ? v.action === 'publish'
              ? ` Sans prix, sans catégorie ou retiré${s} par BurkiBuy, non mis en ligne : ${r.skipped.join(', ')}.`
              : ` Retiré${s} par BurkiBuy, laissé${s} : ${r.skipped.join(', ')}.`
            : ''
        }`,
      )
      setRemoving(null)
      setMoving(false)
      sel.clear()
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
    },
  })
  const act = (action: BulkAction, list = mine) => run.mutate({ ids: list.map(idOf), action })
  const spec = (list: ProductRow[]): ExportSpec<ProductRow> => ({
    title: 'Articles',
    subtitle: plural(list.length),
    filename: exportName('articles'),
    rows: list,
    columns: [
      { header: 'Article', value: (p) => p.name, width: 30 },
      { header: 'Boutique', value: (p) => p.shop_name, width: 18 },
      { header: 'Catégorie', value: (p) => p.category ?? '', width: 16 },
      { header: 'État', value: (p) => (p.withdrawn ? 'Retiré par BurkiBuy' : STATUS_LABELS[p.status]), width: 12 },
      { header: 'Prix (FCFA)', value: (p) => p.price_fcfa, money: true, width: 13 },
      { header: 'Stock', value: (p) => p.available, width: 9 },
      { header: 'Couleurs et tailles', value: (p) => optionsLabel(p), width: 22 },
      { header: 'Modifié le', value: (p) => dateTime(p.updated_at), width: 16 },
    ],
  })
  const counts = products.data?.counts ?? {}
  const total = products.data?.total ?? 0
  const pages = Math.max(1, Math.ceil(total / limit))
  const some = (s: ProductRow['status']) => mine.some((p) => p.status === s)
  const bar: BarAction[] =
    mine.length === 0
      ? []
      : [
          ...(some('draft') ? [{ kind: 'publish' as const, onClick: () => act('publish') }] : []),
          ...(some('published') ? [{ kind: 'draft' as const, onClick: () => act('draft') }] : []),
          ...(some('archived') ? [{ kind: 'restore' as const, onClick: () => act('restore') }] : []),
          { kind: 'category', onClick: () => setMoving(true) },
          { kind: 'duplicate', onClick: () => act('duplicate') },
          ...(some('draft') || some('published') ? [{ kind: 'archive' as const, onClick: () => act('archive') }] : []),
          { kind: 'remove', onClick: () => setRemoving(mine) },
        ]

  return (
    <div className="v3-page ls-page">
      <div className="ls-top">
        {TABS.map((t) => (
          <Chip
            key={t.id}
            active={status === t.id}
            count={counts[t.id]}
            onClick={() => {
              setStatus(t.id)
              sel.clear()
            }}
          >
            {t.label}
          </Chip>
        ))}
        <span className="v3-grow" />
        <ExportMenu
          compact
          load={async () => {
            const all: ProductRow[] = []
            for (let pg = 0; pg < 40; pg++) {
              const part = await listProducts({ ...query, limit: PAGE_GROUPED, offset: pg * PAGE_GROUPED })
              all.push(...part.items)
              if (all.length >= part.total || part.items.length === 0) break
            }
            return spec(all)
          }}
        />
        <Link to="/catalogue/produits/nouveau" className="v3-btn v3-btn--primary v3-btn-link">
          <Icon name="plus" size={16} /> Ajouter un article
        </Link>
      </div>
      <ListBar
        search={{ placeholder: 'Chercher un article', label: 'Rechercher un article', value: input, onChange: setInput }}
        group={{ value: group, options: GROUPS, onChange: setGroup }}
        sort={{ value: sort, options: SORTS, onChange: (v) => setSort(v as ProductSort) }}
        filters={{
          value: filter,
          onChange: setFilter,
          sections: [
            { id: 'shop', label: 'Boutique', options: (products.data?.shops ?? []).map((s) => ({ id: s.id, label: s.name, count: s.products })) },
            {
              id: 'category',
              label: 'Catégorie',
              options: treeOrder(categories.data ?? [])
                .filter((c) => c.depth === 0)
                .map(({ item }) => ({ id: item.id, label: item.name })),
            },
          ],
        }}
        total={products.data && plural(total)}
        result={`Voir ${plural(total)}`}
        onSelectAll={rows.length ? sel.toggleAll : undefined}
      />
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {run.error && !removing && !moving && (
        <p className="mm-banner mm-banner--error" role="alert">
          {run.error.message}
        </p>
      )}
      {products.error && <LoadError error={products.error} retry={() => void products.refetch()} what="les articles" />}
      {products.isPending && <p className="ls-empty">Chargement…</p>}
      {products.data && rows.length === 0 && <p className="ls-empty">Aucun article ici.</p>}
      <DataList
        label="Articles"
        groups={groups}
        grouped={group !== 'none'}
        expandAll={Boolean(search)}
        idOf={idOf}
        nameOf={(p) => p.name}
        selection={sel}
        groupInfo={(g) => ({ count: plural(g.rows.length) })}
        actionsWidth="178px"
        columns={[
          {
            id: 'name',
            head: 'Article',
            width: 'minmax(0, 1.7fr)',
            cell: (p) => (
              <span className="ls-thumbed">
                {p.thumb ? <img className="ls-thumb" src={publicUrl(p.thumb)} alt="" loading="lazy" /> : <span className="ls-thumb" aria-hidden="true" />}
                <span>
                  {p.can_edit ? (
                    <Link to={`/catalogue/produits/${p.id}`} className="ls-name">
                      {p.name}
                    </Link>
                  ) : (
                    <QuickPeek kind="product" id={p.id} label={p.name} />
                  )}
                  {p.category || p.status !== 'published' ? <small>{p.category ?? 'Sans catégorie'}</small> : <Pill tone="warn">Sans catégorie</Pill>}
                </span>
              </span>
            ),
          },
          { id: 'shop', head: 'Boutique', width: 'minmax(0, 1fr)', cell: (p) => <span className="mm-muted">{p.shop_name}</span> },
          { id: 'price', head: 'Prix', width: '104px', num: true, cell: (p) => (p.price_fcfa == null ? <span className="mm-muted">Sans prix</span> : <b>{money(p.price_fcfa)}</b>) },
          { id: 'stock', head: 'Stock', width: '64px', num: true, cell: (p) => <span title="Disponible : en stock, moins les commandes en cours">{p.available}</span> },
          { id: 'state', head: 'État', width: '100px', cell: (p) => <State p={p} /> },
        ]}
        actions={(p) =>
          p.can_edit ? (
            <>
              <IconAction kind="edit" name={p.name} to={`/catalogue/produits/${p.id}`} />
              <IconAction kind="duplicate" name={p.name} disabled={run.isPending} onClick={() => act('duplicate', [p])} />
              {p.status === 'archived' ? (
                <IconAction kind="restore" name={p.name} disabled={run.isPending} onClick={() => act('restore', [p])} />
              ) : (
                <IconAction kind="archive" name={p.name} disabled={run.isPending} onClick={() => act('archive', [p])} />
              )}
              <IconAction kind="remove" name={p.name} disabled={run.isPending} onClick={() => setRemoving([p])} />
            </>
          ) : (
            <small className="mm-muted" title="Pour l’ouvrir à l’équipe, activez « L’équipe modifie leurs articles » dans Place de marché.">
              Géré par son vendeur
            </small>
          )
        }
      />
      {pages > 1 && (
        <nav className="mm-pagination" aria-label="Pagination">
          <button type="button" className="v3-btn" disabled={page === 0} onClick={() => setPaging({ key, page: page - 1 })}>
            Précédent
          </button>
          <span>
            Page {page + 1} / {pages}
          </span>
          <button type="button" className="v3-btn" disabled={page + 1 >= pages} onClick={() => setPaging({ key, page: page + 1 })}>
            Suivant
          </button>
        </nav>
      )}
      <SelectionBar
        count={sel.picked.length}
        label={plural(sel.picked.length) + (locked > 0 ? `, dont ${locked} géré${locked > 1 ? 's' : ''} par ${locked > 1 ? 'leur' : 'son'} vendeur` : '')}
        onClear={sel.clear}
        spec={() => spec(sel.picked)}
        actions={bar.map((a) => ({ ...a, disabled: run.isPending }))}
      />
      {removing && (
        <RemoveDialog
          list={removing}
          busy={run.isPending}
          error={run.error}
          onClose={() => {
            run.reset()
            setRemoving(null)
          }}
          onConfirm={() => act('delete', removing)}
        />
      )}
      {moving && (
        <ConfirmDialog
          title={`Changer la catégorie de ${plural(mine.length)}`}
          confirm="Changer"
          busy={run.isPending}
          error={run.error}
          disabled={!category}
          onConfirm={() => run.mutate({ ids: mine.map(idOf), action: 'category', category })}
          onClose={() => {
            run.reset()
            setMoving(false)
          }}
        >
          <label className="mm-field">
            <span>Nouvelle catégorie</span>
            <select className="mm-input" value={category} onChange={(e) => setCategory(e.target.value)}>
              <option value="">Choisir</option>
              <CategoryOptions list={categories.data} />
            </select>
          </label>
        </ConfirmDialog>
      )}
    </div>
  )
}
