import { type Reward, rewardParam } from '../settings/loyalty'
import { z } from 'zod'
import type { IconName } from '../../ui/Icon'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { paymentSchema } from '../payments/paymentsApi'
import { dateTime } from '../../ui/format'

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
  closed: 'Terminée',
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
  /** Dû sans la livraison, payée en espèces au livreur (B87). */
  due_fcfa: z.number().optional(),
  created_at: z.string(),
  is_sample_pricing: z.boolean(),
  customer_name: z.string().nullable(),
  articles: z.number(),
  pending_change: z.boolean(),
  // Console v3 (même RPC que la console Android) : ville, vignettes, payé, moyen de paiement, capture en attente.
  city: z.string().nullable().optional(),
  thumbs: z.array(z.string()).default([]),
  paid_fcfa: z.number().default(0),
  pay_method: z.string().nullable().default(null),
  proof_pending: z.boolean().default(false),
  /** Partie payée à la commande, pas encore payée : la boutique ne la voit pas encore (B79). */
  awaiting_payment: z.boolean().default(false),
  // Lot V2 : vendeur (vide pour BurkiBuy), qui livre, retard de réponse.
  shop_name: z.string().nullable().default(null),
  /** Lot 2 : boutique (BurkiBuy comprise) et téléphone du client. */
  shop_id: z.string().nullable().default(null),
  shop_logo: z.string().nullable().default(null),
  phone: z.string().nullable().default(null),
  handed_by: z.enum(['seller', 'platform']).default('platform'),
  // Jamais null : une partie pas encore payée n'est pas en retard (correction du 29/12/2026).
  late: z.boolean().nullish().transform((v) => v ?? false),
  parts: z.number().default(1),
})
export type OrderRow = z.infer<typeof rowSchema>

const listSchema = z.object({
  items: z.array(rowSchema),
  counts: z.record(z.string(), z.number()),
  late: z.number().default(0),
  awaiting: z.number().default(0),
})

export async function listOrders(status: OrderStatus | null, search: string, limit = 100, shopId: string | null = null, late = false, range = { from: '', to: '' }) {
  const { data, error } = await supabase.rpc('admin_list_orders', {
    p_status: status,
    p_search: search || null,
    p_limit: limit,
    p_shop_id: shopId,
    p_late: late,
    p_from: range.from || null,
    p_to: range.to || null,
  })
  if (error) throw new Error(toFrench(error))
  return listSchema.parse(data)
}

/** Boutiques qui ont des commandes (filtre « Vendeur »). */
export async function fetchOrderShops(): Promise<{ id: string; name: string }[]> {
  const { data, error } = await supabase.rpc('admin_order_shops')
  if (error) throw new Error(toFrench(error))
  return z.array(z.object({ id: z.string(), name: z.string() })).parse(data)
}

const shopRef = z.object({ id: z.string(), name: z.string(), city: z.string().nullish(), is_platform: z.boolean() })
const groupSchema = z.object({
  number: z.string(),
  customer: z.string(),
  total_fcfa: z.number(),
  can_manage: z.boolean(),
  can_cancel: z.boolean(),
  parts: z.array(
    z.object({
      id: z.string(),
      number: z.string(),
      status: statusSchema,
      fulfillment: z.enum(['delivery', 'pickup']),
      handed_by: z.enum(['seller', 'platform']),
      created_at: z.string(),
      items_total_fcfa: z.number(),
      delivery_fee_fcfa: z.number(),
      paid_fcfa: z.number(),
      late: z.boolean(),
      reminded_at: z.string().nullable(),
      shop: shopRef,
      items: z.array(z.object({ name: z.string(), quantity: z.number(), total_fcfa: z.number() })),
      steps: z.record(z.string(), z.string()),
    }),
  ),
})
export type OrderGroup = z.infer<typeof groupSchema>
export type OrderPart = OrderGroup['parts'][number]

/** Commande entière d'un client : une part par vendeur (lot V2). */
export async function getOrderGroup(id: string): Promise<OrderGroup> {
  const { data, error } = await supabase.rpc('admin_order_group', { p_order_id: id })
  if (error) throw new Error(toFrench(error))
  return groupSchema.parse(data)
}

/** Lot C1 : rappel au client d'une commande payée à la commande et pas encore payée (une fois par heure au plus). */
export async function remindPayment(id: string): Promise<void> {
  const { error } = await supabase.rpc('admin_remind_order_payment', { p_order_id: id })
  if (error) throw new Error(toFrench(error))
}

export async function remindSeller(id: string): Promise<void> {
  const { error } = await supabase.rpc('admin_remind_seller', { p_order_id: id })
  if (error) throw new Error(toFrench(error))
}

/** « livré par le vendeur », « livré par BurkiBuy » ou « retrait chez le vendeur ». */
export function handedLabel(o: Pick<OrderPart, 'fulfillment' | 'handed_by'>, platform: boolean): string {
  if (o.fulfillment === 'pickup') return platform ? 'Retrait à la boutique' : 'Retrait chez le vendeur'
  return `Livré par ${o.handed_by === 'seller' ? 'le vendeur' : 'BurkiBuy'}`
}

