import { useQuery } from '@tanstack/react-query'
import { type CSSProperties, type ReactNode, useEffect, useId, useLayoutEffect, useRef, useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { Icon, type IconName } from '../../ui/Icon'
import { Avatar, Pill } from '../../ui/ui'
import { publicUrl } from '../catalog/api'
import { fcfa, STATUS_LABELS, statusTone, type OrderStatus } from '../orders/ordersApi'
import { METHOD_LABELS, type PaymentMethod } from '../payments/paymentsApi'
import { customerFigures, fetchCustomerPeek, fetchOrderPeek } from './peekApi'
import { dateOnly, dateTime } from '../../ui/format'
import './peek.css'

/**
 * Aperçus « client » et « commande » (D106, lot R1) : la carte rapide de la console Android, sur la console Web.
 * Un clic sur le nom du client ou le numéro de commande ouvre la carte sous le lien ; un second clic, la croix,
 * Échap ou un clic ailleurs la ferme.
 */

const day = (iso: string | null | undefined) => (iso ? dateTime(iso) : null)

export function PeekAnchor({
  label,
  icon,
  testId,
  children,
}: {
  label: string
  icon?: IconName
  testId: string
  children: (close: () => void) => ReactNode
}) {
  const [open, setOpen] = useState(false)
  const [pos, setPos] = useState<CSSProperties>({})
  const ref = useRef<HTMLSpanElement>(null)
  const panelId = useId()
  // Position fixe calculée sur le lien : la carte n'est pas coupée par un tableau qui défile.
  useLayoutEffect(() => {
    if (!open) return
    const place = () => {
      const r = ref.current?.getBoundingClientRect()
      if (!r) return
      const width = Math.min(320, window.innerWidth * 0.86)
      setPos({ top: r.bottom + 6, left: Math.max(8, Math.min(r.left, window.innerWidth - width - 8)), width })
    }
    place()
    window.addEventListener('resize', place)
    window.addEventListener('scroll', place, true)
    return () => {
      window.removeEventListener('resize', place)
      window.removeEventListener('scroll', place, true)
    }
  }, [open])
  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('keydown', onKey)
    document.addEventListener('mousedown', onDown)
    return () => {
      document.removeEventListener('keydown', onKey)
      document.removeEventListener('mousedown', onDown)
    }
  }, [open])
  return (
    <span className="pk" ref={ref}>
      <button
        type="button"
        className={`pk-link${icon ? '' : ' pk-link--name'}${open ? ' is-open' : ''}`}
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        data-testid={testId}
        onClick={(e) => {
          e.preventDefault()
          e.stopPropagation()
          setOpen((v) => !v)
        }}
      >
        {icon && <Icon name={icon} size={14} />}
        <span>{label}</span>
      </button>
      {open && (
        <span className="pk-pop" id={panelId} role="dialog" aria-label={label} style={pos}>
          {children(() => setOpen(false))}
        </span>
      )}
    </span>
  )
}

function CloseButton({ onClose }: { onClose: () => void }) {
  return (
    <button type="button" className="pk-close" aria-label="Fermer" onClick={onClose}>
      <Icon name="x" size={16} />
    </button>
  )
}

function Loading() {
  return <span className="pk-card pk-card--loading">Chargement…</span>
}

function Mini({ label, value }: { label: string; value: ReactNode }) {
  return (
    <span className="pk-mini">
      <small>{label}</small>
      <b>{value}</b>
    </span>
  )
}

function CustomerCard({
  customerId,
  orderId,
  fallbackName,
  onClose,
}: {
  customerId?: string | null
  orderId?: string | null
  fallbackName?: string | null
  onClose: () => void
}) {
  const { permissions } = useSession()
  const q = useQuery({
    queryKey: ['peek', 'customer', customerId ?? null, customerId ? null : (orderId ?? null)],
    queryFn: () => fetchCustomerPeek(customerId, orderId),
  })
  if (q.isPending) return <Loading />
  if (q.isError || !q.data) {
    return (
      <span className="pk-card pk-card--customer">
        <span className="pk-head">
          <span className="v3-grow">{q.error?.message ?? 'Client introuvable.'}</span>
          <CloseButton onClose={onClose} />
        </span>
      </span>
    )
  }
  const c = q.data
  const name = c.name ?? fallbackName ?? 'Client'
  const f = customerFigures(c)
  const canOpen = permissions.has('customers.read')
  return (
    <span className="pk-card pk-card--customer">
      <span className="pk-head">
        <Avatar name={name} size={36} />
        <span className="v3-grow">
          <b>{name}</b>
          <small>{[c.city, c.since && `client depuis le ${dateOnly(c.since)}`].filter(Boolean).join(' · ')}</small>
        </span>
        <CloseButton onClose={onClose} />
      </span>
      <span className="pk-minis">
        <Mini label="Commandes" value={f.orders} />
        <Mini label="Commandé" value={fcfa(f.ordered)} />
        <Mini label="Avis" value={c.reviews_count ?? 0} />
      </span>
      {(c.whatsapp || canOpen) && (
        <span className="pk-actions">
          {c.whatsapp && (
            <a
              className="pk-btn pk-btn--wa"
              href={`https://wa.me/${c.whatsapp.replace(/\D/g, '')}`}
              target="_blank"
              rel="noreferrer"
            >
              <Icon name="chat" size={14} />
              WhatsApp
            </a>
          )}
          {canOpen && (
            <Link className="pk-btn" to={`/clients?client=${c.id}`}>
              <Icon name="user" size={14} />
              Fiche client
            </Link>
          )}
        </span>
      )}
    </span>
  )
}

