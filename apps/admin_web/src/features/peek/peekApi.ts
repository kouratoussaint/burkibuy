import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Aperçus « client » et « commande » (D106, lot R1) : mêmes fonctions serveur que la console Android
 * (`admin_customer_peek`, `admin_order_peek`), permissions vérifiées par le serveur.
 */
const customerPeekSchema = z.object({
  id: z.string(),
  name: z.string().nullable(),
  since: z.string().nullable(),
  guest: z.boolean().optional(),
  city: z.string().nullable().optional(),
  whatsapp: z.string().nullable().optional(),
  stats: z.record(z.string(), z.unknown()).nullable().optional(),
  reviews_count: z.number().optional(),
  notes_count: z.number().optional(),
})
export type CustomerPeek = z.infer<typeof customerPeekSchema>

const orderPeekSchema = z.object({
  id: z.string(),
  number: z.string(),
  status: z.string(),
  fulfillment: z.string().nullable(),
  created_at: z.string(),
  total_fcfa: z.number(),
  due_fcfa: z.number().optional(),
  city: z.string().nullable().optional(),
  paid_fcfa: z.number().optional(),
  pay_method: z.string().nullable().optional(),
  articles: z.number().optional(),
  thumbs: z.array(z.string()).optional(),
  customer_id: z.string().nullable().optional(),
})
export type OrderPeek = z.infer<typeof orderPeekSchema>

export async function fetchCustomerPeek(customerId?: string | null, orderId?: string | null): Promise<CustomerPeek | null> {
  const { data, error } = await supabase.rpc('admin_customer_peek', {
    p_user_id: customerId ?? null,
    p_order_id: customerId ? null : (orderId ?? null),
  })
  if (error) throw new Error(toFrench(error))
  return data == null ? null : customerPeekSchema.parse(data)
}

export async function fetchOrderPeek(orderId: string): Promise<OrderPeek | null> {
  const { data, error } = await supabase.rpc('admin_order_peek', { p_order_id: orderId })
  if (error) throw new Error(toFrench(error))
  return data == null ? null : orderPeekSchema.parse(data)
}

/** Nombre de commandes et montant commandé lus dans `stats` (private.customer_stats). */
export function customerFigures(c: CustomerPeek): { orders: number; ordered: number } {
  const s = c.stats ?? {}
  const n = (k: string) => (typeof s[k] === 'number' ? (s[k] as number) : 0)
  return { orders: n('orders_count'), ordered: n('ordered_fcfa') }
}
