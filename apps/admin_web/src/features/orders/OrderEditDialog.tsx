import { useMutation } from '@tanstack/react-query'
import { useState } from 'react'
import { money } from '../../ui/format'
import { ArticlePicker, type PickedArticle } from './ArticlePicker'
import { type OrderDetail, updateOrder } from './ordersApi'

type Line = OrderDetail['edit_lines'][number]

const sameLines = (a: Line[], b: Line[]) =>
  JSON.stringify(a.map((l) => [l.variant_id, l.quantity]).sort()) ===
  JSON.stringify(b.map((l) => [l.variant_id, l.quantity]).sort())

/** Lot C2 : modifier une commande avant sa préparation. Les prix sont recalculés par le serveur à l'enregistrement. */
export function OrderEditDialog({
  order,
  onClose,
  onSaved,
}: {
  order: OrderDetail
  onClose: () => void
  onSaved: (message: string) => void
}) {
  const [lines, setLines] = useState<Line[]>(order.edit_lines)
  const [fee, setFee] = useState(order.delivery_fee_fcfa)
  const [discount, setDiscount] = useState(order.discount_fcfa)
  const [reason, setReason] = useState('')
  const linesChanged = !sameLines(lines, order.edit_lines)
  const changed = linesChanged || fee !== order.delivery_fee_fcfa || discount !== order.discount_fcfa

  const save = useMutation({
    mutationFn: () =>
      updateOrder(order.id, {
        lines: linesChanged ? lines : null,
        deliveryFee: order.fulfillment === 'delivery' && fee !== order.delivery_fee_fcfa ? fee : null,
        discount: discount !== order.discount_fcfa ? discount : null,
        reason,
      }),
    onSuccess: (r) => onSaved(`Commande modifiée : nouveau total ${money(r.total_fcfa)}. Le client est prévenu.`),
  })
  const setQty = (i: number, q: number) =>
    setLines((ls) => (q <= 0 ? ls.filter((_, j) => j !== i) : ls.map((l, j) => (j === i ? { ...l, quantity: q } : l))))
  const add = async (a: PickedArticle) => {
    setLines((ls) => {
      const i = ls.findIndex((l) => l.variant_id === a.variantId)
      if (i >= 0) return ls.map((l, j) => (j === i ? { ...l, quantity: l.quantity + a.quantity } : l))
      return [
        ...ls,
        {
          product_id: a.productId,
          product_name: a.productName,
          variant_id: a.variantId,
          color: a.color,
          size: a.size,
          quantity: a.quantity,
        },
      ]
    })
    return Promise.resolve()
  }

  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-dialog--wide mm-stack no-page"
        role="dialog"
        aria-modal="true"
        aria-labelledby="order-edit-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (changed && lines.length > 0) save.mutate()
        }}
      >
        <h2 id="order-edit-title">Modifier la commande {order.number}</h2>
        <ul className="no-lines">
          {lines.map((l, i) => (
            <li key={l.variant_id}>
              <span className="no-lines__name">
                <strong>{l.product_name}</strong>
                <span className="mm-muted">{[l.color, l.size].filter(Boolean).join(' · ') || 'Unique'}</span>
              </span>
              <span className="oe-qty">
                <button
                  type="button"
                  className="mm-button mm-button--ghost"
                  aria-label={`Une de moins : ${l.product_name}`}
                  onClick={() => setQty(i, l.quantity - 1)}
                >
                  −
                </button>
                <b aria-label={`Quantité ${l.product_name}`}>{l.quantity}</b>
                <button
                  type="button"
                  className="mm-button mm-button--ghost"
                  aria-label={`Une de plus : ${l.product_name}`}
                  onClick={() => setQty(i, l.quantity + 1)}
                >
                  +
                </button>
              </span>
            </li>
          ))}
        </ul>
        {lines.length === 0 && (
          <p className="mm-banner mm-banner--info">
            Gardez au moins un article (pour tout retirer, annulez la commande).
          </p>
        )}
        <ArticlePicker onAdd={add} />
        <div className="mm-row">
          {order.fulfillment === 'delivery' && (
            <label className="mm-field">
              <span>Frais de livraison (FCFA)</span>
              <input
                className="mm-input"
                type="number"
                min={0}
                value={fee}
                onChange={(e) => setFee(Math.max(0, Number(e.target.value) || 0))}
              />
            </label>
          )}
          <label className="mm-field">
            <span>Remise (FCFA)</span>
            <input
              className="mm-input"
              type="number"
              min={0}
              value={discount}
              onChange={(e) => setDiscount(Math.max(0, Number(e.target.value) || 0))}
            />
          </label>
        </div>
        <label className="mm-field">
          <span>Motif (visible par le client)</span>
          <input
            className="mm-input"
            maxLength={300}
            value={reason}
            placeholder="Ex. : le client a changé de taille"
            onChange={(e) => setReason(e.target.value)}
          />
        </label>
        <p className="mm-muted">
          Les prix sont recalculés à l’enregistrement ; la réservation de stock suit les nouvelles quantités.
        </p>
        {save.error && (
          <p className="mm-banner mm-banner--error" role="alert">
            {save.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <button type="button" className="mm-button mm-button--secondary" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={!changed || lines.length === 0 || save.isPending}>
            Enregistrer
          </button>
        </div>
      </form>
    </div>
  )
}
