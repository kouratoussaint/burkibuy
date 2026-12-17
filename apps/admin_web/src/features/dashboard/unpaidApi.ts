import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Commandes pas encore encaissées (demande du 17/12/2026) : admin_unpaid_orders (stats.finance ou payments.record). */
const schema = z.object({
  count: z.number(),
  total_fcfa: z.number(),
  handed_over_count: z.number(),
  handed_over_fcfa: z.number(),
  items: z.array(
    z.object({
      id: z.string(),
      number: z.string(),
      customer: z.string(),
      status: z.string(),
      created_at: z.string(),
      fulfillment: z.string(),
      total_fcfa: z.number(),
      paid_fcfa: z.number(),
      balance_fcfa: z.number(),
      handed_over: z.boolean(),
    }),
  ),
})
export type UnpaidOrders = z.infer<typeof schema>

export async function getUnpaidOrders(limit = 50): Promise<UnpaidOrders> {
  const { data, error } = await supabase.rpc('admin_unpaid_orders', { p_limit: limit })
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}
