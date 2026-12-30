import { PrintDialog } from './PrintDialog'
import { CustomerPeek } from '../peek/Peek'
import { QuickPeek } from '../peek/QuickPeek'
import { ExportMenu } from '../../ui/ExportMenu'
import { exportName } from '../../lib/exporter'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useMemo, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { listCouriers, setDelivery } from '../deliveries/deliveriesApi'
import { fetchOverview, count, reviewProof } from '../v2/v2Api'
import { Icon, type IconName } from '../../ui/Icon'
import { LoadError } from '../../ui/LoadError'
import { Avatar, Chip, Kbd, PayMethod, Pill } from '../../ui/ui'
import { dateTime, money, dateTimeShort } from '../../ui/format'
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

/**
 * Commandes (maquette W3-Commandes) : onglets par étape avec compteurs, filtres, sélection et actions groupées,
 * aperçu de la commande choisie à droite (valider une capture, confirmer) ; ↑ ↓ pour parcourir, Entrée pour ouvrir.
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
  const [query, setQuery] = useState(() => params.get('q') ?? '')
  const [tab, setTab] = useState<OrderTab>(() => {
    const s = params.get('statut')
    if (s === 'received') return 'received'
    if (s === 'approved') return 'prepare'
    if (s === 'late') return 'late'
    return (ORDER_TABS.find((t) => t.id === params.get('onglet'))?.id ?? 'all') as OrderTab
  })
  const [checked, setChecked] = useState<Set<string>>(new Set())
  const [message, setMessage] = useState<string | null>(null)
  const [courierFor, setCourierFor] = useState(false)

  const shopId = params.get('vendeur')
  const late = tab === 'late'
  const orders = useQuery({
    // « En retard » est lu à part : ces commandes peuvent être plus anciennes que les 200 dernières.
    queryKey: ['orders', query, shopId, late],
    queryFn: () => listOrders(null, query, 200, shopId, late),
    enabled: allowed,
  })
  const shops = useQuery({ queryKey: ['order_shops'], queryFn: fetchOrderShops, enabled: allowed })
  const overview = useQuery({ queryKey: ['console_overview'], queryFn: fetchOverview, enabled: allowed })
  const couriers = useQuery({ queryKey: ['couriers'], queryFn: listCouriers, enabled: canDeliver && courierFor })

  const rows = useMemo(() => (orders.data?.items ?? []).filter((o) => inTab(o, tab)), [orders.data, tab])
  const selected = params.get('commande') ?? rows[0]?.id ?? null
  const select = (id: string) =>
    setParams((p) => {
      const next = new URLSearchParams(p)
      next.set('commande', id)
      return next
    })

  // ↑ ↓ pour parcourir, Entrée pour ouvrir la fiche (hors champs de saisie).
  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      const el = e.target instanceof HTMLElement ? e.target : null
      if (el && (el.closest('input, textarea, select, [role="dialog"]') || el.isContentEditable)) return
      const i = rows.findIndex((r) => r.id === selected)
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        const next = rows[Math.min(Math.max(i + (e.key === 'ArrowDown' ? 1 : -1), 0), rows.length - 1)]
        if (next) {
          e.preventDefault()
          select(next.id)
        }
      } else if (e.key === 'Enter' && selected && !el?.closest('button, a')) {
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
  const picked = rows.filter((r) => checked.has(r.id))
  const [printing, setPrinting] = useState<{ ids: string[] | null } | null>(null)
  const toConfirm = picked.filter((r) => r.status === 'received')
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
      setChecked(new Set())
      if (done > 0) showFx({ kind: 'ok', title: `${done} commande${done > 1 ? 's' : ''} confirmée${done > 1 ? 's' : ''}` }, 'ok')
      return refresh(`${done} commande${done > 1 ? 's' : ''} confirmée${done > 1 ? 's' : ''}.`)
    },
  })
  const bulkAssign = useMutation({
    mutationFn: async (courierId: string) => {
      for (const o of toAssign) await setDelivery(o.id, courierId, null)
      return toAssign.length
    },
    onSuccess: (n) => {
      setCourierFor(false)
      setChecked(new Set())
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
  const toggle = (id: string) =>
    setChecked((s) => {
      const n = new Set(s)
      if (n.has(id)) n.delete(id)
      else n.add(id)
      return n
    })
  const error = bulkConfirm.error ?? bulkAssign.error

  return (
    <section className="v3-orders">
      <h1 className="v3-sr">Commandes</h1>
      <div className="v3-orders__list v3-card v3-card--flush">
        <div className="v3-tabs" role="tablist" aria-label="Étapes">
          {ORDER_TABS.map((t) => {
            const n = tabCount(counts, t.id, proofs, orders.data?.late ?? null, orders.data?.awaiting ?? 0)
            return (
              <button
                key={t.id}
                type="button"
                role="tab"
                aria-selected={tab === t.id}
                className={`v3-tab${tab === t.id ? ' is-on' : ''}`}
                onClick={() => {
                  setTab(t.id)
                  setChecked(new Set())
                }}
              >
                <Icon name={t.icon} size={15} />
                {t.label}
                {n != null && <span className="v3-tab__count">{n}</span>}
              </button>
            )
          })}
        </div>
        <form
          className="v3-toolbar v3-orders__filters is-pinned"
          onSubmit={(e) => {
            e.preventDefault()
            setQuery(search.trim())
          }}
        >
          <label className="v3-input v3-input--sm v3-grow">
            <Icon name="search" />
            <input
              aria-label="Rechercher"
              placeholder="Numéro, client ou téléphone"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </label>
          <button type="submit" className="v3-btn v3-btn--sm">
            Rechercher
          </button>
          {(shops.data?.length ?? 0) > 1 && (
            <select
              className="v3-orders__shop"
              aria-label="Vendeur"
              value={shopId ?? ''}
              onChange={(e) => {
                const id = e.target.value
                setChecked(new Set())
                setParams((p) => {
                  const next = new URLSearchParams(p)
                  next.delete('commande')
                  if (id) next.set('vendeur', id)
                  else next.delete('vendeur')
                  return next
                })
              }}
            >
              <option value="">Tous les vendeurs</option>
              {(shops.data ?? []).map((s) => (
                <option key={s.id} value={s.id}>
                  {s.name}
                </option>
              ))}
            </select>
          )}
          <button type="button" className="v3-btn v3-btn--sm" onClick={() => setPrinting({ ids: null })}>
            <Icon name="print" size={14} /> Toutes les commandes à préparer
          </button>
          {canManage && (
            <Link to="/commandes/nouvelle" className="v3-btn v3-btn--sm v3-btn--primary v3-btn-link">
              + Nouvelle commande
            </Link>
          )}
          <ExportMenu
            load={() => ({
              title: 'Commandes',
              subtitle: [ORDER_TABS.find((t) => t.id === tab)?.label, query && `recherche « ${query} »`]
                .filter(Boolean)
                .join(' · '),
              filename: exportName('commandes'),
              totals: true,
              rows,
              columns: [
                { header: 'Commande', value: (o) => o.number, width: 13 },
                {
                  header: 'Date',
                  value: (o) => dateTime(o.created_at),
                  width: 16,
                },
                { header: 'Client', value: (o) => o.customer_name ?? '', width: 22 },
                { header: 'Vendeur', value: (o) => o.shop_name ?? 'BurkiBuy', width: 18 },
                {
                  header: 'Remise',
                  value: (o) => (o.fulfillment === 'delivery' ? `Livraison${o.city ? ` · ${o.city}` : ''}` : 'Retrait'),
                  width: 20,
                },
                { header: 'Étape', value: (o) => STATUS_LABELS[o.status], width: 16 },
                { header: 'Articles', value: (o) => o.articles, width: 9 },
                { header: 'Total (FCFA)', value: (o) => o.total_fcfa, money: true, width: 14 },
                { header: 'Payé (FCFA)', value: (o) => o.paid_fcfa, money: true, width: 14 },
                {
                  header: 'Reste (FCFA)',
                  value: (o) => Math.max((o.due_fcfa ?? o.total_fcfa) - o.paid_fcfa, 0),
                  money: true,
                  width: 14,
                },
              ],
            })}
          />
          {query && (
            <Chip
              active
              onClick={() => {
                setSearch('')
                setQuery('')
              }}
            >
              « {query} » ✕
            </Chip>
          )}
        </form>
        {message && (
          <p className="mm-banner mm-banner--success v3-orders__msg" role="status">
            {message}
          </p>
        )}
        {error && (
          <p className="mm-banner mm-banner--error v3-orders__msg" role="alert">
            {error.message}
          </p>
        )}
        {picked.length > 0 && (
          <div className="v3-bulk" role="region" aria-label="Actions groupées">
            <b>
              {picked.length} sélectionnée{picked.length > 1 ? 's' : ''}
            </b>
            <span className="v3-grow" />
            {canManage && toConfirm.length > 0 && (
              <button
                type="button"
                className="v3-btn v3-btn--primary v3-btn--sm"
                disabled={bulkConfirm.isPending}
                onClick={() => bulkConfirm.mutate()}
              >
                <Icon name="check" size={14} stroke={2.5} />
                Confirmer {toConfirm.length > 1 ? `les ${toConfirm.length}` : ''}
              </button>
            )}
            <button
              type="button"
              className="v3-btn v3-btn--primary v3-btn--sm"
              onClick={() => setPrinting({ ids: picked.map((r) => r.id) })}
            >
              <Icon name="print" size={14} />
              Imprimer
            </button>
            {canDeliver && toAssign.length > 0 && !courierFor && (
              <button type="button" className="v3-btn v3-btn--ghostdark v3-btn--sm" onClick={() => setCourierFor(true)}>
                <Icon name="truck" size={14} />
                Confier à un livreur
              </button>
            )}
            {courierFor && (
              <select
                className="v3-select-dark"
                aria-label="Livreur"
                defaultValue=""
                disabled={bulkAssign.isPending}
                onChange={(e) => e.target.value && bulkAssign.mutate(e.target.value)}
              >
                <option value="">{couriers.isLoading ? 'Chargement…' : 'Choisir le livreur'}</option>
                {(couriers.data ?? []).map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            )}
            <button type="button" className="v3-btn v3-btn--ghostdark v3-btn--sm" onClick={() => setChecked(new Set())}>
              Tout désélectionner
            </button>
          </div>
        )}
        <div className="v3-orders__head" aria-hidden="true">
          <span>Commande</span>
          <span>Client</span>
          <span>Vendeur</span>
          <span className="v3-num">Total</span>
          <span>Paiement</span>
          <span>Étape</span>
        </div>
        <ul className="v3-orders__rows" aria-label="Commandes">
          {rows.map((o) => {
            const pay = payState(o)
            const on = o.id === selected
            return (
              <li key={o.id} className={`v3-orow${on ? ' is-on' : ''}`} aria-current={on ? 'true' : undefined}>
                <input
                  type="checkbox"
                  className="v3-check"
                  aria-label={`Sélectionner ${o.number}`}
                  checked={checked.has(o.id)}
                  onChange={() => toggle(o.id)}
                />
                <button
                  type="button"
                  className="v3-orow__main"
                  onClick={() => {
                    // Petit écran (lot C5) : l'aperçu n'est pas affiché, la carte ouvre la commande.
                    if (window.matchMedia?.('(max-width: 1100px)').matches) void navigate(`/commandes/${o.id}`)
                    else select(o.id)
                  }}
                  onDoubleClick={() => void navigate(`/commandes/${o.id}`)}
                >
                  <span className="v3-orow__num">
                    <b>{o.number}</b>
                    <small title={dateTime(o.created_at)}>{dateTimeShort(o.created_at)}</small>
                  </span>
                  <span className="v3-orow__cust">
                    <Avatar name={o.customer_name} size={30} />
                    <span>
                      <b>{o.customer_name ?? 'Client sans nom'}</b>
                      <small>
                        {o.fulfillment === 'delivery' ? `Livraison${o.city ? ` · ${o.city}` : ''}` : `Retrait${o.shop_name ? '' : ' boutique'}`}
                        {o.pending_change ? ' · demande en attente' : ''}
                      </small>
                    </span>
                  </span>
                  <span className="v3-orow__shop">
                    <b>{o.shop_name ?? 'BurkiBuy'}</b>
                    <small>{handedLabel(o, !o.shop_name)}</small>
                  </span>
                  <b className="v3-num">{money(o.total_fcfa)}</b>
                  <span className="v3-orow__pay">
                    <PayMethod method={o.pay_method} size={24} />
                    <Pill tone={pay.tone} icon={pay.icon}>
                      {pay.label}
                    </Pill>
                  </span>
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
                </button>
              </li>
            )
          })}
          {orders.isLoading && <li className="v3-empty">Chargement…</li>}
          {orders.error && (
            <li>
              <LoadError error={orders.error} retry={() => void orders.refetch()} what="les commandes" />
            </li>
          )}
          {orders.data && rows.length === 0 && <li className="v3-empty">Aucune commande dans cet onglet.</li>}
        </ul>
        <div className="v3-orders__foot">
          {rows.length} commande{rows.length > 1 ? 's' : ''}
          <span className="v3-grow" />
          <Kbd>↑</Kbd>
          <Kbd>↓</Kbd> pour parcourir · <Kbd>Entrée</Kbd> pour ouvrir
        </div>
      </div>
      {printing && <PrintDialog ids={printing.ids} onClose={() => setPrinting(null)} onDone={(m) => setMessage(m)} />}
      {selected ? (
        <OrderPreview key={selected} id={selected} onDone={refresh} />
      ) : (
        <aside className="v3-preview v3-preview--empty">Choisissez une commande.</aside>
      )}
    </section>
  )
}

/** Aperçu à droite : l'essentiel de la commande et les actions du moment (maquette W3-Commandes). */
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
