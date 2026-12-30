import { z } from 'zod'
import { marginDelta, type Profit } from './profitApi'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { iso } from '../dashboard/dashboardApi'

/**
 * Statistiques v6 (maquettes ST validées le 16/12/2026, D71) : RPC admin_stats. Les montants sont absents (null) sans
 * stats.finance, les noms des clients sans customers.read, les alertes de stock sans stock.read.
 */
const num = z.number()
const optNum = num.nullable().optional()
const summary = z.object({
  orders: num,
  cancelled: num,
  ordered_fcfa: num,
  cashed_fcfa: num,
  items_sold: num,
  active_customers: num,
  new_customers: num,
  returning_customers: num,
  guest_customers: num,
  confirm_minutes: optNum,
  handover_days: optNum,
  proofs_reviewed: num,
  proofs_fast: num,
  returns: num,
  reviews: num,
  reviewers: num,
  rating: optNum,
})
export type Summary = z.infer<typeof summary>

/** Client sans nom (fiche créée par la boutique, invité) : jamais de page refusée pour autant. */
const personName = z
  .string()
  .nullable()
  .transform((v) => v?.trim() || 'Client sans nom')

export const statsSchema = z.object({
  from: z.string(),
  to: z.string(),
  prev_from: z.string(),
  prev_to: z.string(),
  group: z.enum(['day', 'week', 'month']),
  can_finance: z.boolean(),
  can_people: z.boolean(),
  stock_alerts: z.object({ count: num, out: num }).nullable(),
  current: summary,
  previous: summary,
  series: z.array(z.object({ at: z.string(), orders: num, ordered_fcfa: optNum, cashed_fcfa: optNum })),
  by_method: z.record(z.string(), num).nullable(),
  outstanding_fcfa: optNum,
  handed_over_unpaid_fcfa: optNum,
  by_category: z.array(z.object({ name: z.string(), quantity: num, amount_fcfa: optNum })),
  top_products: z.array(
    z.object({
      product_id: z.string().nullable(),
      name: z.string(),
      quantity: num,
      amount_fcfa: optNum,
      previous_quantity: num,
    }),
  ),
  fulfillment: z.object({ delivery: num, pickup: num }),
  districts: z.array(z.object({ name: z.string(), orders: num })),
  heatmap: z.array(z.object({ dow: num, slot: num, orders: num })),
  cancel_reason: z.string().nullable(),
  new_by_week: z.array(z.object({ week: z.string(), customers: num })),
  habits: z.object({
    days_between_orders: optNum,
    orders_per_customer: optNum,
    basket_new_fcfa: optNum,
    basket_returning_fcfa: optNum,
  }),
  top_customers: z.array(z.object({ id: z.string(), name: personName, orders: num, amount_fcfa: optNum })).nullable(),
  /** Sexe des acheteurs (lot 5) : facultatif ; un groupe de moins de 5 personnes n'est pas détaillé. */
  genders: z
    .object({
      buyers: num,
      min_group: num,
      groups: z.record(
        z.string(),
        z.object({ buyers: optNum, hidden: z.boolean(), orders: optNum, cashed_fcfa: optNum, basket_fcfa: optNum, back_percent: optNum }),
      ),
      categories: z.array(z.object({ name: z.string(), female: num, male: num })),
    })
    .optional(),
  to_relaunch: z
    .array(z.object({ id: z.string(), name: personName, orders: num, days: num, whatsapp: z.string().nullable() }))
    .nullable(),
  dues: z
    .array(
      z.object({ order_id: z.string(), number: z.string(), name: personName, status: z.string(), balance_fcfa: num }),
    )
    .nullable(),
})
export type Stats = z.infer<typeof statsSchema>
export type Group = Stats['group']

export async function getStats(from: string, to: string, group: Group): Promise<Stats> {
  const { data, error } = await supabase.rpc('admin_stats', { p_from: from, p_to: to, p_group: group })
  if (error) throw new Error(toFrench(error))
  return statsSchema.parse(data)
}

