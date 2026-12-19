import { z } from 'zod'
import { exportName, exportWorkbook, type ExportSpec } from '../../lib/exporter'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Statistiques › Fidélité (FI-2, maquette FI2-W-Stats) : admin_loyalty_stats. */
const period = z.object({
  earned: z.number(),
  used: z.number(),
  expired: z.number(),
  removed: z.number(),
  adjusted: z.number(),
  from_amount: z.number(),
  from_orders: z.number(),
  from_bonus: z.number(),
  from_adjust: z.number(),
  // Premiers avis d'une commande (19/12/2026) ; absent d'un serveur antérieur.
  from_reviews: z.number().optional().default(0),
  discount_fcfa: z.number(),
  orders_with_points: z.number(),
  orders: z.number(),
})
const schema = z.object({
  from: z.string(),
  to: z.string(),
  enabled: z.boolean(),
  point_value: z.number(),
  current: period,
  previous: period,
  held: z.number(),
  customers_with_points: z.number(),
  customers_can_spend: z.number(),
  expiring_soon: z.number(),
  notice_days: z.number(),
  daily: z.array(z.object({ day: z.string(), earned: z.number(), used: z.number() })).nullable(),
  customers: z.array(
    z.object({
      id: z.string(),
      name: z
        .string()
        .nullable()
        .transform((v) => v?.trim() || 'Client sans nom'),
      used: z.number(),
      balance: z.number(),
      discount_fcfa: z.number(),
    }),
  ),
  basket_with_points: z.number().nullable(),
  basket_without_points: z.number().nullable(),
  returning: z.object({ earners: z.number(), returned: z.number() }),
  days_between_orders: z.number().nullable(),
})
export type LoyaltyStats = z.infer<typeof schema>

export async function getLoyaltyStats(from: string, to: string): Promise<LoyaltyStats> {
  const { data, error } = await supabase.rpc('admin_loyalty_stats', { p_from: from, p_to: to })
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}

/** Part des commandes payées en partie avec des points (en %). */
export const shareWithPoints = (p: LoyaltyStats['current']) =>
  p.orders ? Math.round((p.orders_with_points / p.orders) * 100) : 0

type Row = (string | number)[]
const sheet = (title: string, headers: string[], rows: Row[], money: number[] = []): ExportSpec<Row> => ({
  title,
  filename: '',
  columns: headers.map((header, i) => ({ header, value: (r: Row) => r[i] ?? null, money: money.includes(i) })),
  rows,
})

export function loyaltySheets(s: LoyaltyStats): ExportSpec<Row>[] {
  const c = s.current
  return [
    sheet(
      'Fidélité',
      ['Indicateur', 'Période', 'Période précédente'],
      [
        ['Points gagnés', c.earned, s.previous.earned],
        ['Points utilisés', c.used, s.previous.used],
        ['Réductions accordées (FCFA)', c.discount_fcfa, s.previous.discount_fcfa],
        ['Commandes avec des points', c.orders_with_points, s.previous.orders_with_points],
        ['Commandes', c.orders, s.previous.orders],
        ['Points expirés', c.expired, s.previous.expired],
        ['Points retirés (retours)', c.removed, s.previous.removed],
        ['Solde en circulation', s.held, ''],
        ['Clients avec des points', s.customers_with_points, ''],
        [`Points qui expirent sous ${s.notice_days} jours`, s.expiring_soon, ''],
      ],
    ),
    sheet(
      'Par jour',
      ['Jour', 'Points gagnés', 'Points utilisés'],
      (s.daily ?? []).map((d) => [d.day, d.earned, d.used]),
    ),
    sheet(
      'Clients',
      ['Client', 'Points utilisés', 'Réduction', 'Solde'],
      s.customers.map((x) => [x.name, x.used, x.discount_fcfa, x.balance]),
      [2],
    ),
  ]
}

export async function exportLoyaltyExcel(s: LoyaltyStats): Promise<void> {
  await exportWorkbook(exportName(`fidelite-${s.from}-au-${s.to}`), loyaltySheets(s))
}
