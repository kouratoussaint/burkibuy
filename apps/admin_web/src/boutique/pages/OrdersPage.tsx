import { useInfiniteQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { QuickPeek } from '../../features/peek/QuickPeek'
import { useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { useSite } from '../../site/context'
import { Empty, Failed, Loading, Notice } from '../../site/parts'
import { dateTime, money } from '../../site/format'
import { usePageTitle } from '../../site/usePageTitle'
import { getShopOrders, KEY, type OrderAction, orderStep, type OrderTab, type SellerOrderRow } from '../api'
import { moment, sellerStatus, since } from '../logic'
import { Box, Head, Pill, Tabs, Thumb } from '../parts'
import { SearchField } from './ProductsPage'

const TABS: { id: OrderTab | 'all'; label: string; empty: string }[] = [
  { id: 'all', label: 'Toutes', empty: 'Aucune commande pour le moment' },
  { id: 'to_confirm', label: 'À confirmer', empty: 'Aucune commande à confirmer' },
  { id: 'to_prepare', label: 'À préparer', empty: 'Rien à préparer' },
  { id: 'to_deliver', label: 'À livrer', empty: 'Rien à livrer' },
  { id: 'done', label: 'Terminées', empty: 'Aucune commande terminée' },
]
const SIZE = 50

export function OrdersPage() {
  usePageTitle('Commandes de ma boutique')
  const [params, setParams] = useSearchParams()
  const tab = TABS.find((t) => t.id === params.get('etat')) ?? TABS[0]!
  const search = params.get('q') ?? ''
  const list = useInfiniteQuery({
    queryKey: [KEY, 'orders', tab.id, search],
    queryFn: ({ pageParam }) => getShopOrders(tab.id, search, pageParam, SIZE),
    initialPageParam: 0,
    getNextPageParam: (last, all) => (last.items.length === SIZE ? all.length * SIZE : undefined),
    refetchInterval: 120_000,
  })
  const first = list.data?.pages[0]
  const items = list.data?.pages.flatMap((p) => p.items) ?? []
  const set = (next: Record<string, string>) =>
    setParams((p) => {
      const n = new URLSearchParams(p)
      for (const [k, v] of Object.entries(next)) if (v) n.set(k, v)
      else n.delete(k)
      return n
    })
  const before = first?.oldest_at ? new Date(new Date(first.oldest_at).getTime() + first.alert_hours * 3_600_000) : null
  const late = before != null && before.getTime() < Date.now()
  return (
    <>
      <Head title="Commandes" />
      <Tabs label="État" value={tab.id} tabs={TABS.map((t) => ({ id: t.id, label: t.label, count: t.id === 'all' ? Object.values(first?.counts ?? {}).reduce((a, n) => a + n, 0) : (first?.counts[t.id] ?? 0) }))} onChange={(etat) => set({ etat })} />
      {before && (tab.id === 'to_confirm' || tab.id === 'all') && (
        <Notice kind={late ? 'error' : 'wait'}>
          <b>{late ? 'Une commande est en retard.' : `Confirmez avant ${moment(before.toISOString())}.`}</b> BurkiBuy est prévenu si une commande attend plus de {first!.alert_hours} h.
        </Notice>
      )}
      <Box>
        <SearchField label="Numéro, client ou article" value={search} onChange={(q) => set({ q })} />
        {list.isPending ? (
          <Loading cards={3} />
        ) : list.isError ? (
          <Failed error={list.error} retry={() => void list.refetch()} />
        ) : items.length ? (
          <>
            <OrdersTable items={items} />
            <p className="s-muted">À faire en premier, puis les plus récentes. Montants des articles, sans la livraison.</p>
            {list.hasNextPage && (
              <button type="button" className="s-btn s-btn--soft s-btn--center" disabled={list.isFetchingNextPage} onClick={() => void list.fetchNextPage()}>
                Voir la suite
              </button>
            )}
          </>
        ) : (
          <Empty icon="box" title={search ? 'Aucune commande trouvée' : tab.empty} />
        )}
      </Box>
    </>
  )
}

const STEPS: { id: OrderAction; label: string }[] = [
  { id: 'confirm', label: 'Confirmer' },
  { id: 'ready', label: 'Prête' },
  { id: 'depart', label: 'Je pars livrer' },
]
export function OrdersTable({ items, compact }: { items: SellerOrderRow[]; compact?: boolean }) {
  const { notify } = useSite()
  const queryClient = useQueryClient()
  const [busy, setBusy] = useState<string | null>(null)
  const confirm = useMutation({
    mutationFn: ({ o, action }: { o: SellerOrderRow; action: OrderAction }) => orderStep(o.id, action),
    onMutate: ({ o }) => setBusy(o.id),
    onSuccess: (_, { o, action }) => notify(action === 'confirm' ? `${o.number} confirmée. Le client est prévenu.` : action === 'ready' ? `${o.number} prête.` : 'Le client est prévenu de votre départ.'),
    onError: (e) => notify(e.message),
    onSettled: () => {
      setBusy(null)
      return queryClient.invalidateQueries({ queryKey: [KEY] })
    },
  })
  return (
    <table className={compact ? 'b-table b-table--compact' : 'b-table'}>
      <thead>
        <tr>
          <th>Commande</th>
          {!compact && <th>Articles</th>}
          <th>Client</th>
          <th className="is-num">Montant</th>
          <th>État</th>
          <th>
            <span className="s-hidden">Action</span>
          </th>
        </tr>
      </thead>
      <tbody>
        {items.map((o) => {
          const s = sellerStatus(o.status)
          // À la remise, le vendeur indique comment le client a payé : cela se fait sur la commande.
          const step = STEPS.find((x) => (o.actions ?? (o.status === 'received' ? ['confirm'] : [])).includes(x.id))
          return (
            <tr key={o.id}>
              <td className="b-cell-main">
                <QuickPeek kind="order" id={o.id} side="shop" label={o.number} />
                <small>{o.status === 'received' ? `Reçue il y a ${since(o.created_at)}` : dateTime(o.created_at)}</small>
              </td>
              {!compact && (
                <td className="b-cell-pics" title={o.summary ?? undefined}>
                  <span>
                    {o.thumbs.length ? o.thumbs.map((t, i) => <Thumb key={t + i} path={t} size={44} />) : <small>{o.summary}</small>}
                  </span>
                </td>
              )}
              <td>
                <QuickPeek kind="customer" id={o.id} side="shop" label={o.customer} />
                <small>{o.fulfillment === 'pickup' ? 'Retrait chez vous' : (o.city ?? '')}</small>
              </td>
              <td className="is-num">
                <b>{money(o.items_fcfa)}</b>
              </td>
              <td className="b-cell-state">
                <Pill tone={s.tone}>{s.label}</Pill>
              </td>
              <td className="b-cell-act">
                {step ? (
                  <button type="button" className="s-btn b-btn" disabled={busy === o.id} aria-label={`${step.label} ${o.number}`} onClick={() => confirm.mutate({ o, action: step.id })}>
                    {step.label}
                  </button>
                ) : (
                  <Link to={`/ma-boutique/commandes/${o.id}`} className="s-btn s-btn--soft" aria-label={`Ouvrir ${o.number}`}>
                    Ouvrir
                  </Link>
                )}
              </td>
            </tr>
          )
        })}
      </tbody>
    </table>
  )
}