// ------------------------------------------------------------------------------------------------ Périodes
export const SALES_PERIODS = {
  today: 'Aujourd’hui',
  week: '7 jours',
  month: '30 jours',
  calendar: 'Ce mois',
  year: 'Cette année',
} as const
export const REPORT_PERIODS = {
  thisweek: 'Cette semaine',
  calendar: 'Ce mois',
  lastmonth: 'Mois dernier',
  year: 'Cette année',
} as const
export type Period = keyof typeof SALES_PERIODS | keyof typeof REPORT_PERIODS

export function periodRange(p: Period, now = new Date()): [string, string] {
  const t = new Date(now.getFullYear(), now.getMonth(), now.getDate())
  const back = (n: number) => iso(new Date(t.getFullYear(), t.getMonth(), t.getDate() - n))
  switch (p) {
    case 'today':
      return [iso(t), iso(t)]
    case 'week':
      return [back(6), iso(t)]
    case 'month':
      return [back(29), iso(t)]
    case 'calendar':
      return [iso(new Date(t.getFullYear(), t.getMonth(), 1)), iso(t)]
    case 'year':
      return [iso(new Date(t.getFullYear(), 0, 1)), iso(t)]
    case 'thisweek':
      return [back((t.getDay() + 6) % 7), iso(t)]
    case 'lastmonth':
      return [iso(new Date(t.getFullYear(), t.getMonth() - 1, 1)), iso(new Date(t.getFullYear(), t.getMonth(), 0))]
  }
}

/** Regroupement par défaut du graphique : jour jusqu'à 31 jours, semaine jusqu'à 120, mois au-delà. */
export function defaultGroup(from: string, to: string): Group {
  const days = (Date.parse(to) - Date.parse(from)) / 86_400_000 + 1
  return days <= 31 ? 'day' : days <= 120 ? 'week' : 'month'
}

// ------------------------------------------------------------------------------------------------ Calculs
const nf = (n: number, digits = 0) =>
  new Intl.NumberFormat('fr-FR', { maximumFractionDigits: digits, minimumFractionDigits: 0 })
    .format(n)
    .replace(/[\u00a0\u202f]/g, ' ')
export const fmt = nf
export const fcfa = (n: number | null | undefined) => (n == null ? '—' : `${nf(n)} F`)
export const pct = (part: number, total: number) => (total > 0 ? Math.round((part / total) * 100) : 0)

export const basket = (s: Summary) => {
  const kept = s.orders - s.cancelled
  return kept > 0 ? Math.round(s.ordered_fcfa / kept) : 0
}
export const cancelRate = (s: Summary) => pct(s.cancelled, s.orders)
export const returningRate = (s: Summary) => pct(s.returning_customers, s.active_customers)
export const valuePerCustomer = (s: Summary) =>
  s.active_customers > 0 ? Math.round(s.ordered_fcfa / s.active_customers) : 0

export type Trend = { text: string; dir: 'up' | 'down' | 'flat'; good: boolean } | null
/**
 * Évolution face à la période précédente. `kind` : pourcentage d'évolution, différence en nombre, en points ou en
 * jours. `lowerIsBetter` : une baisse est une bonne nouvelle (annulations, délais).
 */
export function trend(
  cur: number | null | undefined,
  prev: number | null | undefined,
  kind: 'pct' | 'diff' | 'pts' | 'days' | 'rating' = 'pct',
  lowerIsBetter = false,
): Trend {
  if (cur == null || prev == null) return null
  let value: number
  if (kind === 'pct') {
    if (prev === 0) return null
    value = Math.round(((cur - prev) / prev) * 100)
  } else {
    value = kind === 'days' || kind === 'rating' ? Math.round((cur - prev) * 10) / 10 : Math.round(cur - prev)
  }
  const dir = value > 0 ? 'up' : value < 0 ? 'down' : 'flat'
  const unit = { pct: ' %', diff: '', pts: ' pts', days: ' j', rating: '' }[kind]
  const sign = value > 0 ? '+' : value < 0 ? '−' : '±'
  return {
    text: `${sign}${nf(Math.abs(value), 1)}${unit}`,
    dir,
    good: dir === 'flat' ? true : (dir === 'up') !== lowerIsBetter,
  }
}

