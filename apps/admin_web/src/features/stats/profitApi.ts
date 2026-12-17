import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Statistiques › Bénéfice (P2-B, D101) : admin_profit (stats.finance). Ventes terminées = commandes livrées ou
 * retirées et payées ; marge brute = ventes d'articles à coût connu − coût gardé à la vente ; bénéfice = ventes
 * terminées − ventes à coût inconnu − coût des articles − dépenses.
 */
const period = z.object({
  sales_fcfa: z.number(),
  orders: z.number(),
  delivery_fees_fcfa: z.number(),
  items_sales_fcfa: z.number(),
  known_sales_fcfa: z.number(),
  unknown_sales_fcfa: z.number(),
  unknown_pieces: z.number(),
  pieces: z.number(),
  cost_fcfa: z.number(),
  gross_margin_fcfa: z.number(),
  margin_pct: z.number().nullable(),
  expenses_fcfa: z.number(),
  expenses_count: z.number(),
  profit_fcfa: z.number(),
  by_category: z.array(
    z.object({ name: z.string(), sales_fcfa: z.number(), margin_fcfa: z.number(), margin_pct: z.number().nullable() }),
  ),
  products: z.array(
    z.object({
      id: z.string(),
      name: z.string(),
      thumb: z.string().nullable(),
      pieces: z.number(),
      sales_fcfa: z.number(),
      margin_fcfa: z.number().nullable(),
      margin_pct: z.number().nullable(),
      unknown: z.boolean(),
    }),
  ),
  unknown_products: z.array(z.object({ id: z.string(), name: z.string() })),
  expenses_by_category: z.array(z.object({ name: z.string(), amount_fcfa: z.number() })),
})
export type ProfitPeriod = z.infer<typeof period>
const schema = z.object({
  from: z.string(),
  to: z.string(),
  prev_from: z.string(),
  prev_to: z.string(),
  margin_drop_pts: z.number(),
  current: period,
  previous: period,
})
export type Profit = z.infer<typeof schema>

export async function getProfit(from: string, to: string): Promise<Profit> {
  const { data, error } = await supabase.rpc('admin_profit', { p_from: from, p_to: to })
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}

/** Écart de marge en points (une décimale), null sans comparaison possible. */
export function marginDelta(p: Profit): number | null {
  const a = p.current.margin_pct
  const b = p.previous.margin_pct
  return a == null || b == null ? null : Math.round((a - b) * 10) / 10
}
