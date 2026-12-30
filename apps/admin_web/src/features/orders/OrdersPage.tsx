import { PrintDialog } from './PrintDialog'
import { CustomerPeek } from '../peek/Peek'
import { QuickPeek } from '../peek/QuickPeek'
import { ExportMenu } from '../../ui/ExportMenu'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { publicUrl } from '../catalog/api'
import { ConfirmDialog, DataList, type DateRange, Drawer, type FilterValue, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { dayGroup, facet, groupRows } from '../../ui/list/spec'
import { useDebounced } from '../../ui/list/useDebounced'
import { useSelection } from '../../ui/list/useSelection'
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useMemo, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { listCouriers, setDelivery } from '../deliveries/deliveriesApi'
import { fetchOverview, count, reviewProof } from '../v2/v2Api'
import { Icon, type IconName } from '../../ui/Icon'
import { LoadError } from '../../ui/LoadError'
import { Avatar, Chip, PayMethod, Pill } from '../../ui/ui'
import { dateTime, money } from '../../ui/format'
import { showFx } from '../../lib/fx'
import { SellerParts } from './SellerParts'
import {
  actionLabel,
  fetchOrderShops,
  getOrder,
  handedLabel,
  inTab,
  listOrders,
  ORDER_TABS,
  type OrderRow,
  type OrderTab,
  STATUS_LABELS,
  statusTone,
  tabCount,
  transitionOrder,
  remindPayment,
} from './ordersApi'

/** Paiement d'une ligne : capture à vérifier, payé, partiel ou non payé. */
function payState(o: OrderRow): { tone: 'ok' | 'warn' | 'mute'; label: string; icon: IconName } {
  // Lot C1 : ambre = en attente (capture, paiement d'abord), vert = payé, gris = rien encore.
  if (o.proof_pending) return { tone: 'warn', label: 'Capture à vérifier', icon: 'receipt' }
  if (o.awaiting_payment) return { tone: 'warn', label: 'À payer d’abord', icon: 'hour' }
  if (o.paid_fcfa >= (o.due_fcfa ?? o.total_fcfa) && o.total_fcfa > 0) return { tone: 'ok', label: 'Payé', icon: 'check' }
  if (o.paid_fcfa > 0) return { tone: 'warn', label: `Partiel ${money(o.paid_fcfa, '')}`.trim(), icon: 'cash' }
  return { tone: 'mute', label: 'Non payé', icon: 'cash' }
}

/** Icône de l'étape (même lexique que l'application). */
function stepIcon(status: OrderRow['status']): IconName {
  if (status === 'cancelled' || status === 'returned') return 'x'
  if (['delivered', 'collected', 'closed'].includes(status)) return 'check'
  if (['out_for_delivery', 'ready_for_pickup', 'ready', 'delivery_failed'].includes(status)) return 'truck'
  return 'box'
}

/** « 16:40 », heure locale. */
const hm = (iso: string) => new Date(iso).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })

const whatsappLink = (phone: string | null | undefined) => {
  const digits = (phone ?? '').replace(/\D/g, '')
  return digits ? `https://wa.me/${digits}` : null
}

const NO_RANGE: DateRange = { from: '', to: '' }
const shopOf = (o: OrderRow) => ({ id: o.shop_id ?? o.shop_name ?? 'burkibuy', label: o.shop_name ?? 'BurkiBuy' })
const paidState = (o: OrderRow) =>
  o.proof_pending
    ? { id: 'proof', label: 'Capture à vérifier' }
    : o.paid_fcfa >= (o.due_fcfa ?? o.total_fcfa)
      ? { id: 'paid', label: 'Payée' }
      : { id: 'due', label: 'Reste à payer' }
const idOf = (o: OrderRow) => o.id

