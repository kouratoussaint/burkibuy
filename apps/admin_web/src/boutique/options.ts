import { useQuery, useQueryClient } from '@tanstack/react-query'
import type { Design } from '../banners/design'
import { rpc } from '../site/api'
import { dateOnly, money } from '../site/format'
import { getProducts, KEY, type Payout, type Wallet } from './api'

/** Options d'une boutique (lot 4) : pause, horaires, promotions, codes, avis, clients, partage. Mêmes fonctions que l'application. */

export type DayHours = [string, string] | null
export type Opening = Record<string, DayHours>
export interface ClosedDay {
  date: string
  label?: string | null
}
export interface ShopOptions {
  slug: string
  paused_until: string | null
  pause_message: string | null
  opening: Opening | null
  closed_days: ClosedDay[]
  prep_days: number
  low_stock_threshold: number
  thanks_enabled: boolean
  thanks_message: string | null
  muted: string[]
  accounts: { method: Wallet; phone: string; holder: string; is_default: boolean }[]
  banner_view: Design | null
  promotions: { count: number; ends_at: string | null }
  codes: number
  unanswered: number
  customers: number
  returning: number
  enabled: { promos: boolean; codes: boolean; pause: boolean; thanks: boolean; banner: boolean }
  pause_max_days: number
}
export const useOptions = () => useQuery({ queryKey: [KEY, 'options'], queryFn: () => rpc<ShopOptions>('my_shop_options'), staleTime: 60_000 })
export function useRefreshShop() {
  const c = useQueryClient()
  return () => Promise.all([c.invalidateQueries({ queryKey: [KEY] }), c.invalidateQueries({ queryKey: ['site', 'shop'] })])
}
export const updateOptions = (changes: Partial<ShopOptions>) => rpc('update_shop_options', { p_changes: changes })

/** Notifications que le vendeur peut couper ; l'argent, les retraits et la sécurité partent toujours. */
export const NOTICES: { id: string; label: string; hint?: string; group: 'Commandes' | 'Boutique' }[] = [
  { id: 'order', label: 'Nouvelle commande', hint: 'Coupée : elle reste dans la liste, sans alerte', group: 'Commandes' },
  { id: 'reminder', label: 'Rappel si je ne confirme pas', group: 'Commandes' },
  { id: 'received', label: 'Le client a reçu sa commande', group: 'Commandes' },
  { id: 'return', label: 'Demande de retour', group: 'Commandes' },
  { id: 'review', label: 'Avis et questions', group: 'Boutique' },
  { id: 'low_stock', label: 'Stock bas', hint: 'Quand un article atteint votre seuil', group: 'Boutique' },
  { id: 'tip', label: 'Conseils de BurkiBuy', hint: 'Annonces et ventes de saison', group: 'Boutique' },
]

// ------------------------------------------------------------------------------------------------ Horaires

export const DAYS = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche']
/** « 8 h », « 8 h 30 ». */
export const hour = (hhmm: string) => `${Number(hhmm.slice(0, 2))} h${hhmm.slice(3) === '00' ? '' : ` ${hhmm.slice(3)}`}`
export const dayHours = (h: [string, string]) => `${hour(h[0])} à ${hour(h[1])}`

/** « Ouverte, ferme à 19 h », « Fermée, ouvre lundi à 8 h ». L'heure du Burkina Faso est l'heure universelle. */
export function openState(opening: Opening | null | undefined, closed: ClosedDay[] = [], now = new Date()): { open: boolean; label: string } | null {
  if (!opening) return null
  const hm = now.toISOString().slice(11, 16)
  for (let i = 0; i < 15; i++) {
    const day = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + i))
    const iso = day.toISOString().slice(0, 10)
    const n = day.getUTCDay() || 7
    const h = closed.some((c) => c.date.slice(0, 10) === iso) ? null : opening[n]
    if (!h) continue
    if (i === 0 && hm >= h[0] && hm < h[1]) return { open: true, label: `Ouverte, ferme à ${hour(h[1])}` }
    if (i === 0 && hm >= h[1]) continue
    const when = i === 0 ? '' : i === 1 ? 'demain ' : i < 7 ? `${DAYS[n - 1]!.toLowerCase()} ` : `le ${dateOnly(iso)} `
    return { open: false, label: `Fermée, ouvre ${when}à ${hour(h[0])}` }
  }
  return { open: false, label: 'Fermée' }
}
/** « Lundi à vendredi, 8 h à 19 h ; samedi, 8 h à 13 h ». */
export function openSummary(o: Opening): string {
  const parts: string[] = []
  for (let d = 1; d <= 7; ) {
    const h = o[d] ?? null
    let e = d
    while (e < 7 && String(o[e + 1] ?? null) === String(h)) e++
    if (h) {
      const name = d === e ? DAYS[d - 1]! : `${DAYS[d - 1]} à ${DAYS[e - 1]!.toLowerCase()}`
      parts.push(`${parts.length ? name.toLowerCase() : name}, ${dayHours(h)}`)
    }
    d = e + 1
  }
  return parts.join(' ; ') || 'Fermée'
}

