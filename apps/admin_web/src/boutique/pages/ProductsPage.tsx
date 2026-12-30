import { useInfiniteQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useEffect, useMemo, useRef, useState } from 'react'
import { type BulkAction, bulkProducts } from '../../features/catalog/api'
import { RemoveDialog } from '../../features/catalog/RemoveDialog'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { type BarAction, Check, SelectionBar } from '../../ui/list/List'
import { useSelection } from '../../ui/list/useSelection'
import { Link, useSearchParams } from 'react-router'
import { useSite, whatsappUrl } from '../../site/context'
import { Dialog, Empty, Failed, Loading, Notice } from '../../site/parts'
import { money, plural } from '../../site/format'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { rpc } from '../../site/api'
import { getProducts, KEY, type ProductFilter, type SellerProduct, setProductStatus, setStock } from '../api'
import { currentPrice } from '../logic'
import { Box, Confirm, Head, Tabs, Thumb } from '../parts'
import { ProductPill } from './OverviewPage'

const TABS: { id: ProductFilter; label: string }[] = [
  { id: 'all', label: 'Tous' },
  { id: 'published', label: 'En ligne' },
  { id: 'draft', label: 'Brouillons' },
  { id: 'low_stock', label: 'Stock bas' },
  { id: 'withdrawn', label: 'Retirés' },
  { id: 'archived', label: 'Archivés' },
]
const SORTS = { recent: 'Les plus récents', sold: 'Les plus vendus', stock: 'Stock le plus bas', price_asc: 'Prix croissant' }
const SIZE = 50
const idOf = (p: SellerProduct) => p.id
const STATES: Record<SellerProduct['state'], string> = { published: 'En ligne', draft: 'Brouillon', archived: 'Archivé', withdrawn: 'Retiré par BurkiBuy' }
const DONE: Record<'publish' | 'draft' | 'archive' | 'duplicate', string> = {
  publish: 'en vente',
  draft: 'hors vente',
  archive: 'dans « Archivés »',
  duplicate: 'en copie, dans « Brouillons »',
}
const spec = (list: SellerProduct[]): ExportSpec<SellerProduct> => ({
  title: 'Mes articles',
  subtitle: plural(list.length, 'article'),
  filename: exportName('mes-articles'),
  rows: list,
  columns: [
    { header: 'Article', value: (p) => p.name, width: 30 },
    { header: 'Catégorie', value: (p) => p.category ?? '', width: 18 },
    { header: 'Prix (FCFA)', value: (p) => currentPrice(p).price, money: true, width: 13 },
    { header: 'Stock', value: (p) => p.available, width: 9 },
    { header: 'Vendus', value: (p) => p.sold, width: 9 },
    { header: 'État', value: (p) => STATES[p.state], width: 14 },
  ],
})

/** Champ de recherche : la demande part une fois la saisie finie. */
export function SearchField({ label, value, onChange }: { label: string; value: string; onChange: (v: string) => void }) {
  const [text, setText] = useState(value)
  const send = useRef(onChange)
  useEffect(() => {
    send.current = onChange
  })
  useEffect(() => {
    if (text.trim() === value) return
    const t = setTimeout(() => send.current(text.trim()), 350)
    return () => clearTimeout(t)
  }, [text, value])
  return (
    <span className="b-search">
      <SiteIcon name="search" />
      <input type="search" aria-label={label} placeholder={label} maxLength={80} value={text} onChange={(e) => setText(e.target.value)} />
    </span>
  )
}

type Ask = { kind: 'stock' | 'menu' | 'archive' | 'delete'; p: SellerProduct }