const GROUPS = [
  { id: 'shop', label: 'Boutique' },
  { id: 'step', label: 'Étape' },
  { id: 'city', label: 'Ville' },
  { id: 'day', label: 'Jour' },
  { id: 'none', label: 'Aucun' },
] as const
const GROUP_BY: Record<string, ((o: OrderRow) => { id: string; label: string }) | null> = {
  shop: shopOf,
  step: (o) => ({ id: o.status, label: STATUS_LABELS[o.status] }),
  city: (o) => ({ id: o.city ?? '', label: o.city ?? 'Retrait en boutique' }),
  day: (o) => dayGroup(o.created_at),
  none: null,
}
const SORTS = [
  { id: 'recent', label: 'Plus récentes' },
  { id: 'old', label: 'Plus anciennes' },
  { id: 'amount', label: 'Montant' },
  { id: 'customer', label: 'Client' },
] as const
const SORT_BY: Record<string, (a: OrderRow, b: OrderRow) => number> = {
  recent: (a, b) => b.created_at.localeCompare(a.created_at),
  old: (a, b) => a.created_at.localeCompare(b.created_at),
  amount: (a, b) => b.total_fcfa - a.total_fcfa,
  customer: (a, b) => (a.customer_name ?? '~').localeCompare(b.customer_name ?? '~', 'fr'),
}
const plural = (n: number) => `${n} commande${n > 1 ? 's' : ''}`
const sum = (rows: OrderRow[]) => rows.reduce((a, o) => a + o.total_fcfa, 0)
const LIMIT = 200

/**
 * Commandes (lot 2, maquettes L2-1 à L2-3) : regroupées par boutique, triées et filtrées, sélection et actions en
 * icônes ; cliquer une ligne ouvre l'aperçu par-dessus la liste (valider une capture, confirmer).
 */
