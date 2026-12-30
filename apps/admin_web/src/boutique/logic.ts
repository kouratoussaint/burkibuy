import { type MyShop, type Movement, type SellerOrder, type SellerProduct, WALLETS } from './api'
import { dateTime, decimal, money, statusLabel, statusTone, type Tone } from '../site/format'

/** Règles d'affichage de « Ma boutique », sans réseau : testées seules. */

export const rate = (r: number | null | undefined) => (r == null ? '' : `${decimal(Number(r))} %`)
export const signed = (n: number) => (n > 0 ? `+${money(n)}` : n < 0 ? `−${money(-n)}` : money(0))

/** Prix de vente du moment et ancien prix éventuel. */
export function currentPrice(p: Pick<SellerProduct, 'price_fcfa' | 'promo_price_fcfa' | 'promo_starts_at' | 'promo_ends_at'>, now = new Date()): { price: number | null; old: number | null } {
  const { price_fcfa: price, promo_price_fcfa: promo } = p
  const on =
    promo != null && price != null && promo < price && (!p.promo_starts_at || new Date(p.promo_starts_at) <= now) && (!p.promo_ends_at || new Date(p.promo_ends_at) > now)
  return on ? { price: promo, old: price } : { price, old: null }
}
/** Commission et gain du vendeur, arrondis comme la base. */
export function earnings(price: number, commission: number | null | undefined): { fee: number; gain: number } {
  const fee = Math.round((price * Number(commission ?? 0)) / 100)
  return { fee, gain: price - fee }
}

/** « 35 min », « 1 h 20 », « 2 jours ». */
export function since(iso: string, now = new Date()): string {
  const min = Math.max(0, Math.floor((now.getTime() - new Date(iso).getTime()) / 60_000))
  if (min < 60) return `${Math.max(min, 1)} min`
  const h = Math.floor(min / 60)
  if (h < 24) return min % 60 ? `${h} h ${String(min % 60).padStart(2, '0')}` : `${h} h`
  const d = Math.floor(h / 24)
  return `${d} jour${d > 1 ? 's' : ''}`
}
/** « 23:14 », « demain à 08:10 », ou la date complète. L'heure du Burkina Faso est l'heure universelle. */
export function moment(iso: string, now = new Date()): string {
  const d = new Date(iso)
  const time = d.toISOString().slice(11, 16)
  const days = Math.floor(d.getTime() / 86_400_000) - Math.floor(now.getTime() / 86_400_000)
  if (days === 0) return time
  if (days === 1) return `demain à ${time}`
  return dateTime(iso)
}

export function sellerStatus(status: string): { label: string; tone: Tone } {
  const own: Record<string, [string, Tone]> = {
    received: ['À confirmer', 'wait'],
    approved: ['À préparer', 'move'],
    production_preparation: ['À préparer', 'move'],
    ready: ['Prête', 'move'],
    ready_for_pickup: ['Prête, à retirer', 'move'],
    out_for_delivery: ['En route', 'move'],
    delivery_failed: ['Client absent', 'wait'],
    delivered: ['Livrée', 'ok'],
    collected: ['Retirée', 'ok'],
    closed: ['Terminée', 'ok'],
  }
  const x = own[status]
  return x ? { label: x[0], tone: x[1] } : { label: statusLabel(status), tone: statusTone(status) }
}
export const orderSteps = (o: Pick<SellerOrder, 'fulfillment'>) =>
  o.fulfillment === 'pickup' ? ['À confirmer', 'À préparer', 'Prête', 'Retirée'] : ['À confirmer', 'À préparer', 'Prête', 'En route', 'Livrée']
/** Étape en cours (0 pour la première) ; null si la commande est annulée ou retournée. */
export function orderStepIndex(o: Pick<SellerOrder, 'fulfillment' | 'status'>): number | null {
  const n = orderSteps(o).length
  switch (o.status) {
    case 'received':
      return 0
    case 'approved':
    case 'production_preparation':
      return 1
    case 'ready':
    case 'ready_for_pickup':
      return 2
    case 'out_for_delivery':
    case 'delivery_failed':
      return 3
    case 'delivered':
    case 'collected':
    case 'closed':
      return n
    default:
      return null
  }
}

