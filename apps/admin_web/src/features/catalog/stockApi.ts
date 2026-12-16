import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Stock des articles vierges (lot 3.4) : lecture stock.read, écritures stock.manage, par fonctions serveur. */

export const stockRowSchema = z.object({
  variant_id: z.uuid(),
  product_id: z.uuid(),
  product_name: z.string(),
  sku: z.string(),
  size: z.string().nullable(),
  color_name: z.string().nullable(),
  color_hex: z.string().nullable(),
  on_hand: z.number(),
  reserved: z.number(),
  available: z.number(),
  reorder_threshold: z.number(),
  alert: z.enum(['shortage', 'out', 'reorder', 'ok']),
})
export type StockRow = z.infer<typeof stockRowSchema>

export const ALERT_LABELS: Record<StockRow['alert'], string> = {
  shortage: 'Articles à commander',
  out: 'Rupture',
  reorder: 'À réapprovisionner',
  ok: 'OK',
}

export async function stockOverview(search: string, alertOnly: boolean): Promise<StockRow[]> {
  const { data, error } = await supabase.rpc('stock_overview', { p_search: search || null, p_alert_only: alertOnly })
  if (error) throw new Error(toFrench(error))
  return z.array(stockRowSchema).parse(data ?? [])
}

export async function stockByProduct(): Promise<Map<string, { available: number; alerts: number }>> {
  const { data, error } = await supabase.rpc('stock_by_product')
  if (error) throw new Error(toFrench(error))
  const rows = z.array(z.object({ product_id: z.uuid(), available: z.number(), alerts: z.number() })).parse(data ?? [])
  return new Map(rows.map((r) => [r.product_id, { available: r.available, alerts: r.alerts }]))
}

export async function stockReceive(variantId: string, quantity: number, note: string) {
  const { error } = await supabase.rpc('stock_receive', {
    p_variant_id: variantId,
    p_quantity: quantity,
    p_note: note || null,
  })
  if (error) throw new Error(toFrench(error))
}

export async function stockCount(variantId: string, counted: number, note: string) {
  const { error } = await supabase.rpc('stock_count', {
    p_variant_id: variantId,
    p_counted: counted,
    p_note: note || null,
  })
  if (error) throw new Error(toFrench(error))
}

/** Réglage de plusieurs variantes en une fois (v4) : « add » = entrée, « set » = inventaire ; 200 au plus. */
export async function stockApplyMany(
  items: { variant_id: string; mode: 'add' | 'set'; quantity: number }[],
  note: string | null,
) {
  const { data, error } = await supabase.rpc('stock_apply_many', { p_items: items, p_note: note })
  if (error) throw new Error(toFrench(error))
  return z.number().parse(data)
}

export async function stockSetThreshold(variantId: string, threshold: number) {
  const { error } = await supabase.rpc('stock_set_threshold', { p_variant_id: variantId, p_threshold: threshold })
  if (error) throw new Error(toFrench(error))
}

export const movementSchema = z.object({
  id: z.uuid(),
  kind: z.enum(['receipt', 'adjustment', 'reservation', 'release', 'consumption']),
  quantity: z.number(),
  on_hand_after: z.number(),
  reserved_after: z.number(),
  note: z.string().nullable(),
  order_id: z.uuid().nullable(),
  actor_name: z.string().nullable(),
  created_at: z.string(),
})
export type Movement = z.infer<typeof movementSchema>

export const MOVEMENT_LABELS: Record<Movement['kind'], string> = {
  receipt: 'Entrée',
  adjustment: 'Inventaire',
  reservation: 'Réservation',
  release: 'Libération',
  consumption: 'Sortie production',
}

export async function stockHistory(variantId: string): Promise<Movement[]> {
  const { data, error } = await supabase.rpc('stock_history', { p_variant_id: variantId, p_limit: 50 })
  if (error) throw new Error(toFrench(error))
  return z.array(movementSchema).parse(data ?? [])
}

/** « +5 », « −2 » (signe typographique) pour l'historique. */
export function signed(n: number): string {
  return n > 0 ? `+${n}` : n < 0 ? `−${Math.abs(n)}` : '0'
}
