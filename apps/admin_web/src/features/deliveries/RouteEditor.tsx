import { useState } from 'react'
import { Icon } from '../../ui/Icon'
import { type Delivery, moveItem } from './deliveriesApi'

/**
 * « Ordonner ma tournée » sur la console Web (10.8, lot R1) : même ordre que sur Android (`set_route_order`).
 * Glisser une livraison sur une autre pour prendre sa place, ou utiliser les flèches (clavier).
 */
export function RouteEditor({
  rows,
  busy,
  onSave,
  onCancel,
}: {
  rows: Delivery[]
  busy: boolean
  onSave: (ids: string[]) => void
  onCancel: () => void
}) {
  const [order, setOrder] = useState(rows)
  const [dragging, setDragging] = useState<number | null>(null)
  const [target, setTarget] = useState<number | null>(null)
  const place = (d: Delivery) => {
    const a = (d.address ?? {}) as Record<string, unknown>
    return ['city', 'district', 'landmark']
      .map((k) => a[k])
      .filter((v): v is string => typeof v === 'string' && v.length > 0)
      .join(' · ')
  }
  return (
    <div className="mm-tile mm-stack" aria-label="Ordonner ma tournée">
      <h2>Ordonner ma tournée</h2>
      <p className="mm-muted">Glissez une livraison sur une autre pour changer l’ordre, ou utilisez les flèches.</p>
      <ol className="route-list">
        {order.map((d, i) => (
          <li
            key={d.id}
            className={`route-item${dragging === i ? ' is-dragging' : ''}${target === i && dragging !== i ? ' is-target' : ''}`}
            draggable
            data-testid={`route-${d.number}`}
            onDragStart={(e) => {
              setDragging(i)
              e.dataTransfer.effectAllowed = 'move'
              e.dataTransfer.setData('text/plain', String(i))
            }}
            onDragOver={(e) => {
              e.preventDefault()
              setTarget(i)
            }}
            onDragLeave={() => setTarget((t) => (t === i ? null : t))}
            onDrop={(e) => {
              e.preventDefault()
              const from = dragging ?? Number(e.dataTransfer.getData('text/plain'))
              setOrder((o) => moveItem(o, from, i))
              setDragging(null)
              setTarget(null)
            }}
            onDragEnd={() => {
              setDragging(null)
              setTarget(null)
            }}
          >
            <span className="route-item__pos">{i + 1}</span>
            <span className="v3-grow">
              <b>
                {d.number} · {d.customer_name ?? 'Client'}
              </b>
              <small>{place(d) || 'adresse non précisée'}</small>
            </span>
            <button
              type="button"
              className="route-item__move"
              aria-label={`Monter ${d.number}`}
              disabled={i === 0 || busy}
              onClick={() => setOrder((o) => moveItem(o, i, i - 1))}
            >
              <Icon name="up" size={16} />
            </button>
            <button
              type="button"
              className="route-item__move"
              aria-label={`Descendre ${d.number}`}
              disabled={i === order.length - 1 || busy}
              onClick={() => setOrder((o) => moveItem(o, i, i + 1))}
            >
              <Icon name="down" size={16} />
            </button>
          </li>
        ))}
      </ol>
      <div className="mm-row">
        <button type="button" className="mm-button" disabled={busy} onClick={() => onSave(order.map((d) => d.id))}>
          Enregistrer la tournée
        </button>
        <button type="button" className="mm-button mm-button--ghost" disabled={busy} onClick={onCancel}>
          Annuler
        </button>
      </div>
    </div>
  )
}
