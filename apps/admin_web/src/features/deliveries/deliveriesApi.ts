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
  route_position: z.number().nullable().optional(),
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

/** Ordre de la tournée (10.6, Q4) : position 1, 2, 3… dans l'ordre donné ; le serveur ne range que les livraisons
 * confiées au livreur connecté, ou toutes pour un responsable. */
export async function setRouteOrder(orderIds: string[]): Promise<void> {
  const { error } = await supabase.rpc('set_route_order', { p_order_ids: orderIds })
  if (error) throw new Error(toFrench(error))
}

/** Déplace l'élément d'indice `from` à l'indice `to` (glisser-déposer ou flèches). */
export function moveItem<T>(list: readonly T[], from: number, to: number): T[] {
  if (from === to || from < 0 || to < 0 || from >= list.length || to >= list.length) return [...list]
  const next = [...list]
  const moved = next.splice(from, 1)
  next.splice(to, 0, ...moved)
  return next
}
