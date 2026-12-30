import { useQuery } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import { Link } from 'react-router'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { dateOnly, money } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { publicUrl } from '../catalog/api'
import { STATUS_LABELS, type OrderStatus } from '../orders/ordersApi'
import { PeekAnchor } from './Peek'

/**
 * Aperçu d'un article, d'une boutique, d'une commande ou d'un client à l'appui sur son nom (B88), dans la console,
 * dans Ma boutique et sur le site. Une seule fonction serveur, `peek` : elle vérifie les droits selon le côté
 * et ne renvoie que ce que la personne peut voir (jamais le téléphone du client au vendeur).
 */
export type PeekKind = 'product' | 'shop' | 'order' | 'customer'
export type PeekSide = 'team' | 'shop' | 'client'

interface PeekData {
  id?: string
  slug?: string
  name?: string
  number?: string
  thumb?: string | null
  logo_path?: string | null
  thumbs?: string[]
  price_fcfa?: number
  varies?: boolean
  rating?: number | null
  reviews?: number
  in_stock?: boolean
  shop?: string
  verified?: boolean
  city?: string | null
  sold?: number | null
  stock?: number | null
  products?: number
  status?: string
  created_at?: string
  since?: string | null
  articles?: number
  total_fcfa?: number
  customer?: string
  stats?: { orders_count?: number; ordered_fcfa?: number }
  reviews_count?: number
  can_open?: boolean
}

async function fetchPeek(kind: PeekKind, id: string, side: PeekSide): Promise<PeekData | null> {
  const { data, error } = await supabase.rpc('peek', { p_kind: kind, p_id: id, p_side: side })
  if (error) throw new Error(toFrench(error))
  return data as PeekData | null
}

/** Page complète, selon le côté ; null : pas de bouton. */
function pageOf(kind: PeekKind, side: PeekSide, d: PeekData, id: string): [string, string] | null {
  if (kind === 'product') {
    if (side === 'client') return d.slug ? [`/article/${d.slug}`, 'Voir l’article'] : null
    if (!d.can_open) return null
    return [side === 'shop' ? `/ma-boutique/articles/${id}` : `/catalogue/produits/${id}`, 'Ouvrir l’article']
  }
  if (kind === 'shop') {
    if (side === 'client') return [`/boutique/${d.id ?? id}`, 'Voir la boutique']
    return d.can_open ? [`/vendeurs?q=${encodeURIComponent(d.name ?? '')}`, 'Fiche boutique'] : null
  }
  if (kind === 'order') {
    const base = { team: '/commandes', shop: '/ma-boutique/commandes', client: '/commande' }[side]
    return [`${base}/${id}`, 'Ouvrir la commande']
  }
  return null
}

function Mini({ label, value }: { label: string; value: ReactNode }) {
  return (
    <span className="pk-mini">
      <small>{label}</small>
      <b>{value}</b>
    </span>
  )
}

const GONE: Record<PeekKind, string> = {
  product: 'Cet article n’est plus en vente.',
  shop: 'Cette boutique n’est plus en ligne.',
  order: 'Commande introuvable.',
  customer: 'Client introuvable.',
}

export function QuickCard({ kind, id, side, onClose }: { kind: PeekKind; id: string; side: PeekSide; onClose: () => void }) {
  const q = useQuery({ queryKey: ['peek', side, kind, id], queryFn: () => fetchPeek(kind, id, side) })
  if (q.isPending) return <span className="pk-card pk-card--loading">Chargement…</span>
  const d = q.data
  const close = (
    <button type="button" className="pk-close" aria-label="Fermer" onClick={onClose}>
      <Icon name="x" size={16} />
    </button>
  )
  if (!d) {
    return (
      <span className={`pk-card pk-card--${kind}`}>
        <span className="pk-head">
          <span className="pk-grow">{q.error?.message ?? GONE[kind]}</span>
          {close}
        </span>
      </span>
    )
  }
  const page = pageOf(kind, side, d, id)
  const pic = kind === 'product' ? d.thumb : kind === 'shop' ? d.logo_path : null
  const title = kind === 'order' ? `Commande ${d.number ?? ''}` : (d.name ?? '')
  const sub = {
    product: [d.shop, d.city],
    shop: [d.verified && 'Boutique vérifiée', d.city],
    order: [d.status && STATUS_LABELS[d.status as OrderStatus], d.created_at && `passée le ${dateOnly(d.created_at)}`, d.customer],
    customer: [d.city, d.since && `client depuis le ${dateOnly(d.since)}`],
  }[kind].filter(Boolean)
  const note = d.rating == null ? 'Aucune' : `${d.rating.toFixed(1).replace('.', ',')} / 5`
  const articles = d.articles ?? 0
  return (
    <span className={`pk-card pk-card--${kind}`}>
      <span className="pk-head">
        {kind !== 'order' && (
          <span className="pk-pic" aria-hidden="true">
            {pic ? <img src={publicUrl(pic)} alt="" /> : title.slice(0, 1).toUpperCase()}
          </span>
        )}
        <span className="pk-grow">
          <b>{title}</b>
          <small>{sub.join(', ')}</small>
        </span>
        {close}
      </span>
      {kind === 'product' && (
        <span className="pk-minis">
          <Mini label={d.varies ? 'Prix dès' : 'Prix'} value={money(d.price_fcfa ?? 0)} />
          {side === 'client' ? <Mini label="Stock" value={d.in_stock ? 'Disponible' : 'Épuisé'} /> : <Mini label="Disponibles" value={d.stock ?? 0} />}
          {side === 'client' ? <Mini label="Note" value={note} /> : <Mini label="Vendus" value={d.sold ?? 0} />}
        </span>
      )}
      {kind === 'shop' && (
        <span className="pk-minis">
          <Mini label="Articles" value={d.products ?? 0} />
          <Mini label="Note" value={note} />
          <Mini label="Avis" value={d.reviews ?? 0} />
        </span>
      )}
      {kind === 'customer' && (
        <span className="pk-minis">
          <Mini label="Commandes" value={d.stats?.orders_count ?? 0} />
          <Mini label="Commandé" value={money(d.stats?.ordered_fcfa ?? 0)} />
          <Mini label="Avis" value={d.reviews_count ?? 0} />
        </span>
      )}
      {kind === 'order' && (
        <span className="pk-items">
          {(d.thumbs ?? []).map((t) => (
            <img key={t} src={publicUrl(t)} alt="" width={40} height={40} loading="lazy" />
          ))}
          <small className="pk-grow">
            {articles} article{articles > 1 ? 's' : ''}
          </small>
          <b>{money(d.total_fcfa ?? 0)}</b>
        </span>
      )}
      {page && (
        <span className="pk-actions">
          <Link className="pk-btn" to={page[0]} onClick={onClose}>
            {page[1]}
          </Link>
        </span>
      )}
    </span>
  )
}

/** Nom cliquable ; sans identifiant (article ou compte supprimé), un simple texte. */
export function QuickPeek({ kind, id, side = 'team', label }: { kind: PeekKind; id: string | null | undefined; side?: PeekSide; label: string }) {
  if (!id) return <>{label}</>
  return (
    <PeekAnchor label={label} testId={`peek-${kind}-${id}`}>
      {(close) => <QuickCard kind={kind} id={id} side={side} onClose={close} />}
    </PeekAnchor>
  )
}
