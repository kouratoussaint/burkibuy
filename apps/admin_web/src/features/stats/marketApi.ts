import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Statistiques › Place de marché (lot C4, maquette C4-W-PlaceDeMarche validée le 29/12/2026) : admin_marketplace_stats.
 * Lecture avec « Tableaux de bord » ; argent, commission et montants du classement avec « Statistiques financières ».
 * Ventes des vendeurs = grand livre des boutiques (parties livrées et payées, retours déduits) ; boutique BurkiBuy =
 * ses parties livrées et payées, sans les frais de livraison.
 */
const n = z.number()
const schema = z.object({
  from: z.string(),
  to: z.string(),
  can_finance: z.boolean(),
  sales: z.object({
    total_fcfa: n,
    orders: n,
    seller_sales_fcfa: n,
    platform_sales_fcfa: n,
    platform_share_pct: n.nullable(),
    commission_fcfa: n.optional(),
    rate_pct: n.nullable().optional(),
  }),
  money: z
    .object({
      cashed_platform_fcfa: n,
      cashed_sellers_fcfa: n,
      for_sellers_fcfa: n,
      debt_fcfa: n,
      debtors: n,
    })
    .nullable()
    .optional(),
  shops: z.object({
    active: n,
    new: n,
    suspended: n,
    top: z.array(
      z.object({ id: z.string(), name: z.string(), city: z.string().nullable(), orders: n, sales_fcfa: n.optional() }),
    ),
    watch: z.array(
      z.object({ id: z.string(), name: z.string(), released: n, cancelled: n, late: n, reports: n }),
    ),
  }),
  quality: z.object({
    confirm_minutes: n.nullable(),
    confirmed_orders: n,
    released: n,
    cancelled_by_sellers: n,
    handed: n,
    receipts_confirmed: n,
    proofs: n,
    proofs_within_hour: n,
    payouts: n,
    payouts_on_time: n,
    payout_hours: n,
  }),
  payment: z.object({ pay_first: n, on_delivery: n }),
})
export type MarketStats = z.infer<typeof schema>
export type WatchShop = MarketStats['shops']['watch'][number]

export async function getMarketStats(from: string, to: string): Promise<MarketStats> {
  const { data, error } = await supabase.rpc('admin_marketplace_stats', { p_from: from, p_to: to })
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}

/** Pourcentage à une décimale toujours écrite : « 5,0 % ». */
export function rate1(v: number): string {
  return `${v.toFixed(1).replace('.', ',')} %`
}

/** Part entière en %, null sans base. */
export function share(part: number, whole: number): number | null {
  return whole > 0 ? Math.round((part * 100) / whole) : null
}

/** « 1 h 40 », « 25 min », « 2 j 3 h ». */
export function duration(minutes: number): string {
  const m = Math.round(minutes)
  if (m < 60) return `${m} min`
  const h = Math.floor(m / 60)
  if (h >= 48) return `${Math.floor(h / 24)} j ${h % 24} h`
  const r = m % 60
  return r ? `${h} h ${String(r).padStart(2, '0')}` : `${h} h`
}

export type WatchReason = 'cancelled' | 'late' | 'reports'
/** Raison principale (annulations d'abord) et ligne de détail d'une boutique à surveiller. */
export function watchLine(w: WatchShop): { main: WatchReason; text: string } {
  const parts: string[] = []
  if (w.cancelled > 0) parts.push(`${w.cancelled} annulée${w.cancelled > 1 ? 's' : ''} sur ${w.released}`)
  if (w.late > 0) parts.push(`${w.late} retard${w.late > 1 ? 's' : ''}`)
  if (w.reports > 0) parts.push(`${w.reports} signalement${w.reports > 1 ? 's' : ''} ouvert${w.reports > 1 ? 's' : ''}`)
  const main: WatchReason = w.cancelled > 0 ? 'cancelled' : w.late > 0 ? 'late' : 'reports'
  return { main, text: parts.join(' · ') }
}
