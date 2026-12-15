import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Encaissements à la réception (lot 8.3) : record_payment (idempotent), void_payment, journal de caisse. */
export const METHOD_LABELS = { cash: 'Espèces', mobile_money: 'Mobile money', other: 'Autre' } as const
export type PaymentMethod = keyof typeof METHOD_LABELS

export const paymentSchema = z.object({
  id: z.string(),
  receipt_number: z.string(),
  amount_fcfa: z.number(),
  method: z.enum(['cash', 'mobile_money', 'other']),
  reference: z.string().nullable(),
  received_at: z.string(),
  voided: z.boolean(),
  void_reason: z.string().nullable(),
  received_by: z.string().nullable(),
})
export type Payment = z.infer<typeof paymentSchema>

const journalSchema = z.object({
  items: z.array(paymentSchema.extend({ order_id: z.string(), order_number: z.string(), note: z.string().nullable() })),
  total_fcfa: z.number(),
  by_method: z.record(z.string(), z.number()),
  can_void: z.boolean(),
})
export type Journal = z.infer<typeof journalSchema>

export async function recordPayment(v: {
  orderId: string
  amount: number
  method: PaymentMethod
  key: string
  reference: string
  note: string
}): Promise<string> {
  const { data, error } = await supabase.rpc('record_payment', {
    p_order_id: v.orderId,
    p_amount_fcfa: v.amount,
    p_method: v.method,
    p_idempotency_key: v.key,
    p_reference: v.reference.trim() || null,
    p_note: v.note.trim() || null,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ receipt_number: z.string() }).parse(data).receipt_number
}

export async function voidPayment(id: string, reason: string): Promise<void> {
  const { error } = await supabase.rpc('void_payment', { p_payment_id: id, p_reason: reason })
  if (error) throw new Error(toFrench(error))
}

export async function getJournal(from: string, to: string): Promise<Journal> {
  const { data, error } = await supabase.rpc('admin_list_payments', { p_from: from, p_to: to })
  if (error) throw new Error(toFrench(error))
  return journalSchema.parse(data)
}

export const when = (iso: string) =>
  new Date(iso).toLocaleString('fr-FR', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  })
