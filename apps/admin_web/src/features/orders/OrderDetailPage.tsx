import { PlaceCard } from '../../ui/place/PlaceCard'
import { SellerParts } from './SellerParts'
import { CustomerPeek } from '../peek/Peek'
import { QuickPeek } from '../peek/QuickPeek'
import { PrintMenu } from './PrintMenu'
import { OrderEditDialog } from './OrderEditDialog'
import { CHANNEL_LABELS } from './newOrderApi'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { setDelivery } from '../deliveries/deliveriesApi'
import { PaymentsSection } from '../payments/PaymentsSection'
import { reviewProof, METHOD_NAMES } from '../v2/v2Api'
import { Icon } from '../../ui/Icon'
import { Avatar, Card, CardTitle, PayMethod, Pill } from '../../ui/ui'
import { dateTime, money, shortWhen } from '../../ui/format'
import { ProofImage, ProofReview } from './ProofReview'
import { showFx } from '../../lib/fx'
import {
  actionLabel,
  addNote,
  CHANGE_LABELS,
  decideChange,
  getOrder,
  orderSteps,
  type OrderDetail,
  type OrderStatus,
  STATUS_LABELS,
  statusTone,
  transitionOrder,
} from './ordersApi'

const at = (iso: string) => dateTime(iso)
const time = (iso: string) => dateTime(iso)

const telLink = (phone: string | null | undefined) => (phone ? `tel:${phone.replace(/\s/g, '')}` : null)
const waLink = (phone: string | null | undefined) => {
  const d = (phone ?? '').replace(/\D/g, '')
  return d ? `https://wa.me/${d}` : null
}

