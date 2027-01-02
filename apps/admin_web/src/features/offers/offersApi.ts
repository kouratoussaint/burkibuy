import { rpc } from '../../site/api'
import type { Card } from '../../site/api'

/** Offres aux clients (lot 11) : bons, parrainage, points de visite, panier oublié, ventes de saison. */
export interface Voucher {
  code: string
  amount: number
  min: number
  ends_at: string
  origin: 'welcome' | 'referrer' | 'referred'
}
export interface MyOffers {
  vouchers: Voucher[]
  referral: { code: string; referrer: number; referred: number; min: number; joined: number; rewarded: number; can_enter: boolean; entered: boolean } | null
  visits: { points: number; monthly: number; month: number } | null
}
export const getMyOffers = () => rpc<MyOffers>('my_offers')
/** Faux : code inconnu. */
export const enterReferral = (code: string) => rpc<boolean>('use_referral_code', { p_code: code })

export interface SeasonNow {
  id: string
  name: string
  message: string
  ends_at: string
  count: number
  items: Card[] | null
}
export const getSeason = (items: boolean, city: string) => rpc<SeasonNow | null>('season_now', { p_items: items, p_city: city })

export interface SeasonOption {
  id: string
  name: string
  starts_at: string
  ends_at: string
}
export const getSeasonsToJoin = () => rpc<SeasonOption[]>('seasons_to_join')
export const joinSeason = (promotion: string, season: string) => rpc('join_season', { p_promotion: promotion, p_season: season })
export interface Season extends SeasonOption {
  message: string
  active: boolean
  invited_at: string | null
  state: 'off' | 'planned' | 'open' | 'ended'
  products: number
  shops: number
}
export const listSeasons = () => rpc<Season[]>('admin_list_seasons')
export const saveSeason = (s: { id?: string; name: string; message: string; starts_at: string; ends_at: string; active: boolean }) => rpc<string>('admin_save_season', { p_season: s })
export const deleteSeason = (id: string) => rpc('admin_delete_season', { p_id: id })
export const inviteSeason = (id: string) => rpc<number>('admin_invite_season', { p_id: id })

export interface OffersResults {
  vouchers: Record<Voucher['origin'], { given: number; used: number; cost_fcfa: number; sales_fcfa: number }>
  joined: number
  rewarded: number
  visit_points: number
  visitors: number
  carts: number
  cart_orders: number
  loyalty: boolean
}
export const getOffersResults = (days: number) => rpc<OffersResults>('admin_offers_results', { p_days: days })
