import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Réglages de la fidélité (FI, D89/D90), tels qu'enregistrés dans app_settings « loyalty.config ». */
export interface LoyaltyConfig {
  enabled: boolean
  amount_on: boolean
  amount_points: number
  amount_per: number
  amount_min: number
  orders_on: boolean
  order_points: number
  bonus_points: number
  bonus_every: number
  mode: 'value' | 'tiers'
  point_value: number
  max_pct: number
  min_points: number
  tiers: { points: number; pct: number; cap: number | null }[]
  expiry_months: number
  notice_days: number
  with_promo: boolean
  /** Premier avis publié sur une commande (correction du 19/12/2026) : points une fois par commande. */
  review_on: boolean
  review_points: number
}

export const DEFAULT_LOYALTY: LoyaltyConfig = {
  enabled: true,
  amount_on: true,
  amount_points: 1,
  amount_per: 1000,
  amount_min: 0,
  orders_on: true,
  order_points: 5,
  bonus_points: 0,
  bonus_every: 5,
  mode: 'value',
  point_value: 10,
  max_pct: 100,
  min_points: 50,
  tiers: [
    { points: 100, pct: 10, cap: null },
    { points: 250, pct: 25, cap: null },
    { points: 500, pct: 50, cap: null },
    { points: 1000, pct: 100, cap: null },
  ],
  expiry_months: 12,
  notice_days: 30,
  with_promo: false,
  review_on: true,
  review_points: 2,
}

/** Brouillon du formulaire : nombres saisis en texte. */
export type LoyaltyDraft = {
  [K in keyof LoyaltyConfig]: LoyaltyConfig[K] extends number
    ? string
    : K extends 'tiers'
      ? { points: string; pct: string; cap: string }[]
      : LoyaltyConfig[K]
}

const n = (x: unknown, d: number) => (typeof x === 'number' && Number.isFinite(x) ? x : d)

export function parseLoyalty(raw: unknown): LoyaltyConfig {
  const v = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>
  const d = DEFAULT_LOYALTY
  const b = (k: keyof LoyaltyConfig) => (typeof v[k] === 'boolean' ? (v[k] as boolean) : (d[k] as boolean))
  return {
    enabled: b('enabled'),
    amount_on: b('amount_on'),
    amount_points: n(v['amount_points'], d.amount_points),
    amount_per: n(v['amount_per'], d.amount_per),
    amount_min: n(v['amount_min'], d.amount_min),
    orders_on: b('orders_on'),
    order_points: n(v['order_points'], d.order_points),
    bonus_points: n(v['bonus_points'], d.bonus_points),
    bonus_every: n(v['bonus_every'], d.bonus_every),
    mode: v['mode'] === 'tiers' ? 'tiers' : 'value',
    point_value: n(v['point_value'], d.point_value),
    max_pct: n(v['max_pct'], d.max_pct),
    min_points: n(v['min_points'], d.min_points),
    tiers: Array.isArray(v['tiers'])
      ? (v['tiers'] as Record<string, unknown>[]).map((t) => ({
          points: n(t['points'], 0),
          pct: n(t['pct'], 0),
          cap: typeof t['cap'] === 'number' ? t['cap'] : null,
        }))
      : d.tiers,
    expiry_months: n(v['expiry_months'], d.expiry_months),
    notice_days: n(v['notice_days'], d.notice_days),
    with_promo: b('with_promo'),
    review_on: b('review_on'),
    review_points: n(v['review_points'], d.review_points),
  }
}

export function toLoyaltyDraft(c: LoyaltyConfig): LoyaltyDraft {
  const out: Record<string, unknown> = {}
  for (const [k, v] of Object.entries(c)) out[k] = typeof v === 'number' ? String(v) : v
  out['tiers'] = c.tiers.map((t) => ({
    points: String(t.points),
    pct: String(t.pct),
    cap: t.cap === null ? '' : String(t.cap),
  }))
  return out as LoyaltyDraft
}

const LABELS: Partial<Record<keyof LoyaltyConfig, string>> = {
  amount_points: 'Points par tranche',
  amount_per: 'Tranche en FCFA',
  amount_min: 'Montant minimum',
  order_points: 'Points par commande',
  bonus_points: 'Bonus',
  bonus_every: 'Rythme du bonus',
  point_value: 'Valeur du point',
  max_pct: 'Réduction maximale',
  min_points: 'Utilisation minimale',
  expiry_months: 'Expiration',
  notice_days: 'Prévenir le client',
  review_points: 'Points pour le premier avis',
}

const toInt = (label: string, s: string) => {
  const x = Number(s.replace(/\s/g, ''))
  if (!/^\s*[\d\s]+\s*$/.test(s) || !Number.isInteger(x)) throw new Error(`Fidélité, ${label} : un nombre entier.`)
  return x
}

/** Brouillon → réglages ; le serveur refait tous les contrôles. */
export function fromLoyaltyDraft(d: LoyaltyDraft): LoyaltyConfig {
  const out: Record<string, unknown> = {}
  for (const [k, v] of Object.entries(d)) {
    if (k === 'tiers') continue
    out[k] = typeof v === 'string' && k !== 'mode' ? toInt(LABELS[k as keyof LoyaltyConfig] ?? k, v) : v
  }
  out['tiers'] = d.tiers
    .filter((t) => t.points.trim() || t.pct.trim())
    .map((t, i) => ({
      points: toInt(`palier ${i + 1}`, t.points),
      pct: toInt(`palier ${i + 1}`, t.pct),
      cap: t.cap.trim() ? toInt(`plafond du palier ${i + 1}`, t.cap) : null,
    }))
  return out as unknown as LoyaltyConfig
}