export function ProductsPage() {
  usePageTitle('Mes articles')
  const { notify, menu } = useSite()
  const queryClient = useQueryClient()
  const [params, setParams] = useSearchParams()
  const tab = TABS.find((t) => t.id === params.get('etat'))?.id ?? 'all'
  const sort = params.get('tri') && params.get('tri')! in SORTS ? params.get('tri')! : 'recent'
  const search = params.get('q') ?? ''
  const [ask, setAsk] = useState<Ask | null>(null)
  const list = useInfiniteQuery({
    queryKey: [KEY, 'products', tab, search, sort],
    queryFn: ({ pageParam }) => getProducts(tab, search, sort, pageParam, SIZE),
    initialPageParam: 0,
    getNextPageParam: (last, all) => (last.items.length === SIZE ? all.length * SIZE : undefined),
  })
  const counts = list.data?.pages[0]?.counts
  const items = useMemo(() => list.data?.pages.flatMap((p) => p.items) ?? [], [list.data])
  const sel = useSelection(items, idOf)
  const [removing, setRemoving] = useState<SellerProduct[] | null>(null)
  const set = (next: Record<string, string>) =>
    setParams((p) => {
      const n = new URLSearchParams(p)
      for (const [k, v] of Object.entries(next)) if (v) n.set(k, v)
      else n.delete(k)
      return n
    })
  const change = useMutation({
    mutationFn: async ({ run }: { run: () => Promise<unknown>; done: string }) => run(),
    onSuccess: (_, { done }) => {
      setAsk(null)
      notify(done)
      return queryClient.invalidateQueries({ queryKey: [KEY, 'products'] })
    },
    onError: (e) => notify(e.message),
  })
  // Lot 2 (B100) : actions sur les articles cochés ; un article déjà vendu s'archive au lieu de s'effacer.
  const bulk = useMutation({
    mutationFn: (v: { list: SellerProduct[]; action: BulkAction }) => bulkProducts(v.list.map(idOf), v.action),
    onSuccess: (r, { action }) => {
      setRemoving(null)
      sel.clear()
      const n = (x: number) => plural(x, 'article')
      const left = r.skipped.length ? ` ${action === 'publish' ? 'Prix ou catégorie à compléter' : 'Laissé'} : ${r.skipped.join(', ')}.` : ''
      notify(
        action === 'delete'
          ? `${[r.done > 0 && `${n(r.done)} supprimé${r.done > 1 ? 's' : ''}`, r.archived > 0 && `${n(r.archived)} archivé${r.archived > 1 ? 's' : ''}`].filter(Boolean).join(', ')}.${left}`
          : `${n(r.done)} ${DONE[action as keyof typeof DONE]}.${left}`,
      )
      return queryClient.invalidateQueries({ queryKey: [KEY, 'products'] })
    },
    onError: (e) => notify(e.message),
  })
  const mine = sel.picked.filter((p) => p.state !== 'withdrawn')
  const has = (state: SellerProduct['state']) => mine.some((p) => p.state === state)
  const act = (action: BulkAction) => () => bulk.mutate({ list: mine, action })
  const bar: BarAction[] = mine.length
    ? [
        ...(has('draft') || has('archived') ? [{ kind: 'publish' as const, onClick: act('publish') }] : []),
        ...(has('published') ? [{ kind: 'draft' as const, label: 'Hors vente', onClick: act('draft') }] : []),
        { kind: 'duplicate', onClick: act('duplicate') },
        ...(has('published') || has('draft') ? [{ kind: 'archive' as const, onClick: act('archive') }] : []),
        { kind: 'remove', onClick: () => setRemoving(mine) },
      ]
    : []
  const publish = (p: SellerProduct) => change.mutate({ run: () => setProductStatus(p.id, 'published'), done: `${p.name} est en vente.` })
  const write = (p: SellerProduct) => whatsappUrl(menu, `Bonjour BurkiBuy, mon article « ${p.name} » a été retiré.`)
  return (
    <>
      <Head title="Mes articles" sub={counts && `${counts.published} en ligne`}>
        <Link to="/ma-boutique/articles/nouveau" className="s-btn s-btn--yellow">
          <SiteIcon name="plus" size={19} />
          <span>
            Ajouter<span className="s-only-wide"> un article</span>
          </span>
        </Link>
      </Head>
      <Tabs label="État" value={tab} tabs={TABS.map((t) => ({ ...t, count: counts?.[t.id] ?? 0 }))} onChange={(etat) => set({ etat })} />
      {items
        .filter((p) => p.state === 'withdrawn')
        .map((p) => (
          <Notice key={p.id}>
            <b>{p.name}, retiré par BurkiBuy.</b> Motif : {p.withdrawn_reason}
          </Notice>
        ))}
      <Box>
        <div className="b-filters">
          <SearchField label="Chercher dans mes articles" value={search} onChange={(q) => set({ q })} />
          <select className="s-input" aria-label="Trier" value={sort} onChange={(e) => set({ tri: e.target.value })}>
            {Object.entries(SORTS).map(([k, v]) => (
              <option key={k} value={k}>
                {v}
              </option>
            ))}
          </select>
        </div>
        {list.isPending ? (
          <Loading cards={4} />
        ) : list.isError ? (
          <Failed error={list.error} retry={() => void list.refetch()} />
        ) : !items.length ? (
          search || tab !== 'all' ? (
            <Empty icon="bag" title="Aucun article ici" />
          ) : (
            <Empty icon="bag" title="Ajoutez votre premier article" text="Une photo, un prix, une quantité : il est en vente dès que vous le publiez.">
              <Link to="/ma-boutique/articles/nouveau" className="s-btn">
                Ajouter un article
              </Link>
            </Empty>
          )
        ) : (
          <>
            <table className="b-table b-table--products">
              <thead>
                <tr>
                  <th className="b-cell-check">
                    <Check checked={sel.picked.length === items.length} mixed={sel.picked.length > 0} label="Tout sélectionner" onChange={sel.toggleAll} />
                  </th>
                  <th>Article</th>
                  <th className="is-num">Prix</th>
                  <th className="is-num">Stock</th>
                  <th className="is-num">Vendus</th>
                  <th>État</th>
                  <th>
                    <span className="s-hidden">Actions</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {items.map((p) => {
                  const { price, old } = currentPrice(p)
                  return (
                    <tr key={p.id} className={sel.has(p.id) ? 'is-checked' : undefined}>
                      <td className="b-cell-check">
                        <Check checked={sel.has(p.id)} label={`Sélectionner ${p.name}`} onChange={() => sel.toggle(p.id)} />
                      </td>
                      <td className="b-cell-main">
                        <span className="b-prod">
                          <Thumb path={p.thumb_path} />
                          <span>
                            <Link to={`/ma-boutique/articles/${p.id}`}>{p.name}</Link>
                            <small>{[p.category, p.sizes > 0 && plural(p.sizes, 'taille'), p.colors > 0 && plural(p.colors, 'couleur')].filter(Boolean).join(', ')}</small>
                          </span>
                        </span>
                      </td>
                      <td className="is-num b-cell-price">
                        <b className={old ? 'is-promo' : undefined}>{price == null ? 'Sans prix' : money(price)}</b>
                        {old && <s>{money(old)}</s>}
                      </td>
                      <td className="is-num b-cell-stock">
                        <button type="button" className={p.low_stock ? 'b-stock is-low' : 'b-stock'} aria-label={`Changer le stock de ${p.name}, ${p.available} disponibles`} onClick={() => setAsk({ kind: 'stock', p })}>
                          {p.available}
                          <SiteIcon name="edit" size={16} />
                        </button>
                      </td>
                      <td className="is-num b-cell-sold">{p.sold}</td>
                      <td className="b-cell-state">
                        <ProductPill p={p} />
                      </td>
                      <td className="b-cell-act">
                        <span className="b-acts">
                          {p.state === 'draft' && (
                            <button type="button" className="s-btn b-btn" disabled={change.isPending} aria-label={`Publier ${p.name}`} onClick={() => publish(p)}>
                              Publier
                            </button>
                          )}
                          {p.state === 'withdrawn' && (
                            <a className="s-btn s-btn--soft" href={write(p)} target="_blank" rel="noreferrer">
                              Écrire à BurkiBuy
                            </a>
                          )}
                          <Link to={`/ma-boutique/articles/${p.id}`} className="b-ibtn s-only-wide" aria-label={`Modifier ${p.name}`} title="Modifier">
                            <SiteIcon name="edit" size={19} />
                          </Link>
                          <button type="button" className="b-ibtn" aria-label={`Autres actions pour ${p.name}`} title="Autres actions" onClick={() => setAsk({ kind: 'menu', p })}>
                            <span aria-hidden="true" className="b-dots" />
                          </button>
                        </span>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
            {list.hasNextPage && (
              <button type="button" className="s-btn s-btn--soft s-btn--center" disabled={list.isFetchingNextPage} onClick={() => void list.fetchNextPage()}>
                Voir la suite
              </button>
            )}
          </>
        )}
      </Box>
      <SelectionBar
        count={sel.picked.length}
        label={plural(sel.picked.length, 'article')}
        onClear={sel.clear}
        spec={() => spec(sel.picked)}
        actions={bar.map((a) => ({ ...a, disabled: bulk.isPending }))}
      />
      {removing && (
        <RemoveDialog list={removing} busy={bulk.isPending} error={null} onClose={() => setRemoving(null)} onConfirm={() => bulk.mutate({ list: removing, action: 'delete' })} />
      )}
      {ask?.kind === 'stock' && (
        <StockDialog p={ask.p} busy={change.isPending} onClose={() => setAsk(null)} onSave={(n) => change.mutate({ run: () => setStock(ask.p.id, n), done: `Stock de ${ask.p.name} : ${n}.` })} />
      )}
      {ask?.kind === 'menu' && (
        <Dialog title={ask.p.name} onClose={() => setAsk(null)}>
          <div className="b-plus">
            <Link to={`/ma-boutique/articles/${ask.p.id}`}>
              <SiteIcon name="edit" size={21} />
              Modifier
            </Link>
            {ask.p.state === 'published' && (
              <Link to={`/article/${ask.p.slug}`}>
                <SiteIcon name="eye" size={21} />
                Voir sur le site
              </Link>
            )}
            <button type="button" onClick={() => setAsk({ kind: 'stock', p: ask.p })}>
              <SiteIcon name="box" size={21} />
              Changer le stock
            </button>
            {(ask.p.state === 'draft' || ask.p.state === 'archived') && (
              <button type="button" disabled={change.isPending} onClick={() => publish(ask.p)}>
                <SiteIcon name="check" size={21} />
                Mettre en vente
              </button>
            )}
            {ask.p.state === 'published' && (
              <button type="button" disabled={change.isPending} onClick={() => change.mutate({ run: () => setProductStatus(ask.p.id, 'draft'), done: `${ask.p.name} n’est plus en vente.` })}>
                <SiteIcon name="lock" size={21} />
                Retirer de la vente
              </button>
            )}
            {ask.p.state === 'draft' && !ask.p.was_published ? (
              <button type="button" className="is-bad" onClick={() => setAsk({ kind: 'delete', p: ask.p })}>
                <SiteIcon name="trash" size={21} />
                Supprimer
              </button>
            ) : (
              ask.p.state !== 'archived' && (
                <button type="button" className="is-bad" onClick={() => setAsk({ kind: 'archive', p: ask.p })}>
                  <SiteIcon name="trash" size={21} />
                  Archiver
                </button>
              )
            )}
          </div>
        </Dialog>
      )}
      {ask?.kind === 'archive' && (
        <Confirm
          title={`Archiver ${ask.p.name} ?`}
          text="Il n’est plus en vente. Vous le retrouvez dans « Archivés », et pouvez le remettre en vente."
          action="Archiver"
          danger
          busy={change.isPending}
          onClose={() => setAsk(null)}
          onYes={() => change.mutate({ run: () => setProductStatus(ask.p.id, 'archived'), done: `${ask.p.name} est archivé.` })}
        />
      )}
      {ask?.kind === 'delete' && (
        <Confirm
          title={`Supprimer ${ask.p.name} ?`}
          text="Ce brouillon et ses photos sont effacés. C’est définitif."
          action="Supprimer"
          danger
          busy={change.isPending}
          onClose={() => setAsk(null)}
          onYes={() => change.mutate({ run: () => rpc('delete_shop_product', { p_product_id: ask.p.id }), done: 'Brouillon supprimé.' })}
        />
      )}
    </>
  )
}

function StockDialog({ p, busy, onSave, onClose }: { p: SellerProduct; busy: boolean; onSave: (n: number) => void; onClose: () => void }) {
  const [text, setText] = useState(String(Math.max(p.available, 0)))
  const n = /^\d{1,6}$/.test(text.trim()) ? Number(text) : null
  return (
    <Dialog title={p.name} onClose={onClose}>
      <form
        className="s-stack"
        onSubmit={(e) => {
          e.preventDefault()
          if (n != null) onSave(n)
        }}
      >
        <label className="s-field">
          Quantité disponible
          <input inputMode="numeric" value={text} onChange={(e) => setText(e.target.value)} aria-invalid={n == null} />
          <small>Ce qui reste à vendre, sans compter les commandes en cours.</small>
        </label>
        <div className="s-actions">
          <button type="submit" className="s-btn" disabled={n == null || busy}>
            {busy ? 'Un instant…' : 'Enregistrer'}
          </button>
        </div>
      </form>
    </Dialog>
  )
}