export function OrdersPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('orders.read')
  const canManage = permissions.has('orders.manage')
  const canDeliver = permissions.has('deliveries.manage')
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [params, setParams] = useSearchParams()
  // Recherche globale (Ctrl K) : /commandes?q=…
  const [search, setSearch] = useState(() => params.get('q') ?? '')
  const query = useDebounced(search)
  const [tab, setTab] = useState<OrderTab>(() => {
    const s = params.get('statut')
    if (s === 'received') return 'received'
    if (s === 'approved') return 'prepare'
    if (s === 'late') return 'late'
    return (ORDER_TABS.find((t) => t.id === params.get('onglet'))?.id ?? 'all') as OrderTab
  })
  const [group, setGroup] = useState('shop')
  const [sort, setSort] = useState('recent')
  const [range, setRange] = useState<DateRange>(NO_RANGE)
  const [filter, setFilter] = useState<FilterValue>((): FilterValue => {
    const shop = params.get('vendeur')
    return shop ? { shop: [shop] } : {}
  })
  const [message, setMessage] = useState<string | null>(null)
  const [courierFor, setCourierFor] = useState(false)
  const [courier, setCourier] = useState('')

  const picks = (k: string) => filter[k] ?? []
  // Une seule boutique : ses commandes sont lues à part, même plus anciennes que les 200 dernières.
  const shopId = picks('shop').length === 1 ? picks('shop')[0]! : null
  const late = tab === 'late'
  const orders = useQuery({
    // « En retard » est lu à part : ces commandes peuvent être plus anciennes que les 200 dernières.
    queryKey: ['orders', query, shopId, late, range],
    queryFn: () => listOrders(null, query, LIMIT, shopId, late, range),
    enabled: allowed,
    placeholderData: keepPreviousData,
  })
  const shops = useQuery({ queryKey: ['order_shops'], queryFn: fetchOrderShops, enabled: allowed })
  const overview = useQuery({ queryKey: ['console_overview'], queryFn: fetchOverview, enabled: allowed })
  const couriers = useQuery({ queryKey: ['couriers'], queryFn: listCouriers, enabled: canDeliver && courierFor })

  const loaded = useMemo(() => orders.data?.items ?? [], [orders.data])
  const rows = useMemo(() => {
    const keep = (k: string, v: string) => (filter[k]?.length ? filter[k].includes(v) : true)
    return loaded
      .filter(
        (o) =>
          inTab(o, tab) &&
          keep('shop', shopOf(o).id) &&
          keep('city', o.city ?? '') &&
          keep('pay', paidState(o).id) &&
          keep('mode', o.fulfillment),
      )
      .sort(SORT_BY[sort])
  }, [loaded, tab, filter, sort])
  const groups = useMemo(() => groupRows(rows, GROUP_BY[group] ?? null), [rows, group])
  const sel = useSelection(rows, idOf)
  const selected = params.get('commande')
  const select = (id: string | null) =>
    setParams((p) => {
      const next = new URLSearchParams(p)
      if (id) next.set('commande', id)
      else next.delete('commande')
      return next
    })

  // ↑ ↓ pour passer d'une commande à l'autre dans l'aperçu, Entrée pour ouvrir la fiche (hors champs de saisie).
  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      const el = e.target instanceof HTMLElement ? e.target : null
      if (!selected || (el && (el.closest('input, textarea, select') || el.isContentEditable))) return
      if (document.querySelectorAll('[role="dialog"]').length > 1) return
      const shown = groups.flatMap((g) => g.rows)
      const i = shown.findIndex((r) => r.id === selected)
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        const next = shown[Math.min(Math.max(i + (e.key === 'ArrowDown' ? 1 : -1), 0), shown.length - 1)]
        if (next) {
          e.preventDefault()
          select(next.id)
        }
      } else if (e.key === 'Enter' && !el?.closest('button, a')) {
        void navigate(`/commandes/${selected}`)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  const refresh = async (m: string) => {
    setMessage(m)
    await queryClient.invalidateQueries({ queryKey: ['orders'] })
    await queryClient.invalidateQueries({ queryKey: ['order'] })
    await queryClient.invalidateQueries({ queryKey: ['order_group'] })
    await queryClient.invalidateQueries({ queryKey: ['console_overview'] })
  }
  const picked = sel.picked
  const [printing, setPrinting] = useState<{ ids: string[] | null } | null>(null)
  // Une commande qui attend encore le paiement du client n'est pas à confirmer.
  const toConfirm = picked.filter((r) => r.status === 'received' && !r.awaiting_payment)
  const toAssign = picked.filter((r) => r.fulfillment === 'delivery' && r.handed_by === 'platform')
  const bulkConfirm = useMutation({
    mutationFn: async () => {
      let done = 0
      for (const o of toConfirm) {
        try {
          await transitionOrder(o.id, 'received', 'approved', null)
          done++
        } catch {
          // déjà traitée par un autre membre de l'équipe : ignorée
        }
      }
      return done
    },
    onSuccess: (done) => {
      sel.clear()
      const text = `${plural(done)} confirmée${done > 1 ? 's' : ''}`
      if (done > 0) showFx({ kind: 'ok', title: text }, 'ok')
      return refresh(`${text}.`)
    },
  })
  const bulkAssign = useMutation({
    mutationFn: async (courierId: string) => {
      for (const o of toAssign) await setDelivery(o.id, courierId, null)
      return toAssign.length
    },
    onSuccess: (n) => {
      setCourierFor(false)
      setCourier('')
      sel.clear()
      return refresh(`${n} livraison${n > 1 ? 's' : ''} confiée${n > 1 ? 's' : ''}.`)
    },
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Consulter les commandes ».
      </p>
    )
  }
  const counts = orders.data?.counts ?? {}
  const proofs = count(overview.data, 'proofs')
  const inThisTab = loaded.filter((o) => inTab(o, tab))
  const shopCounts = new Map(facet(inThisTab, shopOf).map((f) => [f.id, f.count]))
  const spec = (list: OrderRow[]): ExportSpec<OrderRow> => ({
    title: 'Commandes',
    subtitle: [ORDER_TABS.find((t) => t.id === tab)?.label, plural(list.length), query && `recherche « ${query} »`].filter(Boolean).join(', '),
    filename: exportName('commandes'),
    totals: true,
    rows: list,
    columns: [
      { header: 'Commande', value: (o) => o.number, width: 13 },
      { header: 'Date', value: (o) => dateTime(o.created_at), width: 16 },
      { header: 'Client', value: (o) => o.customer_name ?? '', width: 22 },
      { header: 'Vendeur', value: (o) => o.shop_name ?? 'BurkiBuy', width: 18 },
      {
        header: 'Remise',
        value: (o) => (o.fulfillment === 'delivery' ? `Livraison${o.city ? `, ${o.city}` : ''}` : 'Retrait'),
        width: 20,
      },
      { header: 'Étape', value: (o) => STATUS_LABELS[o.status], width: 16 },
      { header: 'Articles', value: (o) => o.articles, width: 9 },
      { header: 'Total (FCFA)', value: (o) => o.total_fcfa, money: true, width: 14 },
      { header: 'Payé (FCFA)', value: (o) => o.paid_fcfa, money: true, width: 14 },
      { header: 'Reste (FCFA)', value: (o) => Math.max((o.due_fcfa ?? o.total_fcfa) - o.paid_fcfa, 0), money: true, width: 14 },
    ],
  })
  const wa = picked.length === 1 ? whatsappLink(picked[0]!.phone) : null
  const total = `${plural(rows.length)}, ${money(sum(rows))}`

  return (
    <section className="v3-page ls-page">
      <h1 className="v3-sr">Commandes</h1>
      <div className="ls-top">
        {ORDER_TABS.map((t) => (
          <Chip
            key={t.id}
            active={tab === t.id}
            count={tabCount(counts, t.id, proofs, orders.data?.late ?? null, orders.data?.awaiting ?? 0)}
            onClick={() => {
              setTab(t.id)
              sel.clear()
            }}
          >
            {t.label}
          </Chip>
        ))}
        <span className="v3-grow" />
        <button
          type="button"
          className="ls-act ls-act--ink"
          title="Imprimer toutes les commandes à préparer"
          aria-label="Imprimer toutes les commandes à préparer"
          onClick={() => setPrinting({ ids: null })}
        >
          <Icon name="print" size={19} />
        </button>
        <ExportMenu compact load={() => spec(rows)} />
        {canManage && (
          <Link to="/commandes/nouvelle" className="v3-btn v3-btn--primary v3-btn-link">
            <Icon name="plus" size={16} /> Nouvelle commande
          </Link>
        )}
      </div>
      <ListBar
        search={{ placeholder: 'Numéro, client ou téléphone', value: search, onChange: setSearch }}
        group={{ value: group, options: GROUPS, onChange: setGroup }}
        sort={{ value: sort, options: SORTS, onChange: setSort }}
        filters={{
          range,
          onRange: setRange,
          value: filter,
          onChange: setFilter,
          sections: [
            { id: 'shop', label: 'Boutique', options: (shops.data ?? []).map((s) => ({ id: s.id, label: s.name, count: shopId ? undefined : (shopCounts.get(s.id) ?? 0) })) },
            { id: 'city', label: 'Ville', options: facet(inThisTab, (o) => (o.city ? { id: o.city, label: o.city } : null)) },
            { id: 'pay', label: 'Paiement', options: facet(inThisTab, paidState) },
            {
              id: 'mode',
              label: 'Remise',
              options: facet(inThisTab, (o) => ({ id: o.fulfillment, label: o.fulfillment === 'delivery' ? 'Livraison' : 'Retrait en boutique' })),
            },
          ],
        }}
        total={orders.data && total}
        result={`Voir ${plural(rows.length)}`}
        onSelectAll={rows.length ? sel.toggleAll : undefined}
      />
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {bulkConfirm.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {bulkConfirm.error.message}
        </p>
      )}
      {orders.isPending && <p className="ls-empty">Chargement…</p>}
      {orders.error && <LoadError error={orders.error} retry={() => void orders.refetch()} what="les commandes" />}
      {orders.data && rows.length === 0 && <p className="ls-empty">Aucune commande ici.</p>}
      <DataList
        label="Commandes"
        groups={groups}
        grouped={group !== 'none'}
        expandAll={Boolean(query) || Object.values(filter).some((v) => v.length > 0)}
        idOf={idOf}
        nameOf={(o) => o.number}
        selection={sel}
        currentId={selected}
        onOpen={(o) => select(o.id)}
        groupInfo={(g) => {
          const wait = g.rows.filter((o) => o.status === 'received' && !o.awaiting_payment).length
          const logo = group === 'shop' ? g.rows[0]?.shop_logo : null
          return {
            avatar: group === 'shop' ? logo ? <img className="ls-logo" src={publicUrl(logo)} alt="" /> : <Avatar name={g.label} size={36} /> : undefined,
            count: plural(g.rows.length),
            badge: wait > 0 && (
              <Pill tone="warn">
                {wait} à confirmer
              </Pill>
            ),
            total: money(sum(g.rows)),
          }
        }}
        columns={[
          {
            id: 'number',
            head: 'Commande',
            width: '150px',
            cell: (o) => (
              <>
                <b>{o.number}</b>
                <small>{dateTime(o.created_at)}</small>
              </>
            ),
          },
          {
            id: 'customer',
            head: 'Client',
            width: 'minmax(0, 1.2fr)',
            cell: (o) => (
              <>
                {o.customer_name ?? 'Client sans nom'}
                {o.pending_change && <small>Demande en attente</small>}
              </>
            ),
          },
          {
            id: 'place',
            head: 'Remise',
            width: 'minmax(0, 1.2fr)',
            cell: (o) => (
              <>
                {group === 'shop' ? (o.fulfillment === 'delivery' ? (o.city ?? 'Livraison') : 'Retrait') : (o.shop_name ?? 'BurkiBuy')}
                <small>
                  {group !== 'shop' && o.fulfillment === 'delivery' && o.city ? `${o.city}, l` : ''}
                  {group !== 'shop' && o.fulfillment === 'delivery' && o.city ? handedLabel(o, !o.shop_name).slice(1) : handedLabel(o, !o.shop_name)}
                </small>
              </>
            ),
          },
          { id: 'total', head: 'Total', width: '88px', num: true, cell: (o) => <b>{money(o.total_fcfa)}</b> },
          {
            id: 'pay',
            head: 'Paiement',
            width: '142px',
            cell: (o) => {
              const pay = payState(o)
              return (
                <Pill tone={pay.tone} icon={pay.icon}>
                  {pay.label}
                </Pill>
              )
            },
          },
          {
            id: 'step',
            head: 'Étape',
            width: '132px',
            cell: (o) => (
              <span className="v3-orow__step">
                {o.awaiting_payment ? (
                  <Pill tone="mute" icon="clock">
                    Attend le paiement
                  </Pill>
                ) : (
                  <Pill tone={statusTone(o.status)} icon={stepIcon(o.status)}>
                    {STATUS_LABELS[o.status]}
                  </Pill>
                )}
                {/* Le retard s'ajoute à l'étape au lieu de la cacher (audit, lot C1). */}
                {o.late && (
                  <Pill tone="bad" icon="clock">
                    En retard
                  </Pill>
                )}
              </span>
            ),
          },
        ]}
        actions={(o) => {
          const chat = whatsappLink(o.phone)
          return (
            <>
              <IconAction kind="view" label="Ouvrir la commande" name={o.number} to={`/commandes/${o.id}`} />
              <IconAction kind="print" name={o.number} onClick={() => setPrinting({ ids: [o.id] })} />
              {chat && <IconAction kind="chat" label="Écrire au client" name={o.number} href={chat} />}
            </>
          )
        }}
      />
      {loaded.length === LIMIT && (
        <p className="v3-hint">Les {LIMIT} commandes les plus récentes sont affichées. Pour voir les autres, choisissez une date ou une boutique dans « Filtres ».</p>
      )}
      <SelectionBar
        count={picked.length}
        label={`${plural(picked.length)}, ${money(sum(picked))}`}
        onClear={sel.clear}
        spec={() => spec(picked)}
        noPrint
        actions={[
          ...(canManage && toConfirm.length > 0
            ? [{ kind: 'confirm' as const, disabled: bulkConfirm.isPending, onClick: () => bulkConfirm.mutate() }]
            : []),
          ...(canDeliver && toAssign.length > 0 ? [{ kind: 'courier' as const, onClick: () => setCourierFor(true) }] : []),
          { kind: 'print' as const, onClick: () => setPrinting({ ids: picked.map((r) => r.id) }) },
          ...(wa ? [{ kind: 'chat' as const, onClick: () => window.open(wa, '_blank', 'noopener') }] : []),
        ]}
      />
      {courierFor && (
        <ConfirmDialog
          title="Confier à un livreur"
          confirm="Confier"
          busy={bulkAssign.isPending}
          disabled={!courier}
          error={bulkAssign.error}
          onConfirm={() => bulkAssign.mutate(courier)}
          onClose={() => setCourierFor(false)}
        >
          <p>
            {toAssign.length} livraison{toAssign.length > 1 ? 's' : ''} par BurkiBuy.
            {toAssign.length < picked.length && ' Les commandes livrées par leur boutique ou retirées sur place ne changent pas.'}
          </p>
          <label className="mm-field">
            <span>Livreur</span>
            <select className="mm-input" value={courier} onChange={(e) => setCourier(e.target.value)}>
              <option value="">{couriers.isLoading ? 'Chargement…' : 'Choisir le livreur'}</option>
              {(couriers.data ?? []).map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
        </ConfirmDialog>
      )}
      {printing && <PrintDialog ids={printing.ids} onClose={() => setPrinting(null)} onDone={(m) => setMessage(m)} />}
      {selected && (
        <Drawer wide title="Aperçu de la commande" onClose={() => select(null)}>
          <OrderPreview key={selected} id={selected} onDone={refresh} />
        </Drawer>
      )}
    </section>
  )
}

