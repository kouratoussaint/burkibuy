import { PaymentsSection } from '../payments/PaymentsSection'
import { PaymentLogo } from '../../components/PaymentLogo'
import { ProofCard } from '../v2/CapturesPage'
import { reviewProof } from '../v2/v2Api'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import {
  actionLabel,
  addNote,
  CHANGE_LABELS,
  decideChange,
  fcfa,
  getOrder,
  listOrders,
  type OrderDetail,
  type OrderStatus,
  STATUS_LABELS,
  transitionOrder,
} from './ordersApi'

const date = (iso: string) => new Date(iso).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })

/** Commandes (lot 6.7) : liste filtrable et fiche équipe ; actions contrôlées par le serveur. */
export function OrdersPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('orders.read')

  const [params] = useSearchParams()
  // Recherche globale (Ctrl K) : /commandes?q=…
  const [search, setSearch] = useState(() => params.get('q') ?? '')
  const [query, setQuery] = useState(() => params.get('q') ?? '')
  const [status, setStatus] = useState<OrderStatus | null>(() => {
    const s = params.get('statut')
    return s && s in STATUS_LABELS ? (s as OrderStatus) : null
  })
  const [selected, setSelected] = useState<string | null>(params.get('commande'))
  const [bulk, setBulk] = useState<string | null>(null)
  const queryClient = useQueryClient()
  const orders = useQuery({
    queryKey: ['orders', status, query],
    queryFn: () => listOrders(status, query),
    enabled: allowed,
  })

  const received = (orders.data?.items ?? []).filter((o) => o.status === 'received')
  const confirmAll = async () => {
    setBulk('Confirmation en cours…')
    let done = 0
    for (const o of received) {
      try {
        await transitionOrder(o.id, 'received', 'approved', null)
        done++
      } catch {
        // commande déjà traitée par un autre membre de l'équipe : ignorée
      }
    }
    setBulk(`${done} commande${done > 1 ? 's' : ''} confirmée${done > 1 ? 's' : ''}.`)
    await queryClient.invalidateQueries({ queryKey: ['orders'] })
  }

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Consulter les commandes ».
      </p>
    )
  }
  const counts = orders.data?.counts ?? {}
  const total = Object.values(counts).reduce((a, b) => a + b, 0)
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Commandes</h1>
        {permissions.has('orders.manage') && received.length > 0 && (
          <button type="button" className="mm-button" onClick={() => void confirmAll()}>
            Confirmer les {received.length} commande{received.length > 1 ? 's' : ''} reçue
            {received.length > 1 ? 's' : ''}
          </button>
        )}
      </header>
      {bulk && (
        <p className="mm-banner mm-banner--success" role="status">
          {bulk}
        </p>
      )}
      <form
        className="mm-row"
        onSubmit={(e) => {
          e.preventDefault()
          setQuery(search.trim())
        }}
      >
        <input
          className="mm-input"
          aria-label="Rechercher"
          placeholder="Numéro, client ou téléphone"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <select
          className="mm-input"
          aria-label="Statut"
          value={status ?? ''}
          onChange={(e) => setStatus((e.target.value || null) as OrderStatus | null)}
        >
          <option value="">Toutes ({total})</option>
          {(Object.keys(STATUS_LABELS) as OrderStatus[]).map((s) => (
            <option key={s} value={s}>
              {STATUS_LABELS[s]} ({counts[s] ?? 0})
            </option>
          ))}
        </select>
        <button type="submit" className="mm-button mm-button--secondary">
          Rechercher
        </button>
      </form>
      {orders.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {orders.error.message}
        </p>
      )}
      <div className="mm-tile mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Commande</th>
              <th>Client</th>
              <th>Date</th>
              <th>Statut</th>
              <th>Montant</th>
            </tr>
          </thead>
          <tbody>
            {(orders.data?.items ?? []).map((o) => (
              <tr
                key={o.id}
                aria-selected={o.id === selected}
                onClick={() => setSelected(o.id)}
                style={{ cursor: 'pointer' }}
              >
                <td>
                  {o.number}{' '}
                  {o.pending_change && <span className="mm-badge mm-badge--warning">Demande en attente</span>}
                </td>
                <td>{o.customer_name ?? 'Client sans nom'}</td>
                <td>{date(o.created_at)}</td>
                <td>
                  <span className="mm-badge">{STATUS_LABELS[o.status]}</span>
                </td>
                <td>
                  {fcfa(o.total_fcfa)}{' '}
                  {o.is_sample_pricing && <span className="mm-badge mm-badge--error">Tarifs fictifs</span>}
                </td>
              </tr>
            ))}
            {orders.data?.items.length === 0 && (
              <tr>
                <td colSpan={5}>Aucune commande.</td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
      {selected && <OrderPanel key={selected} id={selected} />}
    </section>
  )
}

