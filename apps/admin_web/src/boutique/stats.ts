import { useQuery } from '@tanstack/react-query'
import { rpc } from '../site/api'
import { KEY } from './api'

/** Statistiques de ma boutique (B87) : articles seulement, sans la livraison ; tout est calculé par la base. */
export interface SellerStats {
  step: 'day' | 'week' | 'month'
  sales_fcfa: number
  prev_sales_fcfa: number
  earnings_fcfa: number
  series: { from: string; to: string; sales_fcfa: number }[]
  orders: number
  done: number
  open: number
  cancelled: number
  cancelled_by_shop: number
  pieces: number
  basket_fcfa: number
  customers: number
  returning_customers: number
  top: { id: string | null; name: string; thumb: string | null; pieces: number; sales_fcfa: number }[]
  confirm_minutes: number | null
  returns: number
  handed: number
  receipts: number
  cities: { city: string; orders: number }[]
  rating: number | null
  reviews: number
  out_of_stock: number
  low_stock: number
  unsold: string[]
}

export const PERIODS = [
  { id: '7j', label: '7 jours' },
  { id: '30j', label: '30 jours' },
  { id: 'mois', label: 'Ce mois' },
  { id: 'annee', label: 'Cette année' },
] as const
export type Period = (typeof PERIODS)[number]['id']

/** Bornes de la période, à l'heure de Ouagadougou (UTC). */
export function periodRange(p: Period, now = new Date()): { from: string; to: string } {
  const [y, m, d] = [now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()]
  const day = (t: number) => new Date(t).toISOString().slice(0, 10)
  const from = { '7j': Date.UTC(y, m, d - 6), '30j': Date.UTC(y, m, d - 29), mois: Date.UTC(y, m, 1), annee: Date.UTC(y, 0, 1) }[p]
  return { from: day(from), to: day(Date.UTC(y, m, d)) }
}

export function useSellerStats(p: Period) {
  const { from, to } = periodRange(p)
  return useQuery({ queryKey: [KEY, 'stats', from, to], queryFn: () => rpc<SellerStats>('my_shop_stats', { p_from: from, p_to: to }), staleTime: 60_000 })
}

/** Évolution par rapport à la période d'avant ; null s'il n'y avait aucune vente. */
export const trend = (s: SellerStats) => (s.prev_sales_fcfa === 0 ? null : Math.round(((s.sales_fcfa - s.prev_sales_fcfa) * 100) / s.prev_sales_fcfa))
export const share = (n: number, of: number) => (of === 0 ? 0 : Math.round((n * 100) / of))

const MONTHS = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.']
export function barLabel(step: SellerStats['step'], from: string, to: string): string {
  const d = (x: string) => Number(x.slice(8, 10))
  const m = Number(from.slice(5, 7))
  return step === 'month' ? MONTHS[m - 1]! : step === 'day' ? `${d(from)}/${m}` : from === to ? String(d(from)) : `${d(from)}–${d(to)}`
}
/** « 41,5k », « 1,2M » : montant court au-dessus d'une barre. */
export function shortAmount(v: number): string {
  const cut = (x: number) => x.toFixed(1).replace('.', ',').replace(',0', '')
  return v >= 1_000_000 ? `${cut(v / 1_000_000)}M` : v >= 1000 ? `${cut(v / 1000)}k` : String(v)
}
export function duration(minutes: number): string {
  if (minutes < 60) return `${minutes} min`
  if (minutes < 2880) return `${Math.floor(minutes / 60)} h${minutes % 60 ? ` ${String(minutes % 60).padStart(2, '0')}` : ''}`
  return `${Math.round(minutes / 1440)} jours`
}