/** Points d'une commande terminée (même calcul que le serveur, private.loyalty_points_for). */
export function pointsFor(c: LoyaltyConfig, base: number, nth: number) {
  const amount =
    c.amount_on && base >= c.amount_min ? Math.floor(base / Math.max(c.amount_per, 1)) * c.amount_points : 0
  const order = c.orders_on ? c.order_points : 0
  const bonus =
    c.orders_on && c.bonus_points > 0 && nth > 0 && nth % Math.max(c.bonus_every, 1) === 0 ? c.bonus_points : 0
  return { amount, order, bonus, total: amount + order + bonus }
}

/* ----------------------------------------------------------------------------------------------------------------
 * Lecture et ajustement (fiche client), points en circulation (réglages)
 * -------------------------------------------------------------------------------------------------------------- */
const entrySchema = z.object({
  id: z.number(),
  kind: z.enum(['earned', 'used', 'refunded', 'expired', 'removed', 'adjusted', 'review', 'review_removed', 'visit']),
  points: z.number(),
  label: z.string(),
  reason: z.string().nullable(),
  order_id: z.string().nullable(),
  order_number: z.string().nullable(),
  created_at: z.string(),
  balance: z.number(),
})
const customerSchema = z.object({
  enabled: z.boolean(),
  balance: z.number(),
  completed_orders: z.number(),
  can_spend: z.boolean(),
  can_adjust: z.boolean(),
  config: z.unknown(),
  next_expiry: z.object({ date: z.string(), points: z.number() }).nullable(),
  pending: z.array(
    z.object({ order_id: z.string(), number: z.string(), status: z.string(), points: z.number().nullable() }),
  ),
  history: z.array(entrySchema),
  orders: z.record(z.string(), z.number()),
})
export type CustomerLoyalty = z.infer<typeof customerSchema>
export type LoyaltyEntry = z.infer<typeof entrySchema>

export async function getCustomerLoyalty(userId: string): Promise<CustomerLoyalty> {
  const { data, error } = await supabase.rpc('admin_loyalty_customer', { p_user_id: userId })
  if (error) throw new Error(toFrench(error))
  return customerSchema.parse(data)
}

export async function adjustLoyalty(userId: string, points: number, reason: string): Promise<number> {
  const { data, error } = await supabase.rpc('admin_loyalty_adjust', {
    p_user_id: userId,
    p_points: points,
    p_reason: reason,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ balance: z.number() }).parse(data).balance
}

const overviewSchema = z.object({
  points_held: z.number(),
  value_fcfa: z.number(),
  expiring_soon: z.number(),
  notice_days: z.number(),
  earned_30d: z.number(),
  used_30d: z.number(),
  discount_30d: z.number(),
})
export type LoyaltyOverview = z.infer<typeof overviewSchema>

export async function getLoyaltyOverview(): Promise<LoyaltyOverview> {
  const { data, error } = await supabase.rpc('admin_loyalty_overview')
  if (error) throw new Error(toFrench(error))
  return overviewSchema.parse(data)
}

/* ----------------------------------------------------------------------------------------------------------------
 * Récompense sur une commande (FI-2 : commande saisie ou modifiée par l'équipe) — mêmes calculs que le serveur.
 * -------------------------------------------------------------------------------------------------------------- */
export interface Reward {
  variantId: string
  points: number
  tier: number | null
}

/** Valeur fixe : points utilisables au plus sur une unité à ce prix. */
export const maxPointsFor = (c: LoyaltyConfig, unit: number) =>
  Math.floor((unit * c.max_pct) / 100 / Math.max(c.point_value, 1))

/** Points minimum pour une récompense (valeur fixe : minimum réglé ; paliers : premier palier). */
export const minPointsFor = (c: LoyaltyConfig) =>
  c.mode === 'tiers' ? (c.tiers[0]?.points ?? 1) : Math.max(c.min_points, 1)

export function rewardDiscount(c: LoyaltyConfig, unit: number, r: Reward | null): number {
  if (!r) return 0
  if (c.mode === 'tiers') {
    const t = r.tier ? c.tiers[r.tier - 1] : undefined
    if (!t) return 0
    const d = Math.floor((unit * t.pct) / 100)
    return t.cap === null ? d : Math.min(d, t.cap)
  }
  return r.points * c.point_value
}

/** Récompense par défaut sur un article : le plus de points possible (solde, plafond de l'article). */
export function defaultReward(c: LoyaltyConfig, unit: number, variantId: string, available: number): Reward | null {
  if (c.mode === 'tiers') {
    let tier: number | null = null
    c.tiers.forEach((t, i) => {
      if (t.points <= available) tier = i + 1
    })
    return tier ? { variantId, points: c.tiers[tier - 1]!.points, tier } : null
  }
  const p = Math.min(available, maxPointsFor(c, unit))
  return p >= minPointsFor(c) ? { variantId, points: p, tier: null } : null
}

/** Réglages lus par l'équipe (lecture publique : ce que voit aussi l'application). */
export async function getLoyaltyConfig(): Promise<LoyaltyConfig> {
  const { data, error } = await supabase.from('app_settings').select('value').eq('key', 'loyalty.config').maybeSingle()
  if (error) throw new Error(toFrench(error))
  return parseLoyalty(data?.value ?? { enabled: false })
}

/** Pour l'appel serveur (p_loyalty). */
export const rewardParam = (r: Reward) => ({
  variant_id: r.variantId,
  points: r.points,
  ...(r.tier ? { tier: r.tier } : {}),
})
