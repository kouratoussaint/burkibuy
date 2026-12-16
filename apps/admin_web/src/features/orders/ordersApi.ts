import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { paymentSchema } from '../payments/paymentsApi'

/**
 * Module Commandes de l'administration (lot 6.7). Toutes les actions passent par des RPC :
 * transitions (table des transitions, permission, précondition, verrou optimiste), décisions sur
 * les demandes de modification (orders.manage), notes internes.
 */
export const STATUS_LABELS = {
  received: 'Reçue',
  technical_check: 'Contrôle technique',
  human_review: 'Revue humaine',
  correction_requested: 'Correction demandée',
  approved: 'Confirmée',
  production_preparation: 'En préparation',
  in_production: 'En production',
  quality_control: 'Contrôle qualité',
  ready: 'Prête',
  ready_for_pickup: 'Prête au retrait',
  out_for_delivery: 'En livraison',
  delivered: 'Livrée',
  collected: 'Retirée',
  delivery_failed: 'Livraison échouée',
  returned: 'Retournée',
  closed: 'Clôturée',
  cancelled: 'Annulée',
} as const
export type OrderStatus = keyof typeof STATUS_LABELS
const statusSchema = z.enum(Object.keys(STATUS_LABELS) as [OrderStatus, ...OrderStatus[]])

export const CHANGE_LABELS = {
  pending: 'En attente',
  accepted: 'Acceptée',
  rejected: 'Refusée',
  withdrawn: 'Retirée',
} as const

export const fcfa = (n: number) => `${n.toLocaleString('fr-FR')} FCFA`

export function actionLabel(to: OrderStatus): string {
  if (to === 'cancelled') return 'Annuler la commande'
  if (to === 'correction_requested') return 'Demander une correction'
  if (to === 'approved') return 'Confirmer la commande'
  return `Passer à « ${STATUS_LABELS[to]} »`
}

const rowSchema = z.object({
  id: z.uuid(),
  number: z.string(),
  status: statusSchema,
  fulfillment: z.enum(['delivery', 'pickup']),
  total_fcfa: z.number(),
  created_at: z.string(),
  is_sample_pricing: z.boolean(),
  customer_name: z.string().nullable(),
  articles: z.number(),
  pending_change: z.boolean(),
})
export type OrderRow = z.infer<typeof rowSchema>

const listSchema = z.object({ items: z.array(rowSchema), counts: z.record(z.string(), z.number()) })

export async function listOrders(status: OrderStatus | null, search: string) {
  const { data, error } = await supabase.rpc('admin_list_orders', {
    p_status: status,
    p_search: search || null,
    p_limit: 100,
  })
  if (error) throw new Error(toFrench(error))
  return listSchema.parse(data)
}

const detailSchema = z.object({
  id: z.uuid(),
  number: z.string(),
  status: statusSchema,
  fulfillment: z.enum(['delivery', 'pickup']),
  address: z.record(z.string(), z.string()).nullable(),
  contact_phone: z.string().nullable(),
  note: z.string().nullable(),
  items_total_fcfa: z.number(),
  delivery_fee_fcfa: z.number(),
  total_fcfa: z.number(),
  is_sample_pricing: z.boolean(),
  created_at: z.string(),
  pickup_place: z.string().nullable(),
  items: z.array(
    z.object({
      id: z.uuid(),
      title: z.string(),
      product_name: z.string(),
      quantity: z.number(),
      total_fcfa: z.number(),
      techniques: z.record(z.string(), z.string()),
      creation_version_id: z.string().nullable(),
      version_no: z.number().nullable(),
      lines: z.array(
        z.object({ size: z.string().nullable(), color_name: z.string().nullable(), quantity: z.number() }),
      ),
    }),
  ),
  events: z.array(z.object({ to_status: statusSchema, comment: z.string().nullable(), created_at: z.string() })),
  change_requests: z.array(
    z.object({
      id: z.uuid(),
      message: z.string(),
      status: z.enum(['pending', 'accepted', 'rejected', 'withdrawn']),
      price_delta_fcfa: z.number().nullable(),
      proposed_version_no: z.number().nullable(),
      decision_note: z.string().nullable(),
      created_at: z.string(),
    }),
  ),
  customer: z
    .object({
      id: z.string().optional(),
      name: z.string().nullable(),
      whatsapp: z.string().nullable(),
      email: z.string().nullable(),
    })
    .nullable(),
  notes: z.array(z.object({ id: z.uuid(), body: z.string(), created_at: z.string(), author: z.string().nullable() })),
  transitions: z.array(
    z.object({ to_status: statusSchema, requires_comment: z.boolean(), blocked_reason: z.string().nullable() }),
  ),
  can_decide_changes: z.boolean(),
  paid_fcfa: z.number().default(0),
  balance_fcfa: z.number().optional(),
  payments: z.array(paymentSchema).default([]),
  // Captures de paiement de la commande (payments.record), messages rapides et messages au client (v5).
  proofs: z
    .array(
      z.object({
        id: z.string(),
        method: z.enum(['orange_money', 'moov_money']),
        amount_fcfa: z.number(),
        image_path: z.string().nullable(),
        status: z.enum(['pending', 'validated', 'rejected']),
        reject_reason: z.string().nullable(),
        created_at: z.string(),
        reviewer: z.string().nullable().optional(),
      }),
    )
    .nullable()
    .default(null),
  can_review_proofs: z.boolean().default(false),
  quick_messages: z.array(z.string()).nullable().default(null),
  step_messages: z
    .array(z.object({ to_status: statusSchema, message: z.string(), at: z.string(), author: z.string().nullable() }))
    .default([]),
})
export type OrderDetail = z.infer<typeof detailSchema>

export async function getOrder(id: string): Promise<OrderDetail> {
  const { data, error } = await supabase.rpc('admin_get_order', { p_order_id: id })
  if (error) throw new Error(toFrench(error))
  return detailSchema.parse(data)
}

export async function transitionOrder(id: string, from: OrderStatus, to: OrderStatus, comment: string | null) {
  const { error } = await supabase.rpc('transition_order', {
    p_order_id: id,
    p_from: from,
    p_to: to,
    p_comment: comment,
  })
  if (error) throw new Error(toFrench(error))
}

export async function decideChange(requestId: string, accept: boolean, note: string | null) {
  const { error } = await supabase.rpc('decide_change_request', { p_id: requestId, p_accept: accept, p_note: note })
  if (error) throw new Error(toFrench(error))
}

export async function addNote(orderId: string, body: string) {
  const { error } = await supabase.rpc('add_order_note', { p_order_id: orderId, p_body: body })
  if (error) throw new Error(toFrench(error))
}