/** Article vendu, ou compte du retrait (lot 4). */
export function movementTitle(m: Movement): string {
  switch (m.kind) {
    case 'payout':
      return m.payout_method ? `Retrait sur ${WALLETS[m.payout_method]}` : `Retrait ${m.payout_number}`
    case 'payout_back':
      return `Retrait ${m.payout_number} non envoyé`
    case 'settlement':
      return 'Votre règlement à BurkiBuy'
    default:
      return m.title ?? m.order_number ?? 'Vente'
  }
}
/** « Vente, 29/12/2026 à 19:54 ». */
export function movementDetail(m: Movement): string {
  const at = dateTime(m.created_at)
  switch (m.kind) {
    case 'order':
      return m.cash_fcfa > 0 ? `Vente en espèces, ${at}` : `Vente, ${at}`
    case 'return':
      return `Retour, ${at}`
    case 'correction':
      return `Montant recalculé, ${at}`
    default:
      return at
  }
}
export const isWaiting = (m: Movement) => m.held_by_return || Boolean(m.awaiting_client) || Boolean(m.available_at)
export type MoveFilter = 'all' | 'sales' | 'pending' | 'payouts' | 'returns'
export function moveMatches(f: MoveFilter, m: Movement): boolean {
  switch (f) {
    case 'sales':
      return m.kind === 'order'
    case 'pending':
      return isWaiting(m)
    case 'payouts':
      return m.kind === 'payout' || m.kind === 'payout_back'
    case 'returns':
      return m.kind === 'return' || m.kind === 'correction'
    default:
      return true
  }
}

const MONTHS = ['Janvier', 'Février', 'Mars', 'Avril', 'Mai', 'Juin', 'Juillet', 'Août', 'Septembre', 'Octobre', 'Novembre', 'Décembre']
export const monthLabel = (iso: string) => `${MONTHS[Number(iso.slice(5, 7)) - 1]} ${iso.slice(0, 4)}`
/** Du mois en cours à l'ouverture de la boutique, 24 au plus. */
export function monthsSince(opened: string, now = new Date()): string[] {
  const out: string[] = []
  let y = now.getUTCFullYear()
  let m = now.getUTCMonth()
  const first = opened.slice(0, 7)
  while (out.length < 24) {
    const k = `${y}-${String(m + 1).padStart(2, '0')}`
    if (k < first && out.length) break
    out.push(`${k}-01`)
    if (--m < 0) {
      m = 11
      y--
    }
  }
  return out
}

/** Seuls les champs changés partent au serveur. */
export function shopChanges(shop: MyShop, f: { name: string; description: string; city: string; district: string; pickup: boolean; whatsapp: string | null; returnDays: number | null }): Record<string, unknown> {
  const c: Record<string, unknown> = {}
  const put = (k: string, now: unknown, before: unknown) => {
    if (now !== before) c[k] = now
  }
  put('name', f.name.trim(), shop.name)
  put('description', f.description.trim() || null, shop.description)
  put('city', f.city, shop.city)
  put('district', f.district.trim() || null, shop.district)
  put('pickup_enabled', f.pickup, shop.pickup_enabled)
  put('whatsapp', f.whatsapp, shop.whatsapp)
  put('return_days', f.returnDays, shop.return_days)
  return c
}

/** Déplace un élément de [from] à [to]. */
export function moved<T>(list: readonly T[], from: number, to: number): T[] {
  const out = [...list]
  if (from < 0 || from >= out.length || to < 0 || to >= out.length) return out
  const [x] = out.splice(from, 1)
  out.splice(to, 0, x!)
  return out
}

/** Partie gardée d'une image pour la bannière, en fractions : trois fois plus large que haute, toujours dans l'image. */
export function bannerCrop(width: number, height: number, zoom: number, center: { x: number; y: number }) {
  const w = Math.min(1, (3 * height) / width) / zoom
  const h = (w * width) / 3 / height
  const within = (v: number, size: number) => Math.min(Math.max(v - size / 2, 0), 1 - size)
  return { x: within(center.x, w), y: within(center.y, h), w, h }
}