function OrderCard({ orderId, number, onClose }: { orderId: string; number?: string | null; onClose: () => void }) {
  const { permissions } = useSession()
  const q = useQuery({ queryKey: ['peek', 'order', orderId], queryFn: () => fetchOrderPeek(orderId) })
  if (q.isPending) return <Loading />
  if (q.isError || !q.data) {
    return (
      <span className="pk-card pk-card--order">
        <span className="pk-head">
          <span className="v3-grow">{q.error?.message ?? 'Commande introuvable.'}</span>
          <CloseButton onClose={onClose} />
        </span>
      </span>
    )
  }
  const o = q.data
  const paid = o.paid_fcfa ?? 0
  const status = o.status as OrderStatus
  const method = o.pay_method ? (METHOD_LABELS[o.pay_method as PaymentMethod] ?? null) : null
  const articles = o.articles ?? 0
  return (
    <span className="pk-card pk-card--order">
      <span className="pk-head">
        <b className="v3-grow">Commande {o.number || number}</b>
        <Pill tone={statusTone(status)}>{STATUS_LABELS[status] ?? o.status}</Pill>
        <CloseButton onClose={onClose} />
      </span>
      <small className="pk-sub">
        {[
          `Passée le ${day(o.created_at)}`,
          o.fulfillment === 'pickup' ? 'retrait boutique' : `livraison${o.city ? ` · ${o.city}` : ''}`,
          paid >= (o.due_fcfa ?? o.total_fcfa) && o.total_fcfa > 0
            ? `payée${method ? ` ${method}` : ''}`
            : `reste ${fcfa((o.due_fcfa ?? o.total_fcfa) - paid)}`,
        ].join(' · ')}
      </small>
      <span className="pk-items">
        {(o.thumbs ?? []).map((t) => (
          <img key={t} src={publicUrl(t)} alt="" width={40} height={40} loading="lazy" />
        ))}
        <small className="v3-grow">
          {articles} article{articles > 1 ? 's' : ''}
        </small>
        <b>{fcfa(o.total_fcfa)}</b>
      </span>
      {permissions.has('orders.read') && (
        <span className="pk-actions">
          <Link className="pk-btn" to={`/commandes/${o.id}`}>
            <Icon name="box" size={14} />
            Ouvrir la commande
          </Link>
        </span>
      )}
    </span>
  )
}

/** Lien « client » : par l'id du client, sinon par sa commande. */
export function CustomerPeek({
  name,
  customerId,
  orderId,
}: {
  name?: string | null
  customerId?: string | null
  orderId?: string | null
}) {
  if (!customerId && !orderId) return <span>{name ?? 'Client'}</span>
  const label = name ?? 'Client'
  return (
    <PeekAnchor label={label} icon="user" testId={`peek-customer-${customerId ?? orderId}`}>
      {(close) => <CustomerCard customerId={customerId} orderId={orderId} fallbackName={name} onClose={close} />}
    </PeekAnchor>
  )
}

/** Lien « commande ». */
export function OrderPeek({ orderId, number }: { orderId: string; number?: string | null }) {
  return (
    <PeekAnchor label={number ?? 'Commande'} icon="box" testId={`peek-order-${orderId}`}>
      {(close) => <OrderCard orderId={orderId} number={number} onClose={close} />}
    </PeekAnchor>
  )
}

/** Les deux liens côte à côte, comme sur Android. */
export function PeekLinks({
  customerName,
  customerId,
  orderId,
  orderNumber,
}: {
  customerName?: string | null
  customerId?: string | null
  orderId?: string | null
  orderNumber?: string | null
}) {
  return (
    <span className="pk-links">
      <CustomerPeek name={customerName} customerId={customerId} orderId={orderId} />
      {orderId && <OrderPeek orderId={orderId} number={orderNumber} />}
    </span>
  )
}