function OrderPanel(props: { id: string }) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const order = useQuery({ queryKey: ['order', props.id], queryFn: () => getOrder(props.id) })
  const [message, setMessage] = useState<string | null>(null)
  const [reason, setReason] = useState('')
  const [note, setNote] = useState('')
  const refresh = async (m: string) => {
    setMessage(m)
    setReason('')
    await queryClient.invalidateQueries({ queryKey: ['order', props.id] })
    await queryClient.invalidateQueries({ queryKey: ['orders'] })
  }
  const transition = useMutation({
    mutationFn: (v: { o: OrderDetail; to: OrderStatus }) =>
      transitionOrder(v.o.id, v.o.status, v.to, reason.trim() || null),
    onSuccess: (_, v) => refresh(`Commande : ${STATUS_LABELS[v.to]}.`),
  })
  const decide = useMutation({
    mutationFn: (v: { id: string; accept: boolean }) => decideChange(v.id, v.accept, reason.trim() || null),
    onSuccess: (_, v) => refresh(v.accept ? 'Demande acceptée.' : 'Demande refusée.'),
  })
  const saveNote = useMutation({
    mutationFn: () => addNote(props.id, note.trim()),
    onSuccess: async () => {
      setNote('')
      await refresh('Note ajoutée.')
    },
  })
  const review = useMutation({
    mutationFn: (v: { id: string; accept: boolean; amount?: number; reason?: string }) =>
      reviewProof(v.id, v.accept, v.amount, v.reason),
    onSuccess: (r, v) =>
      refresh(
        v.accept
          ? `Paiement enregistré : reçu ${String(r.receipt_number ?? '')}.`
          : 'Capture refusée ; le client est prévenu.',
      ),
  })
  const error = transition.error ?? decide.error ?? saveNote.error ?? review.error
  if (order.isError) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {order.error.message}
      </p>
    )
  }
  const o = order.data
  if (!o) return <p>Chargement…</p>
  return (
    <div className="mm-tile mm-stack" aria-label={`Commande ${o.number}`}>
      <h2>
        {o.number} · {STATUS_LABELS[o.status]}
      </h2>
      <p className="mm-muted">Passée le {date(o.created_at)}</p>
      {o.is_sample_pricing && (
        <p className="mm-banner mm-banner--warning" role="alert">
          Tarifs fictifs (grille d’essai) : ce prix n’est pas un prix de vente.
        </p>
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
      <h3>Client</h3>
      <p>
        {o.contact_phone === null
          ? 'Compte supprimé : commande gardée sans données personnelles.'
          : `${o.customer?.name ?? 'Client sans nom'} · ${o.customer?.email ?? ''} · contact : ${o.contact_phone}`}
        {o.customer?.id && permissions.has('customers.read') && (
          <>
            {' · '}
            <Link to={`/clients?client=${o.customer.id}`}>Fiche client</Link>
          </>
        )}
      </p>
      <h3>Articles</h3>
      <ul>
        {o.items.map((i) => (
          <li key={i.id}>
            <strong>{i.title}</strong> ({i.product_name}
            {i.creation_version_id ? `, création v${i.version_no ?? '?'}` : ', modèle'}) —{' '}
            {i.lines.map((l) => `${[l.size, l.color_name].filter(Boolean).join(' · ')} × ${l.quantity}`).join(', ')} —{' '}
            {fcfa(i.total_fcfa)}
          </li>
        ))}
      </ul>
      <p>
        {o.fulfillment === 'delivery'
          ? `Livraison : ${[o.address?.label, o.address?.city, o.address?.district, o.address?.landmark].filter(Boolean).join(' · ')} (${fcfa(o.delivery_fee_fcfa)})`
          : `Retrait : ${o.pickup_place ?? 'à la boutique'}`}
        {o.note && ` · Note du client : ${o.note}`}
      </p>
      <p>
        <strong>Total : {fcfa(o.total_fcfa)}</strong> · paiement à la réception
      </p>
      <PaymentsSection
        orderId={o.id}
        status={o.status}
        payments={o.payments}
        paid={o.paid_fcfa}
        balance={o.balance_fcfa ?? Math.max(o.total_fcfa - o.paid_fcfa, 0)}
        onChanged={() => void queryClient.invalidateQueries({ queryKey: ['order', o.id] })}
      />
      {o.proofs && o.proofs.length > 0 && (
        <>
          <h3>Captures de paiement</h3>
          <div className="mm-media-grid">
            {o.proofs.map((p) =>
              p.status === 'pending' && o.can_review_proofs ? (
                <ProofCard
                  key={p.id}
                  proof={p}
                  title={`Envoyée le ${date(p.created_at)}`}
                  busy={review.isPending}
                  onReview={(accept, amount, why) => review.mutate({ id: p.id, accept, amount, reason: why })}
                />
              ) : (
                <p key={p.id} className="mm-card">
                  <PaymentLogo method={p.method} />
                  {fcfa(p.amount_fcfa)} déclarés ·{' '}
                  {p.status === 'validated'
                    ? 'validée'
                    : p.status === 'rejected'
                      ? `refusée : ${p.reject_reason ?? ''}`
                      : 'à vérifier'}
                  {p.reviewer && ` · par ${p.reviewer}`}
                </p>
              ),
            )}
          </div>
        </>
      )}
      <label className="mm-field">
        <span>Message pour le client (facultatif ; obligatoire pour une correction, une annulation ou un refus)</span>
        <textarea
          className="mm-input"
          maxLength={200}
          rows={2}
          value={reason}
          onChange={(e) => setReason(e.target.value)}
        />
        <small className="mm-muted">Visible par le client dans son suivi et dans la notification.</small>
      </label>
      {o.quick_messages && o.quick_messages.length > 0 && (
        <div className="mm-row" aria-label="Messages rapides">
          {o.quick_messages.map((q) => (
            <button key={q} type="button" className="mm-button mm-button--secondary" onClick={() => setReason(q)}>
              {q}
            </button>
          ))}
        </div>
      )}
      {o.change_requests.length > 0 && (
        <>
          <h3>Demandes de modification</h3>
          <ul>
            {o.change_requests.map((r) => (
              <li key={r.id}>
                <span className="mm-badge">{CHANGE_LABELS[r.status]}</span> {r.message}
                {r.proposed_version_no !== null &&
                  ` — version ${r.proposed_version_no} proposée, écart ${fcfa(r.price_delta_fcfa ?? 0)}`}
                {r.decision_note && ` — réponse : ${r.decision_note}`}
                {r.status === 'pending' && o.can_decide_changes && (
                  <span className="mm-row">
                    <button
                      type="button"
                      className="mm-button"
                      disabled={decide.isPending}
                      onClick={() => decide.mutate({ id: r.id, accept: true })}
                    >
                      Accepter
                    </button>
                    <button
                      type="button"
                      className="mm-button mm-button--secondary"
                      disabled={decide.isPending || !reason.trim()}
                      onClick={() => decide.mutate({ id: r.id, accept: false })}
                    >
                      Refuser (motif requis)
                    </button>
                  </span>
                )}
              </li>
            ))}
          </ul>
        </>
      )}
      {o.transitions.length > 0 && (
        <div className="mm-row">
          {o.transitions.map((t) => (
            <button
              key={t.to_status}
              type="button"
              className={t.to_status === 'cancelled' ? 'mm-button mm-button--secondary' : 'mm-button'}
              title={t.blocked_reason ?? undefined}
              disabled={transition.isPending || t.blocked_reason !== null || (t.requires_comment && !reason.trim())}
              onClick={() => transition.mutate({ o, to: t.to_status })}
            >
              {actionLabel(t.to_status)}
            </button>
          ))}
        </div>
      )}
      {o.transitions.some((t) => t.blocked_reason) && (
        <p className="mm-muted">{o.transitions.find((t) => t.blocked_reason)?.blocked_reason}</p>
      )}
      <h3>Notes internes</h3>
      <ul>
        {o.notes.map((n) => (
          <li key={n.id}>
            {n.body}{' '}
            <small className="mm-muted">
              — {n.author ?? 'Équipe'}, {date(n.created_at)}
            </small>
          </li>
        ))}
      </ul>
      <div className="mm-row">
        <input
          className="mm-input"
          aria-label="Nouvelle note"
          placeholder="Note non visible du client"
          maxLength={1000}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
        <button
          type="button"
          className="mm-button mm-button--secondary"
          disabled={!note.trim() || saveNote.isPending}
          onClick={() => saveNote.mutate()}
        >
          Ajouter la note
        </button>
      </div>
      <h3>Historique</h3>
      <ul>
        {[...o.events].reverse().map((e, i) => (
          <li key={i}>
            {e.comment ?? STATUS_LABELS[e.to_status]}{' '}
            {e.comment && o.step_messages.some((m) => m.to_status === e.to_status && m.message === e.comment) && (
              <span className="mm-badge">Vu par le client</span>
            )}{' '}
            <small className="mm-muted">
              — {STATUS_LABELS[e.to_status]}, {date(e.created_at)}
            </small>
          </li>
        ))}
      </ul>
    </div>
  )
}