/** Aperçu par-dessus la liste : l'essentiel de la commande et les actions du moment (maquette W3-Commandes). */
function OrderPreview({ id, onDone }: { id: string; onDone: (m: string) => Promise<void> }) {
  const order = useQuery({ queryKey: ['order', id], queryFn: () => getOrder(id) })
  const review = useMutation({
    mutationFn: (v: { id: string; accept: boolean; amount?: number; reason?: string }) =>
      reviewProof(v.id, v.accept, v.amount, v.reason),
    onSuccess: (r, v) => {
      if (v.accept) showFx({ kind: 'cash', title: 'Paiement enregistré', body: `Reçu ${String(r.receipt_number ?? '')}` }, 'cash')
      onDone(
        v.accept
          ? `Paiement enregistré : reçu ${String(r.receipt_number ?? '')}.`
          : 'Capture refusée ; le client est prévenu.',
      )
    },
  })
  const transition = useMutation({
    mutationFn: (v: { from: OrderRow['status']; to: OrderRow['status'] }) => transitionOrder(id, v.from, v.to, null),
    onSuccess: (_, v) => {
      showFx({ kind: 'ok', title: `Commande : ${STATUS_LABELS[v.to]}` }, 'ok')
      onDone(`Commande : ${STATUS_LABELS[v.to]}.`)
    },
  })
  const queryClient = useQueryClient()
  const remind = useMutation({
    mutationFn: () => remindPayment(id),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['order', id] })
      await onDone('Rappel envoyé au client.')
    },
  })
  const [cancelling, setCancelling] = useState(false)
  const [reason, setReason] = useState('')
  const cancel = useMutation({
    mutationFn: (from: OrderRow['status']) => transitionOrder(id, from, 'cancelled', reason.trim()),
    onSuccess: () => onDone('Commande annulée ; le client est prévenu.'),
  })

  if (order.isError)
    return (
      <aside className="v3-preview">
        <LoadError error={order.error} retry={() => void order.refetch()} what="cette commande" />
      </aside>
    )
  const o = order.data
  if (!o) return <aside className="v3-preview v3-preview--empty">Chargement…</aside>
  const balance = o.balance_fcfa ?? Math.max((o.due_fcfa ?? o.total_fcfa) - o.paid_fcfa, 0)
  const pendingProof = o.can_review_proofs ? o.proofs?.find((p) => p.status === 'pending') : undefined
  const next = o.transitions.find(
    (t) => !['cancelled', 'correction_requested'].includes(t.to_status) && !t.blocked_reason && !t.requires_comment,
  )
  // Vente d'un vendeur : ses actions (relancer, confirmer à sa place, annuler) sont dans la carte de chaque part.
  // Lot C1 : une commande qui attend le paiement du client n'a pas encore d'action de vendeur.
  const waiting = o.awaiting_payment
  const sellers = !waiting && (o.parts > 1 || (o.shop != null && !o.shop.is_platform))
  const wa = whatsappLink(o.customer?.whatsapp ?? o.contact_phone)
  const err = review.error ?? transition.error ?? remind.error ?? cancel.error

  return (
    <aside className="v3-preview" aria-label={`Aperçu de ${o.number}`}>
      <div className="v3-preview__hero">
        <div className="v3-row">
          <b className="v3-preview__num">{o.number}</b>
          <span className="v3-grow" />
          <Link to={`/commandes/${o.id}`} className="v3-btn v3-btn--white v3-btn--sm">
            Ouvrir
            <Icon name="chev" size={14} />
          </Link>
        </div>
        <div className="v3-preview__total">
          <b>{money(o.total_fcfa)}</b>
          <span>
            Payé {money(o.paid_fcfa)} · reste {money(balance)}
            {o.fulfillment === 'delivery' && o.delivery_apart && o.delivery_fee_fcfa > 0 && ` · livreur ${money(o.delivery_fee_fcfa)}`}
          </span>
        </div>
      </div>
      <div className="v3-preview__body">
        {err && (
          <p className="mm-banner mm-banner--error" role="alert">
            {err.message}
          </p>
        )}
        <div className="v3-person">
          <Avatar name={o.customer?.name} size={40} />
          <span className="v3-grow">
            <b>{o.contact_phone === null ? 'Compte supprimé' : <CustomerPeek name={o.customer?.name ?? 'Client sans nom'} customerId={o.customer?.id} />}</b>
            <small>{o.contact_phone ?? ''}</small>
          </span>
          {wa && (
            <a className="v3-round v3-round--green" href={wa} target="_blank" rel="noreferrer" title="WhatsApp">
              <Icon name="chat" size={16} label="Écrire sur WhatsApp" />
            </a>
          )}
        </div>
        {waiting && (
          <div className="v3-preview__wait" role="status">
            <Icon name="hour" size={20} />
            <span>
              <b>En attente du paiement du client.</b>{' '}
              {o.shop?.name ?? 'La boutique'} ne prend pas le paiement à la livraison : la boutique ne voit pas encore cette
              commande et n’a rien à confirmer.
            </span>
          </div>
        )}
        {waiting && (
          <div className="v3-col">
            <button
              type="button"
              className="v3-btn v3-btn--primary v3-btn--block"
              disabled={!o.can_remind_payment || remind.isPending}
              onClick={() => remind.mutate()}
            >
              <Icon name="bell" size={16} />
              Rappeler au client de payer
            </button>
            <small className="v3-hint">
              {o.can_remind_payment
                ? 'Le client reçoit une notification avec le montant et le bouton « Payer ».'
                : o.payment_reminded_at
                  ? `Rappel envoyé à ${hm(o.payment_reminded_at)} ; un autre est possible une heure après.`
                  : 'Rappel indisponible.'}
            </small>
          </div>
        )}
        {waiting && !pendingProof && (
          <div className="v3-line">
            <span className="v3-preview__ico">
              <Icon name="receipt" size={18} />
            </span>
            <span className="v3-grow">Aucune capture reçue</span>
          </div>
        )}
        {pendingProof && (
          <div className="v3-alert">
            <PayMethod method={pendingProof.method} size={34} />
            <span>
              <b>Capture reçue</b>
              <small>
                {money(pendingProof.amount_fcfa)} déclarés · reste {money(balance)}
              </small>
            </span>
          </div>
        )}
        {pendingProof && (
          <div className="v3-row v3-row--2">
            <button
              type="button"
              className="v3-btn v3-btn--primary v3-btn--sm"
              disabled={review.isPending}
              onClick={() => review.mutate({ id: pendingProof.id, accept: true, amount: pendingProof.amount_fcfa })}
            >
              <Icon name="check" size={14} stroke={2.5} />
              Valider {money(pendingProof.amount_fcfa)}
            </button>
            <Link to={`/commandes/${o.id}`} className="v3-btn v3-btn--sm">
              Vérifier en détail
            </Link>
          </div>
        )}
        {sellers && <SellerParts id={o.id} onDone={onDone} />}
        <div className="v3-preview__items">
          <b>Articles ({o.items.reduce((a, i) => a + i.quantity, 0)})</b>
          {o.items.map((i) => (
            <div key={i.id} className="v3-line">
              <span className="v3-grow">
                <b>
                  <QuickPeek kind="product" id={i.product_id} label={i.title} />
                </b>
                <small>
                  {i.lines
                    .map((l) => [l.color_name, l.size].filter(Boolean).join(' · ') + ` × ${l.quantity}`)
                    .join(', ')}
                </small>
              </span>
              <b>{money(i.total_fcfa)}</b>
            </div>
          ))}
        </div>
        <p className="v3-preview__where">
          <Icon name={o.fulfillment === 'delivery' ? 'pin' : 'bag'} size={16} />
          {o.fulfillment === 'delivery'
            ? [o.address?.city, o.address?.district, o.address?.landmark].filter(Boolean).join(' · ') || 'Livraison'
            : `Retrait : ${o.pickup_place ?? 'à la boutique'}`}
        </p>
        {o.delivery?.courier_name && (
          <p className="v3-preview__where">
            <Icon name="truck" size={16} />
            Livreur : {o.delivery.courier_name}
          </p>
        )}
      </div>
      {waiting && (
        <div className="v3-preview__foot">
          {cancelling ? (
            <div className="v3-col">
              <label className="v3-field">
                Motif (envoyé au client)
                <input value={reason} onChange={(e) => setReason(e.target.value)} placeholder="ex. paiement non reçu" />
              </label>
              <div className="v3-row v3-row--2">
                <button
                  type="button"
                  className="v3-btn v3-btn--danger"
                  disabled={!reason.trim() || cancel.isPending}
                  onClick={() => cancel.mutate(o.status)}
                >
                  <Icon name="x" size={16} />
                  Annuler la commande
                </button>
                <button type="button" className="v3-btn" onClick={() => setCancelling(false)}>
                  Garder
                </button>
              </div>
            </div>
          ) : (
            <button type="button" className="v3-btn v3-btn--danger v3-btn--block" onClick={() => setCancelling(true)}>
              <Icon name="x" size={16} />
              Annuler la commande
            </button>
          )}
        </div>
      )}
      {next && !waiting && !(sellers && o.status === 'received') && (
        <div className="v3-preview__foot">
          <button
            type="button"
            className="v3-btn v3-btn--dark v3-btn--block"
            disabled={transition.isPending}
            onClick={() => transition.mutate({ from: o.status, to: next.to_status })}
          >
            <Icon name="check" size={16} stroke={2.5} />
            {actionLabel(next.to_status)}
          </button>
        </div>
      )}
    </aside>
  )
}
