import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import type { ReceiptData } from '../../lib/exporter'
import { supabase } from '../../lib/supabase'

const schema = z.object({
  shop: z.object({ name: z.string(), whatsapp: z.string().nullable() }),
  receipt_number: z.string(),
  received_at: z.string(),
  amount_fcfa: z.number(),
  method: z.string(),
  reference: z.string().nullable(),
  voided: z.boolean(),
  void_reason: z.string().nullable(),
  received_by: z.string().nullable(),
  order: z.object({
    number: z.string(),
    created_at: z.string(),
    fulfillment: z.enum(['delivery', 'pickup']),
    items_total_fcfa: z.number(),
    delivery_fee_fcfa: z.number(),
    total_fcfa: z.number(),
    customer: z.string(),
    phone: z.string().nullable(),
    items: z.array(z.object({ title: z.string(), quantity: z.number(), total_fcfa: z.number() })),
  }),
  paid_at_receipt_fcfa: z.number(),
  paid_fcfa: z.number(),
})

/** Contenu d'un reçu (RPC get_receipt : client propriétaire ou équipe). */
export async function getReceipt(paymentId: string): Promise<ReceiptData> {
  const { data, error } = await supabase.rpc('get_receipt', { p_payment_id: paymentId })
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}