export const METHOD_LABELS: Record<string, string> = {
  cash: 'Espèces',
  orange_money: 'Orange Money',
  moov_money: 'Moov Money',
  mobile_money: 'Mobile money',
  other: 'Autre',
}
export const DAYS = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'] as const
/** Lignes de la carte « Jours et heures forts » : 9 h (jusqu'à 12 h, nuit comprise), 12 h, 15 h, 18 h, 21 h. */
export const SLOTS = [
  { label: '9 h', title: 'avant 12 h', slots: [0, 1, 2, 3] },
  { label: '12 h', title: '12 h – 15 h', slots: [4] },
  { label: '15 h', title: '15 h – 18 h', slots: [5] },
  { label: '18 h', title: '18 h – 21 h', slots: [6] },
  { label: '21 h', title: 'après 21 h', slots: [7] },
] as const

/** Grille 5 × 7 (lignes = tranches, colonnes = lundi…dimanche). */
export function heatGrid(s: Stats): number[][] {
  return SLOTS.map((row) =>
    DAYS.map((_, d) =>
      s.heatmap
        .filter((h) => h.dow === d + 1 && (row.slots as readonly number[]).includes(h.slot))
        .reduce((a, h) => a + h.orders, 0),
    ),
  )
}

export function peak(s: Stats): { day: string; slot: string; orders: number } | null {
  const g = heatGrid(s)
  let best: { r: number; d: number; n: number } | null = null
  g.forEach((row, r) =>
    row.forEach((n, d) => {
      if (n > 0 && (!best || n > best.n)) best = { r, d, n }
    }),
  )
  if (!best) return null
  const b = best as { r: number; d: number; n: number }
  return { day: DAYS[b.d]!, slot: SLOTS[b.r]!.label, orders: b.n }
}

/** Jour de la série au plus fort montant commandé (ou au plus de commandes sans stats.finance). */
export function bestDay(s: Stats): string | null {
  if (s.group !== 'day') return null
  const pick = (x: Stats['series'][number]) => (s.can_finance ? (x.ordered_fcfa ?? 0) : x.orders)
  const best = s.series.reduce<Stats['series'][number] | null>((a, x) => (pick(x) > (a ? pick(a) : 0) ? x : a), null)
  if (!best) return null
  const d = new Date(`${best.at}T12:00:00`)
  return `${DAYS[(d.getDay() + 6) % 7]} ${d.getDate()}`
}

export function methods(s: Stats): { method: string; label: string; amount: number; share: number }[] {
  if (!s.by_method) return []
  const total = Object.values(s.by_method).reduce((a, b) => a + b, 0)
  return Object.entries(s.by_method)
    .map(([m, a]) => ({ method: m, label: METHOD_LABELS[m] ?? m, amount: a, share: pct(a, total) }))
    .sort((a, b) => b.amount - a.amount)
}

export const growth = (q: number, prev: number) => (prev > 0 ? Math.round(((q - prev) / prev) * 100) : null)

// ------------------------------------------------------------------------------------------------ Rapport
const longDate = (d: string, withYear = true) =>
  new Date(`${d}T12:00:00`).toLocaleDateString('fr-FR', {
    day: 'numeric',
    month: 'long',
    ...(withYear ? { year: 'numeric' } : {}),
  })
export function rangeLabel(from: string, to: string): string {
  if (from === to) return longDate(from)
  const sameYear = from.slice(0, 4) === to.slice(0, 4)
  return `${longDate(from, !sameYear)} au ${longDate(to)}`
}

export interface Report {
  headline: string
  summary: string
  strengths: string[]
  watch: string[]
  brief: [string, string][]
}