/** Fiche commande (maquette W3-Fiche-commande) : bandeau d'étapes, preuve de paiement, message au client, etc. */
export function OrderDetailPage() {
  const { id = '' } = useParams()
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const order = useQuery({
    queryKey: ['order', id],
    queryFn: () => getOrder(id),
    enabled: permissions.has('orders.read'),
  })
  const [message, setMessage] = useState<string | null>(null)
  const [comment, setComment] = useState('')
  const [note, setNote] = useState('')
  const [editing, setEditing] = useState(false)

  const refresh = async (m: string) => {
    setMessage(m)
    await queryClient.invalidateQueries({ queryKey: ['order', id] })
    await queryClient.invalidateQueries({ queryKey: ['orders'] })
    await queryClient.invalidateQueries({ queryKey: ['console_overview'] })
  }
  const transition = useMutation({
    mutationFn: (v: { o: OrderDetail; to: OrderStatus }) =>
      transitionOrder(v.o.id, v.o.status, v.to, comment.trim() || null),
    onSuccess: (_, v) => {
      setComment('')
      // Lot R3 : validation sonore et coche animée.
      showFx({ kind: 'ok', title: `${v.o.number} : ${STATUS_LABELS[v.to]}` }, 'ok')
      return refresh(`Commande : ${STATUS_LABELS[v.to]}.`)
    },
  })
  const review = useMutation({
    mutationFn: (v: { id: string; accept: boolean; amount?: number; reason?: string }) =>
      reviewProof(v.id, v.accept, v.amount, v.reason),
    onSuccess: (r, v) => {
      if (v.accept) showFx({ kind: 'cash', title: 'Paiement enregistré', body: `Reçu ${String(r.receipt_number ?? '')}` }, 'cash')
      return refresh(
        v.accept
          ? `Paiement enregistré : reçu ${String(r.receipt_number ?? '')}.`
          : 'Capture refusée ; le client est prévenu.',
      )
    },
  })
  const decide = useMutation({
    mutationFn: (v: { id: string; accept: boolean }) => decideChange(v.id, v.accept, comment.trim() || null),
    onSuccess: (_, v) => refresh(v.accept ? 'Demande acceptée.' : 'Demande refusée.'),
  })
  const saveNote = useMutation({
    mutationFn: () => addNote(id, note.trim()),
    onSuccess: () => {
      setNote('')
      return refresh('Note ajoutée.')
    },
  })
  const assign = useMutation({
    mutationFn: (v: { courier: string | null; date: string | null }) => setDelivery(id, v.courier, v.date),
    onSuccess: () => refresh('Livraison mise à jour.'),
  })

  if (!permissions.has('orders.read')) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Consulter les commandes ».
      </p>
    )
  }
  if (order.isError)
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {order.error.message}
      </p>
    )
  const o = order.data
  if (!o) return <p>Chargement…</p>

  const balance = o.balance_fcfa ?? Math.max((o.due_fcfa ?? o.total_fcfa) - o.paid_fcfa, 0)
  const paidPct = o.total_fcfa > 0 ? Math.min(100, Math.round((o.paid_fcfa / ((o.due_fcfa ?? o.total_fcfa) || 1)) * 100)) : 0
  const steps = orderSteps(o)
  const forward = o.transitions.filter((t) => !['cancelled', 'correction_requested'].includes(t.to_status))
  const backward = o.transitions.filter((t) => ['cancelled', 'correction_requested'].includes(t.to_status))
  const blocked = o.transitions.find((t) => t.blocked_reason)?.blocked_reason
  const proofs = o.proofs ?? []
  const pending = proofs.filter((p) => p.status === 'pending')
  const phone = o.customer?.whatsapp ?? o.contact_phone
  const error = transition.error ?? review.error ?? decide.error ?? saveNote.error ?? assign.error
  const itemsCount = o.items.reduce((a, i) => a + i.quantity, 0)
  const deleted = o.contact_phone === null

  return (
    <section className="v3-page v3-order">
      <h1 className="v3-sr">Commande {o.number}</h1>
      <div className="v3-toolbar">
        <Link to="/commandes" className="v3-btn v3-btn--sm">
          <Icon name="back" size={16} />
          Commandes
        </Link>
        <b className="v3-order__title">{o.number}</b>
        <span className="v3-grow" />
        <PrintMenu orderId={o.id} />
        {backward.map((t) => (
          <button
            key={t.to_status}
            type="button"
            className="v3-btn v3-btn--sm"
            title={t.requires_comment ? 'Écrivez d’abord le message au client' : undefined}
            disabled={transition.isPending || !!t.blocked_reason || (t.requires_comment && !comment.trim())}
            onClick={() => transition.mutate({ o, to: t.to_status })}
          >
            <Icon name={t.to_status === 'cancelled' ? 'x' : 'ret'} size={16} />
            {actionLabel(t.to_status)}
          </button>
        ))}
      </div>

      <section className="v3-hero" aria-label="Étapes et paiement">
        <div className="v3-grow">
          <div className="v3-row">
            <span className="v3-hero__chip v3-hero__chip--dark">{STATUS_LABELS[o.status]}</span>
            <span className="v3-hero__chip">
              <Icon name={o.fulfillment === 'delivery' ? 'truck' : 'bag'} size={14} />
              {o.fulfillment === 'delivery' ? 'Livraison' : 'Retrait'}
            </span>
            <span className="v3-hero__when" title={shortWhen(o.created_at)}>
              Passée le {dateTime(o.created_at)}
            </span>
          </div>
          <ol className="v3-steps" aria-label="Étapes de la commande">
            {steps.map((s) => (
              <li
                key={s.label}
                className={`v3-step v3-step--${s.state}`}
                aria-current={s.state === 'now' ? 'step' : undefined}
              >
                <span className="v3-step__dot">{s.state === 'done' && <Icon name="check" size={13} stroke={3} />}</span>
                <span className="v3-step__label">{s.label}</span>
                <span className="v3-step__at">{s.at}</span>
              </li>
            ))}
          </ol>
        </div>
        <div className="v3-hero__money">
          <span>Total</span>
          <b>{money(o.total_fcfa)}</b>
          <span>
            Payé {money(o.paid_fcfa)} · Reste <b className="v3-hero__rest">{money(balance)}</b>
          </span>
          <span className="v3-bar" aria-hidden="true">
            <i style={{ width: `${paidPct}%` }} />
          </span>
        </div>
      </section>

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
      {o.is_sample_pricing && (
        <p className="mm-banner mm-banner--warning" role="alert">
          Tarifs fictifs (grille d’essai) : ce prix n’est pas un prix de vente.
        </p>
      )}

      <div className="v3-order__grid">
        <div className="v3-col">
          {(o.parts > 1 || (o.shop != null && !o.shop.is_platform)) && (
            <Card>
              <CardTitle icon="bag">{o.parts > 1 ? 'Vendeurs de la commande' : 'Vendeur'}</CardTitle>
              <SellerParts id={o.id} onDone={refresh} />
            </Card>
          )}
          {proofs.length > 0 && (
            <Card accent={pending.length > 0 && o.can_review_proofs}>
              <CardTitle
                icon="img"
                right={pending.length > 0 ? <Pill tone="orange">À vérifier</Pill> : <Pill tone="ok">Vérifiée</Pill>}
              >
                Preuve de paiement
              </CardTitle>
              {pending.map((p) =>
                o.can_review_proofs ? (
                  <ProofReview
                    key={p.id}
                    proof={p}
                    expected={balance}
                    from={o.customer?.name}
                    busy={review.isPending}
                    onReview={(accept, amount, reason) => review.mutate({ id: p.id, accept, amount, reason })}
                  />
                ) : (
                  <p key={p.id} className="mm-muted">
                    Capture {METHOD_NAMES[p.method]} de {money(p.amount_fcfa)} en attente de vérification par la caisse.
                  </p>
                ),
              )}
              {proofs
                .filter((p) => p.status !== 'pending')
                .map((p) => (
                  <div key={p.id} className="v3-proof v3-proof--done">
                    <ProofImage path={p.image_path} height={88} />
                    <p className="v3-proof__meta">
                      <PayMethod method={p.method} size={22} /> {money(p.amount_fcfa)} ·{' '}
                      {p.status === 'validated' ? (
                        <Pill tone="ok">Validée</Pill>
                      ) : (
                        <Pill tone="bad">Refusée : {p.reject_reason ?? ''}</Pill>
                      )}
                      {p.reviewer && <small> par {p.reviewer}</small>} <small>· {at(p.created_at)}</small>
                    </p>
                  </div>
                ))}
            </Card>
          )}

          <Card>
            <CardTitle icon="msg">Message au client</CardTitle>
            {o.step_messages.length > 0 && (
              <ul className="v3-msgs">
                {[...o.step_messages]
                  .reverse()
                  .slice(0, 3)
                  .map((m, i) => (
                    <li key={i}>
                      <b>
                        {STATUS_LABELS[m.to_status]} · {time(m.at)}
                      </b>{' '}
                      — {m.message}
                      {m.author && <small> ({m.author})</small>}
                    </li>
                  ))}
              </ul>
            )}
            {o.quick_messages && o.quick_messages.length > 0 && (
              <div className="v3-quick" aria-label="Messages rapides">
                {o.quick_messages.map((q) => (
                  <button key={q} type="button" className="v3-quick__btn" onClick={() => setComment(q)}>
                    {q}
                  </button>
                ))}
              </div>
            )}
            <label className="v3-field">
              <span className="v3-sr">Message pour le client</span>
              <textarea
                className="v3-textarea"
                maxLength={200}
                rows={2}
                value={comment}
                placeholder="Ajouter une précision affichée sous l’étape (facultatif ; obligatoire pour annuler ou refuser)…"
                onChange={(e) => setComment(e.target.value)}
              />
            </label>
            <p className="v3-hint">Visible par le client dans son suivi et dans la notification.</p>
            {forward.length > 0 && (
              <div className="v3-row v3-row--wrap">
                {forward.map((t, i) => (
                  <button
                    key={t.to_status}
                    type="button"
                    className={`v3-btn${i === 0 ? ' v3-btn--primary' : ''}`}
                    title={t.blocked_reason ?? undefined}
                    disabled={
                      transition.isPending || t.blocked_reason !== null || (t.requires_comment && !comment.trim())
                    }
                    onClick={() => transition.mutate({ o, to: t.to_status })}
                  >
                    {i === 0 && <Icon name="chev" size={16} />}
                    {actionLabel(t.to_status)}
                  </button>
                ))}
              </div>
            )}
            {blocked && <p className="v3-hint">{blocked}</p>}
          </Card>

          <Card>
            <CardTitle
              icon="bag"
              right={
                o.can_edit ? (
                  <button type="button" className="v3-btn v3-btn--sm" onClick={() => setEditing(true)}>
                    Modifier
                  </button>
                ) : undefined
              }
            >
              Articles ({itemsCount})
            </CardTitle>
            {o.items.map((i) => (
              <div key={i.id} className="v3-line v3-line--big">
                <span className="v3-grow">
                  <b>
                    <QuickPeek kind="product" id={i.product_id} label={i.title} />
                  </b>
                  <small>
                    {i.lines
                      .map((l) => [l.color_name, l.size].filter(Boolean).join(' · ') + ` × ${l.quantity}`)
                      .join(', ')}
                    {i.creation_version_id ? ` · création v${i.version_no ?? '?'}` : ''}
                  </small>
                </span>
                <b>{money(i.total_fcfa)}</b>
              </div>
            ))}
            <div className="v3-sum">
              {o.fulfillment === 'delivery' && (
                <span>
                  {o.delivery_offered_fcfa
                    ? `Livraison offerte, ${money(o.delivery_offered_fcfa)} au livreur, ${o.delivery_offered_by === 'shop' ? 'payés par la boutique' : 'payés par BurkiBuy'}`
                    : `${o.delivery_apart ? 'Livraison, au livreur' : 'Livraison'} ${money(o.delivery_fee_fcfa)}`}
                </span>
              )}
              {o.discount_fcfa - o.loyalty_discount_fcfa > 0 && (
                <span>
                  Remise{o.promo_code ? ` (code ${o.promo_code})` : ''} −
                  {money(o.discount_fcfa - o.loyalty_discount_fcfa)}
                </span>
              )}
              {o.loyalty_points_used > 0 && (
                <span>
                  Points ({o.loyalty_points_used}) −{money(o.loyalty_discount_fcfa)}
                </span>
              )}
              <b>Total {money(o.total_fcfa)}</b>
              {o.loyalty_earned != null ? (
                <Pill tone="info" icon="star">
                  Points gagnés : {o.loyalty_earned > 0 ? `+${o.loyalty_earned}` : o.loyalty_earned}
                </Pill>
              ) : o.loyalty_pending ? (
                <Pill tone="warn" icon="star">
                  +{o.loyalty_pending} points en attente
                </Pill>
              ) : null}
            </div>
            {editing && (
              <OrderEditDialog
                order={o}
                onClose={() => setEditing(false)}
                onSaved={(m) => {
                  setEditing(false)
                  void refresh(m)
                }}
              />
            )}
            {o.note && <p className="v3-hint">Note du client : {o.note}</p>}
          </Card>

          <Card>
            <CardTitle icon="wallet">Encaissements</CardTitle>
            <PaymentsSection
              orderId={o.id}
              status={o.status}
              payments={o.payments}
              paid={o.paid_fcfa}
              balance={balance}
              onChanged={() => void refresh('Paiements mis à jour.')}
            />
          </Card>

          {o.change_requests.length > 0 && (
            <Card>
              <CardTitle icon="edit">Demandes de modification</CardTitle>
              {o.change_requests.map((r) => (
                <div key={r.id} className="v3-line">
                  <span className="v3-grow">
                    <Pill tone={r.status === 'pending' ? 'warn' : r.status === 'accepted' ? 'ok' : 'mute'}>
                      {CHANGE_LABELS[r.status]}
                    </Pill>{' '}
                    {r.message}
                    {r.proposed_version_no !== null && (
                      <small>
                        {' '}
                        — version {r.proposed_version_no}, écart {money(r.price_delta_fcfa ?? 0)}
                      </small>
                    )}
                    {r.decision_note && <small> — réponse : {r.decision_note}</small>}
                  </span>
                  {r.status === 'pending' && o.can_decide_changes && (
                    <span className="v3-row">
                      <button
                        type="button"
                        className="v3-btn v3-btn--primary v3-btn--sm"
                        disabled={decide.isPending}
                        onClick={() => decide.mutate({ id: r.id, accept: true })}
                      >
                        Accepter
                      </button>
                      <button
                        type="button"
                        className="v3-btn v3-btn--sm"
                        title="Écrivez le motif dans le message au client"
                        disabled={decide.isPending || !comment.trim()}
                        onClick={() => decide.mutate({ id: r.id, accept: false })}
                      >
                        Refuser
                      </button>
                    </span>
                  )}
                </div>
              ))}
            </Card>
          )}
        </div>

        <div className="v3-col">
          <Card>
            <CardTitle
              icon="user"
              right={
                o.customer?.id && permissions.has('customers.read') ? (
                  <Link className="v3-link" to={`/clients?client=${o.customer.id}`}>
                    Fiche client
                  </Link>
                ) : undefined
              }
            >
              Client
            </CardTitle>
            {deleted ? (
              <p className="mm-muted">Compte supprimé : commande gardée sans données personnelles.</p>
            ) : (
              <>
                <div className="v3-person">
                  <Avatar name={o.customer?.name} size={44} />
                  <span className="v3-grow">
                    <b>
                      <CustomerPeek name={o.customer?.name ?? 'Client sans nom'} customerId={o.customer?.id} />
                    </b>
                    <small>{o.contact_phone}</small>
                    {o.customer?.email && <small>{o.customer.email}</small>}
                    {o.channel !== 'app' && (
                      <small>
                        Saisie par la boutique ({CHANNEL_LABELS[o.channel]})
                        {o.created_by_name ? ` · ${o.created_by_name}` : ''}
                      </small>
                    )}
                  </span>
                </div>
                {o.customer_notes?.last && (
                  <div className="cn-order" role="note">
                    <Icon name="doc" size={18} />
                    <div>
                      <b>
                        {o.customer_notes.count > 1
                          ? `${o.customer_notes.count} notes sur ce client`
                          : 'Note de l’équipe sur ce client'}
                      </b>
                      <div>« {o.customer_notes.last.body} »</div>
                      <small className="mm-muted">
                        {o.customer_notes.last.author} · {dateTime(o.customer_notes.last.created_at)}
                        {o.customer?.id && permissions.has('customers.read') && (
                          <>
                            {' · '}
                            <Link className="v3-link" to={`/clients?client=${o.customer.id}`}>
                              voir les notes
                            </Link>
                          </>
                        )}
                      </small>
                    </div>
                  </div>
                )}
                <div className="v3-row v3-row--2">
                  {telLink(o.contact_phone) && (
                    <a className="v3-btn v3-btn--sm" href={telLink(o.contact_phone) ?? undefined}>
                      <Icon name="phone" size={16} />
                      Appeler
                    </a>
                  )}
                  {waLink(phone) && (
                    <a className="v3-btn v3-btn--sm" href={waLink(phone) ?? undefined} target="_blank" rel="noreferrer">
                      <Icon name="chat" size={16} />
                      WhatsApp
                    </a>
                  )}
                </div>
              </>
            )}
          </Card>

          <Card>
            <CardTitle icon={o.fulfillment === 'delivery' ? 'truck' : 'bag'}>
              {o.fulfillment === 'delivery' ? 'Livraison' : 'Retrait'}
            </CardTitle>
            {o.fulfillment === 'delivery' ? (
              <>
              <p className="v3-addr">
                {[o.address?.label, o.address?.district, o.address?.landmark].filter(Boolean).join(' · ') || '—'}
                <small>
                  {o.address?.city ?? ''} · frais {money(o.delivery_offered_fcfa || o.delivery_fee_fcfa)}
                </small>
              </p>
              <PlaceCard address={o.address} />
              </>
            ) : (
              <p className="v3-addr">{o.pickup_place ?? 'À la boutique'}</p>
            )}
            {o.fulfillment === 'delivery' && o.delivery && (
              <div className="v3-stack-sm">
                {o.delivery.can_assign ? (
                  <>
                    <label className="v3-field">
                      Livreur
                      <select
                        className="v3-select"
                        value={o.delivery.courier_id ?? ''}
                        disabled={assign.isPending}
                        onChange={(e) =>
                          assign.mutate({ courier: e.target.value || null, date: o.delivery?.date ?? null })
                        }
                      >
                        <option value="">Pas encore confiée</option>
                        {(o.delivery.couriers ?? []).map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.name}
                          </option>
                        ))}
                      </select>
                    </label>
                    <label className="v3-field">
                      Date prévue
                      <input
                        type="date"
                        className="v3-select"
                        value={o.delivery.date ?? ''}
                        disabled={assign.isPending}
                        onChange={(e) =>
                          assign.mutate({ courier: o.delivery?.courier_id ?? null, date: e.target.value || null })
                        }
                      />
                    </label>
                  </>
                ) : (
                  <p className="v3-hint">
                    {o.delivery.courier_name
                      ? `Livreur : ${o.delivery.courier_name}`
                      : 'Pas encore confiée à un livreur.'}
                    {o.delivery.date ? ` · prévue le ${o.delivery.date.split('-').reverse().join('/')}` : ''}
                  </p>
                )}
              </div>
            )}
          </Card>

          <Card>
            <CardTitle icon="clock">Historique</CardTitle>
            <ol className="v3-timeline">
              {[...o.events].reverse().map((e, i) => (
                <li key={i} className={`v3-timeline__item v3-timeline__item--${statusTone(e.to_status)}`}>
                  <b>{STATUS_LABELS[e.to_status]}</b>
                  {e.comment && <span>« {e.comment} »</span>}
                  <small>{at(e.created_at)}</small>
                </li>
              ))}
            </ol>
          </Card>

          <Card>
            <CardTitle icon="edit">Notes internes</CardTitle>
            {o.notes.map((n) => (
              <p key={n.id} className="v3-note">
                {n.body}
                <small>
                  {n.author ?? 'Équipe'} · {at(n.created_at)}
                </small>
              </p>
            ))}
            <label className="v3-field">
              <span className="v3-sr">Nouvelle note</span>
              <textarea
                className="v3-textarea"
                rows={2}
                maxLength={1000}
                placeholder="Visible seulement par l’équipe…"
                value={note}
                onChange={(e) => setNote(e.target.value)}
              />
            </label>
            <button
              type="button"
              className="v3-btn v3-btn--sm"
              disabled={!note.trim() || saveNote.isPending}
              onClick={() => saveNote.mutate()}
            >
              Ajouter la note
            </button>
          </Card>
        </div>
      </div>
    </section>
  )
}
