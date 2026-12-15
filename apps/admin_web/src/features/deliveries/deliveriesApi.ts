import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Livraisons (lot 8.2) : livraisons du livreur connecté ou toutes (responsable), livreur et date prévue.
 * Les étapes passent par transition_order ; une livraison confiée n'est menée que par son livreur (serveur).
 */
export const deliverySchema = z.object({
  id: z.string(),
  number: z.string(),
  status: z.string(),
  contact_phone: z.string().nullable(),
  total_fcfa: z.number(),
  articles: z.number(),
  address: z.record(z.string(), z.unknown()).nullable(),
  delivery_date: z.string().nullable(),
  courier_id: z.string().nullable(),
  courier_name: z.string().nullable(),
  customer_name: z.string().nullable(),
  transitions: z.array(z.object({ to_status: z.string(), requires_comment: z.boolean() })),
})
export type Delivery = z.infer<typeof deliverySchema>
export type Courier = { id: string; name: string }

export const ACTION_LABELS: Record<string, string> = {
  out_for_delivery: 'Partir en livraison',
  delivered: 'Livrée',
  delivery_failed: 'Échec de livraison',
  returned: 'Retour à la boutique',
}

export const dayLabel = (iso: string) => iso.split('-').reverse().join('/')

export async function listDeliveries(all: boolean): Promise<Delivery[]> {
  const { data, error } = await supabase.rpc('courier_deliveries', { p_all: all })
  if (error) throw new Error(toFrench(error))
  return z.array(deliverySchema).parse(data)
}

export async function listCouriers(): Promise<Courier[]> {
  const { data, error } = await supabase.rpc('delivery_couriers')
  if (error) throw new Error(toFrench(error))
  return z.array(z.object({ id: z.string(), name: z.string() })).parse(data)
}

export async function setDelivery(orderId: string, courierId: string | null, date: string | null): Promise<void> {
  const { error } = await supabase.rpc('set_order_delivery', {
    p_order_id: orderId,
    p_courier_id: courierId,
    p_date: date,
  })
  if (error) throw new Error(toFrench(error))
}

export async function moveDelivery(d: Delivery, to: string, comment: string | null): Promise<void> {
  const { error } = await supabase.rpc('transition_order', {
    p_order_id: d.id,
    p_from: d.status,
    p_to: to,
    p_comment: comment,
  })
  if (error) throw new Error(toFrench(error))
}
