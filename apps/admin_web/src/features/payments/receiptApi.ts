import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import type { ReceiptData } from '../../lib/exporter'
import { supabase } from '../../lib/supabase'

const schema = z.object({
  // Identité de la boutique (lot F2) : seuls les champs renseignés dans Paramètres › Identité sont présents.
  shop: z.object({
    name: z.string(),
    whatsapp: z.string().nullish(),
    phone: z.string().nullish(),
    address: z.string().nullish(),
    city: z.string().nullish(),
    rccm: z.string().nullish(),
    ifu: z.string().nullish(),
    footer: z.string().nullish(),
  }),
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
    discount_fcfa: z.number().default(0),
    promo_code: z.string().nullable().default(null),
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