/** « 40 min », « 6 h 10 », « 3 jours » écoulés. */
export function waitingFor(since: string, now = Date.now()): string {
  const min = Math.max(1, Math.floor((now - new Date(since).getTime()) / 60_000))
  if (min < 60) return `${min} min`
  const h = Math.floor(min / 60)
  if (h >= 48) return `${Math.floor(h / 24)} jours`
  return min % 60 === 0 ? `${h} h` : `${h} h ${String(min % 60).padStart(2, '0')}`
}

const detailSchema = z.object({
  id: z.uuid(),
  number: z.string(),
  status: statusSchema,
  fulfillment: z.enum(['delivery', 'pickup']),
  address: z
    .looseObject({ label: z.string().nullish(), city: z.string().nullish(), district: z.string().nullish(), sector: z.string().nullish(), landmark: z.string().nullish() })
    .nullable(),
  contact_phone: z.string().nullable(),
  note: z.string().nullable(),
  items_total_fcfa: z.number(),
  delivery_fee_fcfa: z.number(),
  total_fcfa: z.number(),
  /** Dû sans la livraison, payée en espèces au livreur (B87). */
  due_fcfa: z.number().optional(),
  delivery_apart: z.boolean().optional(),
  delivery_offered_fcfa: z.number().optional(),
  delivery_offered_by: z.enum(['platform', 'shop']).nullable().optional(),
  is_sample_pricing: z.boolean(),
  created_at: z.string(),
  pickup_place: z.string().nullable(),
  shop: shopRef.optional(),
  parts: z.number().default(1),
  // Lot C1 : payée à la commande, pas encore payée ; la boutique ne la voit pas encore.
  awaiting_payment: z.boolean().default(false),
  can_remind_payment: z.boolean().default(false),
  payment_reminded_at: z.string().nullable().default(null),
  items: z.array(
    z.object({
      id: z.uuid(),
      title: z.string(),
      product_id: z.string().nullish(),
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
  // Livraison : livreur, date prévue et livreurs proposables (deliveries.manage).
  delivery: z
    .object({
      courier_id: z.string().nullable(),
      courier_name: z.string().nullable(),
      date: z.string().nullable(),
      can_assign: z.boolean().default(false),
      couriers: z
        .array(z.object({ id: z.string(), name: z.string() }))
        .nullable()
        .default([]),
    })
    .nullable()
    .optional(),
  step_messages: z
    .array(z.object({ to_status: statusSchema, message: z.string(), at: z.string(), author: z.string().nullable() }))
    .default([]),
  // Lot C1 : origine de la commande (app ou saisie par l'équipe) ; C2/C3 : remise.
  channel: z.enum(['app', 'whatsapp', 'phone', 'shop']).default('app'),
  created_by_name: z.string().nullable().optional(),
  discount_fcfa: z.number().default(0),
  promo_code: z.string().nullable().optional(),
  // Lot FI : points de fidélité utilisés (part de la remise), gagnés ou en attente.
  loyalty_points_used: z.number().default(0),
  loyalty_discount_fcfa: z.number().default(0),
  loyalty_earned: z.number().nullable().optional(),
  loyalty_pending: z.number().nullable().optional(),
  // FI-2 : récompense appliquée, solde du client, réglages et prix d'une unité (bloc points de la modification).
  loyalty_reward: z
    .object({ variant_id: z.string(), points: z.number(), tier: z.number().optional() })
    .nullable()
    .optional(),
  loyalty_balance: z.number().nullable().optional(),
  loyalty_config: z.unknown().optional(),
  loyalty_units: z.record(z.string(), z.number()).optional(),
  // P2-A (C14) : notes de l'équipe sur le client, rappelées pour la préparation.
  customer_notes: z
    .object({
      count: z.number(),
      last: z.object({ body: z.string(), created_at: z.string(), author: z.string() }).nullable(),
    })
    .optional(),
  // Lot C2 : modification avant préparation.
  can_edit: z.boolean().default(false),
  edit_lines: z
    .array(
      z.object({
        product_id: z.string(),
        product_name: z.string(),
        variant_id: z.string(),
        color: z.string().nullable(),
        size: z.string().nullable(),
        quantity: z.number(),
      }),
    )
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

/** Teinte de la pastille d'étape (maquette W3). */
export function statusTone(status: OrderStatus): 'ok' | 'warn' | 'bad' | 'info' | 'mute' {
  if (status === 'received' || status === 'correction_requested' || status === 'delivery_failed') return 'warn'
  if (status === 'cancelled' || status === 'returned') return 'bad'
  if (['ready', 'ready_for_pickup', 'delivered', 'collected', 'closed'].includes(status)) return 'ok'
  return 'info'
}

/** Onglets de la liste des commandes (maquette W3-Commandes) : regroupent plusieurs étapes. */
export const ORDER_TABS = [
  { id: 'all', label: 'Toutes', icon: 'list', statuses: null },
  { id: 'awaiting', label: 'Attendent le paiement', icon: 'hour', statuses: null },
  { id: 'received', label: 'Reçues', icon: 'box', statuses: ['received'] },
  { id: 'late', label: 'En retard', icon: 'clock', statuses: null },
  { id: 'proofs', label: 'Captures', icon: 'receipt', statuses: null },
  {
    id: 'prepare',
    label: 'À préparer',
    icon: 'box',
    statuses: [
      'approved',
      'production_preparation',
      'in_production',
      'quality_control',
      'technical_check',
      'human_review',
      'correction_requested',
    ],
  },
  {
    id: 'delivery',
    label: 'Prêtes et en livraison',
    icon: 'truck',
    statuses: ['ready', 'ready_for_pickup', 'out_for_delivery', 'delivery_failed'],
  },
  { id: 'done', label: 'Terminées', icon: 'check', statuses: ['delivered', 'collected', 'closed'] },
  { id: 'cancelled', label: 'Annulées', icon: 'x', statuses: ['cancelled', 'returned'] },
] as const satisfies readonly { id: string; label: string; icon: IconName; statuses: readonly OrderStatus[] | null }[]
export type OrderTab = (typeof ORDER_TABS)[number]['id']

/** Une commande appartient-elle à l'onglet ? (« Captures » : une capture attend d'être vérifiée.) */
export function inTab(
  row: Pick<OrderRow, 'status' | 'proof_pending' | 'late'> & { awaiting_payment?: boolean },
  tab: OrderTab,
): boolean {
  if (tab === 'all') return true
  if (tab === 'late') return row.late
  if (tab === 'proofs') return row.proof_pending
  if (tab === 'awaiting') return !!row.awaiting_payment
  // « Reçues » : ce que les boutiques ont à confirmer ; une commande qui attend le paiement n'y est pas encore.
  if (tab === 'received' && row.awaiting_payment) return false
  const t = ORDER_TABS.find((x) => x.id === tab)
  return !!t?.statuses && (t.statuses as readonly OrderStatus[]).includes(row.status)
}

/** Nombre de commandes d'un onglet, d'après les compteurs par étape renvoyés par le serveur. */
export function tabCount(
  counts: Record<string, number>,
  tab: OrderTab,
  proofs: number | null,
  late: number | null = null,
  awaiting = 0,
): number | null {
  if (tab === 'late') return late
  if (tab === 'proofs') return proofs
  if (tab === 'awaiting') return awaiting
  if (tab === 'received') return Math.max((counts.received ?? 0) - awaiting, 0)
  const t = ORDER_TABS.find((x) => x.id === tab)
  if (!t) return null
  if (!t.statuses) return Object.values(counts).reduce((a, b) => a + b, 0)
  return (t.statuses as readonly OrderStatus[]).reduce((a, s) => a + (counts[s] ?? 0), 0)
}

/** Étapes montrées dans le bandeau, regroupant les statuts internes (même lecture que l'application). */
export function orderSteps(o: Pick<OrderDetail, 'status' | 'fulfillment' | 'events'>) {
  const pickup = o.fulfillment === 'pickup'
  const groups: { label: string; statuses: OrderStatus[] }[] = [
    { label: 'Reçue', statuses: ['received'] },
    {
      label: 'Confirmée',
      statuses: [
        'approved',
        'technical_check',
        'human_review',
        'correction_requested',
        'production_preparation',
        'in_production',
        'quality_control',
      ],
    },
    { label: 'Prête', statuses: ['ready', 'ready_for_pickup'] },
    ...(pickup ? [] : [{ label: 'En livraison', statuses: ['out_for_delivery', 'delivery_failed'] as OrderStatus[] }]),
    { label: pickup ? 'Retirée' : 'Livrée', statuses: ['delivered', 'collected', 'closed'] },
  ]
  const current = groups.findIndex((g) => g.statuses.includes(o.status))
  return groups.map((g, i) => {
    const event = o.events.find((e) => g.statuses.includes(e.to_status))
    return {
      label: g.label,
      at: event ? dateTime(event.created_at) : '',
      state:
        current < 0
          ? ('todo' as const)
          : i < current
            ? ('done' as const)
            : i === current
              ? ('now' as const)
              : ('todo' as const),
    }
  })
}

/** Lot C2 : modifier une commande avant sa préparation (articles, frais, remise) ; null = inchangé. */
export async function updateOrder(
  id: string,
  change: {
    lines: { product_id: string; variant_id: string; quantity: number }[] | null
    deliveryFee: number | null
    discount: number | null
    reason: string
    /** FI-2 : undefined = points inchangés ; null = retirer les points ; sinon nouvelle récompense. */
    loyalty?: Reward | null
  },
) {
  const { data, error } = await supabase.rpc('admin_update_order', {
    p_order_id: id,
    p_items: change.lines?.map((l) => ({
      product_id: l.product_id,
      lines: [{ variant_id: l.variant_id, quantity: l.quantity }],
    })),
    p_delivery_fee: change.deliveryFee,
    p_discount: change.discount,
    p_reason: change.reason.trim() || null,
    p_loyalty:
      change.loyalty === undefined ? null : change.loyalty === null ? { remove: true } : rewardParam(change.loyalty),
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ total_fcfa: z.number() }).parse(data)
}
