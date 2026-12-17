import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { fcfa } from '../orders/ordersApi'
import { adjustLoyalty, getCustomerLoyalty, parseLoyalty } from '../settings/loyalty'

const day = (v: string) => new Date(v).toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' })
const longDay = (v: string) => new Date(v).toLocaleDateString('fr-FR')
const signed = (n: number) => (n > 0 ? `+${n}` : String(n))

export const customerLoyaltyKey = (id: string) => ['customer-loyalty', id]

/** Solde de points à côté du nom (pastille de la maquette FI-W-Client). */
export function LoyaltyChip({ userId }: { userId: string }) {
  const q = useQuery({ queryKey: customerLoyaltyKey(userId), queryFn: () => getCustomerLoyalty(userId) })
  if (!q.data?.enabled) return null
  return <span className="fi-chip">{q.data.balance.toLocaleString('fr-FR')} points</span>
}

/** Points d'une commande dans la liste de la fiche client (« +32 », « −200 utilisés »). */
export function useOrderPoints(userId: string) {
  const q = useQuery({ queryKey: customerLoyaltyKey(userId), queryFn: () => getCustomerLoyalty(userId) })
  const d = q.data
  return (orderId: string): string | null => {
    if (!d?.enabled) return null
    const earned = d.orders[orderId]
    if (earned !== undefined) return signed(earned)
    const pending = d.pending.find((p) => p.order_id === orderId)
    if (pending?.points) return `+${pending.points} en attente`
    const used = d.history.find((h) => h.order_id === orderId && h.kind === 'used')
    return used ? `${used.points} utilisés` : null
  }
}

/** Fiche client › Points de fidélité, avec ajustement manuel (maquette FI-W-Client validée le 17/12/2026). */
export function CustomerLoyalty({ userId }: { userId: string }) {
  const queryClient = useQueryClient()
  const q = useQuery({ queryKey: customerLoyaltyKey(userId), queryFn: () => getCustomerLoyalty(userId) })
  const [open, setOpen] = useState(false)
  const [sign, setSign] = useState<1 | -1>(1)
  const [points, setPoints] = useState('50')
  const [reason, setReason] = useState('')
  const [done, setDone] = useState<string | null>(null)
  const adjust = useMutation({
    mutationFn: () => adjustLoyalty(userId, sign * (Number(points.replace(/\D/g, '')) || 0), reason),
    onSuccess: async (balance) => {
      setOpen(false)
      setReason('')
      setDone(`Points ajustés : nouveau solde ${balance.toLocaleString('fr-FR')} points.`)
      await queryClient.invalidateQueries({ queryKey: customerLoyaltyKey(userId) })
      await queryClient.invalidateQueries({ queryKey: ['loyalty-overview'] })
    },
  })

  if (q.isError) return <p className="mm-muted">{q.error.message}</p>
  const d = q.data
  if (!d) return null
  if (!d.enabled && d.history.length === 0) return null
  const cfg = parseLoyalty(d.config)
  const pendingPts = d.pending.reduce((s, p) => s + (p.points ?? 0), 0)
  const n = Number(points.replace(/\D/g, '')) || 0
  const nextBalance = d.balance + sign * n

  return (
    <section className="mm-stack" aria-label="Points de fidélité">
      <div className="me-head">
        <h3 className="fi-h">
          <Icon name="star" size={16} /> Points de fidélité
        </h3>
        {d.can_adjust && !open && (
          <button
            type="button"
            className="mm-button mm-button--secondary"
            onClick={() => {
              setDone(null)
              setOpen(true)
            }}
          >
            <Icon name="edit" size={14} /> Ajuster
          </button>
        )}
      </div>
      {done && (
        <p className="mm-banner mm-banner--success" role="status">
          {done}
        </p>
      )}
      <div className="fi-balance">
        <div>
          <div className="fi-balance__big">
            {d.balance.toLocaleString('fr-FR')}
            <small>points</small>
          </div>
          {cfg.mode === 'value' && (
            <p className="mm-muted fi-small">= {fcfa(Math.max(d.balance, 0) * cfg.point_value)} de réduction</p>
          )}
        </div>
        <div className="mm-muted fi-small">
          {d.pending.length > 0 && (
            <div>
              En attente : <b>{pendingPts}</b> ({d.pending.length} commande{d.pending.length > 1 ? 's' : ''} en cours)
            </div>
          )}
          {d.next_expiry && (
            <div>
              Expirent le {longDay(d.next_expiry.date)} : {d.next_expiry.points}
            </div>
          )}
          {!d.can_spend && <div>Session invitée : les points s’utilisent avec un compte.</div>}
        </div>
      </div>

      {open && (
        <div className="v3-card mm-stack fi-adjust" aria-label="Ajuster les points">
          <h4 className="fi-h">
            <Icon name="edit" size={14} /> Ajuster les points
          </h4>
          <div className="fi-line">
            <div className="fi-seg" role="radiogroup" aria-label="Sens">
              <button
                type="button"
                role="radio"
                aria-checked={sign === 1}
                className={sign === 1 ? 'is-on' : ''}
                onClick={() => setSign(1)}
              >
                Ajouter
              </button>
              <button
                type="button"
                role="radio"
                aria-checked={sign === -1}
                className={sign === -1 ? 'is-on' : ''}
                onClick={() => setSign(-1)}
              >
                Retirer
              </button>
            </div>
            <input
              className="mm-input fi-num fi-num--wide"
              inputMode="numeric"
              aria-label="Nombre de points"
              value={points}
              onChange={(e) => setPoints(e.target.value)}
            />
          </div>
          <label className="mm-field">
            <span>Motif (obligatoire)</span>
            <input
              className="mm-input"
              maxLength={200}
              value={reason}
              placeholder="Geste commercial : retard de livraison"
              onChange={(e) => setReason(e.target.value)}
            />
          </label>
          <p className="mm-muted fi-small">
            Nouveau solde : {nextBalance.toLocaleString('fr-FR')} points. Noté dans le journal des opérations.
          </p>
          {adjust.error && (
            <p className="mm-banner mm-banner--error" role="alert">
              {adjust.error.message}
            </p>
          )}
          <div className="me-actions">
            <button type="button" className="mm-button mm-button--secondary" onClick={() => setOpen(false)}>
              Annuler
            </button>
            <button
              type="button"
              className="mm-button"
              disabled={adjust.isPending || n <= 0 || reason.trim().length < 3}
              onClick={() => adjust.mutate()}
            >
              <Icon name="check" size={14} /> Enregistrer
            </button>
          </div>
        </div>
      )}

      {d.history.length + d.pending.length > 0 && (
        <table className="fi-history">
          <thead>
            <tr>
              <th>Date</th>
              <th>Mouvement</th>
              <th className="num">Points</th>
              <th className="num">Solde</th>
            </tr>
          </thead>
          <tbody>
            {d.pending.map((p) => (
              <tr key={`p-${p.order_id}`}>
                <td>—</td>
                <td>Commande {p.number} · en attente</td>
                <td className="num">{p.points ? `+${p.points}` : '—'}</td>
                <td className="num">—</td>
              </tr>
            ))}
            {d.history.slice(0, 20).map((h) => (
              <tr key={h.id}>
                <td>{day(h.created_at)}</td>
                <td>{h.label}</td>
                <td className={`num ${h.points > 0 ? 'fi-plus' : 'fi-minus'}`}>{signed(h.points)}</td>
                <td className="num">{h.balance}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </section>
  )
}
