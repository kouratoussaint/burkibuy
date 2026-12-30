import { useMutation, useQuery } from '@tanstack/react-query'
import { OrderPeek } from '../peek/Peek'
import { QuickPeek } from '../peek/QuickPeek'
import { useState } from 'react'
import { dateTime, money } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { Avatar, Pill } from '../../ui/ui'
import {
  getOrderGroup,
  handedLabel,
  type OrderGroup,
  type OrderPart,
  remindSeller,
  STATUS_LABELS,
  statusTone,
  transitionOrder,
  waitingFor,
} from './ordersApi'

/** Toute la commande d'un client, une carte par vendeur (maquette V2-W-Commandes) ; les retards d'abord. */
export function SellerParts({ id, onDone }: { id: string; onDone: (m: string) => Promise<void> }) {
  const group = useQuery({ queryKey: ['order_group', id], queryFn: () => getOrderGroup(id) })
  if (group.isError)
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {group.error.message}
      </p>
    )
  const g = group.data
  if (!g) return <p className="mm-muted">Chargement…</p>
  const parts = [...g.parts].sort((a, b) => Number(b.late) - Number(a.late))
  return (
    <div className="v3-parts">
      {parts.length > 1 && (
        <div className="v3-parts__total">
          <span>
            <b>{g.number}</b>
            <small>
              {g.customer}, {parts.length} vendeurs
            </small>
          </span>
          <b className="v3-parts__sum">{money(g.total_fcfa)}</b>
        </div>
      )}
      {parts.map((p) => (
        <Part key={p.id} group={g} part={p} current={p.id === id} onDone={onDone} />
      ))}
    </div>
  )
}

function Part({
  group,
  part: p,
  current,
  onDone,
}: {
  group: OrderGroup
  part: OrderPart
  current: boolean
  onDone: (m: string) => Promise<void>
}) {
  const [asking, setAsking] = useState(false)
  const [reason, setReason] = useState('')
  const waiting = p.status === 'received' && !p.shop.is_platform
  const act = useMutation({
    mutationFn: (a: 'remind' | 'confirm' | 'cancel') =>
      a === 'remind'
        ? remindSeller(p.id)
        : transitionOrder(p.id, p.status, a === 'confirm' ? 'approved' : 'cancelled', a === 'cancel' ? reason.trim() : null),
    onSuccess: (_, a) => {
      setAsking(false)
      return onDone(
        a === 'remind'
          ? `Rappel envoyé à ${p.shop.name}.`
          : a === 'confirm'
            ? `${p.number} confirmée à la place du vendeur.`
            : `${p.number} annulée ; le client et le vendeur sont prévenus.`,
      )
    },
  })
  return (
    <article className={`v3-part${p.late ? ' v3-part--late' : ''}`} aria-label={`${p.shop.name}, ${p.number}`}>
      <div className="v3-row">
        <Avatar name={p.shop.name} size={36} />
        <span className="v3-grow v3-part__who">
          <b>
            <QuickPeek kind="shop" id={p.shop.id} label={p.shop.name} />
          </b>
          <small>
            {current ? p.number : <OrderPeek orderId={p.id} number={p.number} />}, {handedLabel(p, p.shop.is_platform).toLowerCase()}
          </small>
        </span>
        {p.late ? <Pill tone="bad">En retard</Pill> : <Pill tone={statusTone(p.status)}>{STATUS_LABELS[p.status]}</Pill>}
      </div>
      {waiting && (
        <p className="v3-part__wait">
          <Icon name="bell" size={16} />
          <span>
            Pas confirmée depuis {waitingFor(p.created_at)}.
            {p.reminded_at && ` Rappel envoyé le ${dateTime(p.reminded_at)}.`}
          </span>
        </p>
      )}
      <dl className="v3-part__lines">
        {p.items.map((i, n) => (
          <div key={n}>
            <dt>
              {i.name}
              {i.quantity > 1 && ` × ${i.quantity}`}
            </dt>
            <dd>{money(i.total_fcfa)}</dd>
          </div>
        ))}
        {p.fulfillment === 'delivery' && (
          <div>
            <dt>Livraison, au livreur</dt>
            <dd>{money(p.delivery_fee_fcfa)}</dd>
          </div>
        )}
      </dl>
      {act.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {act.error.message}
        </p>
      )}
      {waiting && group.can_manage && !asking && (
        <div className="v3-row v3-row--2">
          <button type="button" className="v3-btn v3-btn--sm" disabled={act.isPending} onClick={() => act.mutate('remind')}>
            Relancer
          </button>
          <button
            type="button"
            className="v3-btn v3-btn--primary v3-btn--sm"
            disabled={act.isPending}
            onClick={() => act.mutate('confirm')}
          >
            Confirmer à sa place
          </button>
        </div>
      )}
      {waiting && group.can_cancel && !asking && (
        <button type="button" className="v3-btn v3-btn--sm sh-danger" onClick={() => setAsking(true)}>
          Annuler cette partie
        </button>
      )}
      {asking && (
        <div className="mm-stack">
          <label className="mm-field">
            <span>Motif (envoyé au client)</span>
            <input className="mm-input" maxLength={200} value={reason} onChange={(e) => setReason(e.target.value)} />
          </label>
          {p.paid_fcfa > 0 && <p className="mm-muted">Déjà payé : {money(p.paid_fcfa)}. Pensez à rembourser le client.</p>}
          <div className="v3-row v3-row--2">
            <button type="button" className="v3-btn v3-btn--sm" onClick={() => setAsking(false)}>
              Garder
            </button>
            <button
              type="button"
              className="v3-btn v3-btn--sm sh-danger"
              disabled={!reason.trim() || act.isPending}
              onClick={() => act.mutate('cancel')}
            >
              Annuler cette partie
            </button>
          </div>
        </div>
      )}
    </article>
  )
}