// ------------------------------------------------------------------------------------------------ Promotions et codes

export const reduction = (kind: 'percent' | 'amount', value: number) => (kind === 'percent' ? `−${value} %` : `−${money(value)}`)
export interface Promotion {
  id: string
  kind: 'percent' | 'amount'
  value: number
  starts_at: string
  ends_at: string | null
  state: 'active' | 'scheduled' | 'ended'
  products: { id: string; name: string; thumb: string | null }[]
}
export const getPromotions = () => rpc<Promotion[]>('my_shop_promotions')
export const createPromotion = (kind: string, value: number, ids: string[], from: string | null, to: string) =>
  rpc<{ id: string; products: number }>('create_shop_promotion', { p_kind: kind, p_value: value, p_product_ids: ids, p_starts_at: from, p_ends_at: to })
export const endPromotion = (id: string) => rpc('end_shop_promotion', { p_id: id })

export interface Code {
  id: string
  code: string
  kind: 'percent' | 'amount'
  value: number
  min_order_fcfa: number | null
  max_uses: number | null
  once_per_customer: boolean
  ends_at: string | null
  active: boolean
  state: string
  uses: number
  discount_fcfa: number
}
export const getCodes = () => rpc<Code[]>('my_shop_codes')
export const saveCode = (c: Partial<Code>) => {
  const { state: _s, uses: _u, discount_fcfa: _d, ...rest } = c
  return rpc('save_shop_code', { p_code: rest })
}
const SIGNS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
export function suggestCode(shop: string): string {
  const base = shop.normalize('NFD').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 10)
  const tail = Array.from({ length: 4 }, () => SIGNS[Math.floor(Math.random() * SIGNS.length)]).join('')
  return `${base.length < 3 ? 'PROMO' : base}-${tail}`
}

// ------------------------------------------------------------------------------------------------ Avis, clients, partage, aide

export type ReviewFilter = 'unanswered' | 'all' | 'low' | 'photos'
export interface ShopReviews {
  rating: number | null
  can_reply: boolean
  counts: Record<ReviewFilter, number>
  items: { id: string; rating: number; comment: string | null; created_at: string; reply: string | null; reply_from: string | null; author: string; product_id: string; product: string; thumb: string | null }[]
}
export const getReviews = (filter: ReviewFilter) => rpc<ShopReviews>('my_shop_reviews', { p_filter: filter, p_limit: 100 })
export const replyReview = (id: string, text: string | null) => rpc('seller_review_reply', { p_review_id: id, p_reply: text })

export type CustomerSort = 'amount' | 'recent' | 'orders'
export interface ShopCustomers {
  total: number
  returning: number
  basket_fcfa: number
  items: { name: string; city: string | null; orders: number; spent_fcfa: number; last_at: string; loyal: boolean }[]
}
export const getCustomers = (search: string, sort: CustomerSort) => rpc<ShopCustomers>('my_shop_customers', { p_search: search || null, p_sort: sort, p_limit: 500 })

export interface ShopShare {
  slug: string
  week: number
  month: number
  orders: number
}
export const getShare = () => rpc<ShopShare>('my_shop_share')
/** Lien court de la boutique, affiché sans « https:// ». */
export const shortLink = (slug: string) => `https://burkibuy.com/app/${slug}`

export interface MovementDetail {
  id: number
  kind: string
  amount_fcfa: number
  created_at: string
  payout?: Payout & { left_fcfa: number | null; taken_at: string | null }
  sales_fcfa: number
  commission_fcfa: number
  commission_rate: number | null
  cash_fcfa: number
  order_id?: string
  number?: string
  code_fcfa: number
  code: string | null
  delivery_fee_fcfa: number
  /** Livraison offerte : part sur l'argent de la boutique (− payée par elle, + rendue pour son livreur). */
  delivery_fcfa?: number
  items: { name: string; quantity: number; thumb: string | null; detail: string | null }[]
  methods: string[]
  paid_at: string | null
  handed_at: string | null
  confirmed_at: string | null
  free_at: string | null
  free: boolean
  held_by_return: boolean
  release_on_confirm: boolean
}
export const getMovement = (id: number) => rpc<MovementDetail>('my_shop_movement', { p_id: id })

/** Articles en ligne de la boutique, pour illustrer une bannière. */
export const findMine = async (q: string) =>
  (await getProducts('published', q, 'recent', 0, 50)).items.map((p) => ({ id: p.id, slug: p.slug, name: p.name, thumb: p.thumb_path, price: p.promo_price_fcfa ?? p.price_fcfa }))