/**
 * Rapport de la boutique : phrases construites par des règles fixes sur les chiffres (aucune interprétation libre).
 * Points forts et points à surveiller : quatre au plus chacun, dans l'ordre des règles.
 */
/** Seuils des règles du rapport, réglés dans Paramètres › Catalogue et clients (lot F2). */
export interface ReportRules {
  growth: number
  cancel: number
  relaunchDays: number
}
export const DEFAULT_RULES: ReportRules = { growth: 10, cancel: 10, relaunchDays: 60 }

/** Deux chiffres clés de plus avec « Statistiques financières » (P2-B, lot C4) : marge brute et gain de BurkiBuy. */
export function profitTiles(pr: Profit | null | undefined): [string, string, Trend][] {
  if (!pr) return []
  const c = pr.current
  const p = pr.previous
  return [
    [
      'Marge brute',
      `${fcfa(c.gross_margin_fcfa)}${c.margin_pct != null ? ` · ${nf(c.margin_pct, 1)} %` : ''}`,
      trend(c.margin_pct, p.margin_pct, 'pts'),
    ],
    ['Gain de BurkiBuy', fcfa(c.profit_fcfa), p.profit_fcfa > 0 ? trend(c.profit_fcfa, p.profit_fcfa) : null],
  ]
}

export function buildReport(
  s: Stats,
  periodName: string,
  rules: ReportRules = DEFAULT_RULES,
  profit: Profit | null = null,
): Report {
  const c = s.current
  const p = s.previous
  const strengths: string[] = []
  const watch: string[] = []
  const cashT =
    s.can_finance && p.cashed_fcfa > 0 ? Math.round(((c.cashed_fcfa - p.cashed_fcfa) / p.cashed_fcfa) * 100) : null

  let headline: string
  if (s.can_finance) {
    if (cashT == null)
      headline =
        c.cashed_fcfa > 0
          ? `${periodName} : ${fcfa(c.cashed_fcfa)} encaissés.`
          : `${periodName} : aucun encaissement pour l’instant.`
    else if (cashT >= 5) headline = `${periodName} : l’encaissé progresse de ${cashT} %.`
    else if (cashT <= -5) headline = `${periodName} : l’encaissé recule de ${Math.abs(cashT)} %.`
    else headline = `${periodName} : l’encaissé est stable.`
  } else {
    const d = c.orders - p.orders
    headline =
      d > 0
        ? `${periodName} : ${d} commande${d > 1 ? 's' : ''} de plus que la période précédente.`
        : d < 0
          ? `${periodName} : ${-d} commande${d < -1 ? 's' : ''} de moins que la période précédente.`
          : `${periodName} : autant de commandes que la période précédente.`
  }
  const summary =
    `${c.orders} commande${c.orders > 1 ? 's' : ''} passée${c.orders > 1 ? 's' : ''} par ${c.active_customers} client${c.active_customers > 1 ? 's' : ''}` +
    (s.can_finance ? `, ${fcfa(c.cashed_fcfa)} encaissés` : '') +
    `. Comparaison : ${rangeLabel(s.prev_from, s.prev_to)}.`

  // Points forts
  if (cashT != null && cashT > 0)
    strengths.push(
      `Encaissé en hausse de ${cashT} % : ${fcfa(c.cashed_fcfa)}, soit ${pct(c.cashed_fcfa, c.ordered_fcfa)} % du commandé.`,
    )
  else if (c.orders > p.orders && p.orders > 0) strengths.push(`Commandes en hausse : ${c.orders} contre ${p.orders}.`)
  const md = profit ? marginDelta(profit) : null
  if (md != null && md >= 1) strengths.push(`Marge brute en hausse de ${nf(md, 1)} points.`)
  const pk = peak(s)
  if (pk && pk.orders >= 2) strengths.push(`Le ${pk.day.toLowerCase()} vers ${pk.slot} concentre le plus de commandes.`)
  const rising = s.top_products
    .map((t) => ({ ...t, g: growth(t.quantity, t.previous_quantity) }))
    .filter((t) => t.g != null && t.g >= rules.growth)
    .sort((a, b) => (b.g ?? 0) - (a.g ?? 0))[0]
  if (rising) strengths.push(`${rising.name} progresse de ${rising.g} %.`)
  else if (s.top_products[0])
    strengths.push(`${s.top_products[0].name} est la meilleure vente (${s.top_products[0].quantity} pièces).`)
  if (c.new_customers > 0)
    strengths.push(
      `${c.new_customers} nouveau${c.new_customers > 1 ? 'x' : ''} client${c.new_customers > 1 ? 's' : ''}.`,
    )
  if (c.rating != null && c.rating >= 4) strengths.push(`Note moyenne des avis : ${nf(c.rating, 1)} / 5.`)

  // À surveiller
  if (s.can_finance && (s.outstanding_fcfa ?? 0) > 0)
    watch.push(
      `${fcfa(s.outstanding_fcfa)} restent à encaisser` +
        ((s.handed_over_unpaid_fcfa ?? 0) > 0
          ? `, dont ${fcfa(s.handed_over_unpaid_fcfa)} de commandes déjà remises.`
          : '.'),
    )
  if (profit && md != null && md <= -profit.margin_drop_pts)
    watch.push(`Marge brute en baisse de ${nf(Math.abs(md), 1)} points (${nf(profit.current.margin_pct ?? 0, 1)} %).`)
  if (profit && profit.current.unknown_pieces > 0)
    watch.push(
      `${fcfa(profit.current.unknown_sales_fcfa)} de ventes sans prix d’achat (${profit.current.unknown_pieces} pièce${profit.current.unknown_pieces > 1 ? 's' : ''}) : hors marge et gain.`,
    )
  if (s.stock_alerts && s.stock_alerts.count > 0)
    watch.push(
      `${s.stock_alerts.count} article${s.stock_alerts.count > 1 ? 's' : ''} sous leur seuil` +
        (s.stock_alerts.out > 0 ? `, dont ${s.stock_alerts.out} épuisé${s.stock_alerts.out > 1 ? 's' : ''}.` : '.'),
    )
  if (s.to_relaunch && s.to_relaunch.length > 0)
    watch.push(
      `${s.to_relaunch.length} client${s.to_relaunch.length > 1 ? 's' : ''} sans commande depuis plus de ${rules.relaunchDays} jours.`,
    )
  if (cashT != null && cashT <= -5) watch.push(`Encaissé en baisse de ${Math.abs(cashT)} % (${fcfa(c.cashed_fcfa)}).`)
  const bT = s.can_finance && basket(p) > 0 ? Math.round(((basket(c) - basket(p)) / basket(p)) * 100) : null
  if (bT != null && bT <= -3) watch.push(`Panier moyen en baisse de ${Math.abs(bT)} % (${fcfa(basket(c))}).`)
  if (cancelRate(c) >= rules.cancel) watch.push(`Taux d’annulation de ${cancelRate(c)} %.`)
  if (c.returns > 0) watch.push(`${c.returns} demande${c.returns > 1 ? 's' : ''} de retour.`)

  const brief: [string, string][] = []
  if (s.top_products[0]) brief.push(['Meilleure vente', s.top_products[0].name])
  const cat = [...s.by_category].sort((a, b) => b.quantity - a.quantity)[0]
  if (cat) {
    const totalQ = s.by_category.reduce((a, x) => a + x.quantity, 0)
    brief.push(['Meilleure catégorie', `${cat.name} · ${pct(cat.quantity, totalQ)} %`])
  }
  const bd = bestDay(s)
  if (bd) brief.push(['Meilleur jour', bd])
  if (s.districts[0]) brief.push(['Quartier', s.districts[0].name])
  const m = methods(s)[0]
  if (m) brief.push(['Moyen', `${m.label} · ${m.share} %`])
  return { headline, summary, strengths: strengths.slice(0, 4), watch: watch.slice(0, 4), brief }
}
