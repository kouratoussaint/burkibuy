import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import type { PaymentMethod } from '../payments/paymentsApi'
import { type LoyaltyConfig, type Reward, rewardDiscount, rewardParam } from '../settings/loyalty'

/**
 * Commande saisie par l'équipe pour un client (lot C1) : client retrouvé par son WhatsApp ou fiche créée,
 * prix et stock contrôlés par le serveur (admin_create_order).
 */
export type Channel = 'whatsapp' | 'phone' | 'shop'
export const CHANNEL_LABELS: Record<Channel, string> = {
  whatsapp: 'WhatsApp',
  phone: 'Téléphone',
  shop: 'En boutique',
}

export interface NewOrderLine {
  key: string
  productId: string
  productName: string
  variantId: string
  color: string | null
  size: string | null
  quantity: number
  totalFcfa: number
}

export interface NewOrderInput {
  phone: string
  lastName: string
  firstName: string
  /** D96 : e-mail facultatif (nouveau client, ou client connu sans adresse) pour le suivi par e-mail. */
  email: string
  customerId: string | null
  lines: NewOrderLine[]
  fulfillment: 'pickup' | 'delivery'
  city: string
  district: string
  landmark: string
  deliveryFee: number | null
  note: string
  channel: Channel
  confirm: boolean
  paymentAmount: number
  paymentMethod: PaymentMethod
  /** FI-2 : points du client utilisés sur un article. */
  loyalty: Reward | null
}

const customerSchema = z.object({
  id: z.string(),
  last_name: z.string().nullable(),
  first_name: z.string().nullable(),
  whatsapp: z.string().nullable(),
  is_guest: z.boolean().nullable(),
  orders_count: z.number(),
  loyalty_balance: z.number().optional(),
  email: z.string().nullable().optional(),
})
export type FoundCustomer = z.infer<typeof customerSchema>

/** Normalise un numéro saisi : 8 chiffres → +226… ; null si invalide. */
export function normalizePhone(raw: string): string | null {
  const v = raw.replace(/[\s.-]/g, '')
  const full = /^[0-9]{8}$/.test(v) ? `+226${v}` : v
  return /^\+[1-9][0-9]{7,14}$/.test(full) ? full : null
}

export async function findCustomer(phone: string): Promise<FoundCustomer | null> {
  const { data, error } = await supabase.rpc('admin_find_customer', { p_phone: phone })
  if (error) throw new Error(toFrench(error))
  return data ? customerSchema.parse(data) : null
}

/** Prix d'une ligne calculé par le serveur (sans enregistrer de devis) ; refuse si le stock ne suffit pas. */
export async function quoteLine(productId: string, variantId: string, quantity: number): Promise<number> {
  const { data, error } = await supabase.rpc('compute_quote', {
    p_product_id: productId,
    p_lines: [{ variant_id: variantId, quantity }],
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ total_fcfa: z.number() }).parse(data).total_fcfa
}

/** Frais de livraison réglés pour une ville (null si la ville n'a pas de frais). */
export async function deliveryFee(city: string): Promise<number | null> {
  const { data, error } = await supabase.rpc('delivery_quote', { p_city: city })
  if (error) return null
  return typeof data === 'number' ? data : null
}

/** Problème bloquant du formulaire, ou null si la commande peut être créée. */
export function newOrderProblem(f: NewOrderInput): string | null {
  if (!normalizePhone(f.phone)) return 'Numéro WhatsApp du client : 8 chiffres, ou format international (+226…).'
  if (!f.customerId && !f.lastName.trim() && !f.firstName.trim())
    return 'Nom du client obligatoire pour un nouveau client.'
  if (f.lines.length === 0) return 'Ajoutez au moins un article.'
  if (f.fulfillment === 'delivery' && !f.city.trim()) return 'Ville de livraison obligatoire.'
  if (f.paymentAmount < 0) return 'Montant payé invalide.'
  if (f.paymentAmount > newOrderTotals(f).total && !f.loyalty) return 'Le montant payé dépasse le total.'
  return null
}

/** Prix d'une unité d'une ligne (une couleur · taille par ligne). */
export const unitOf = (l: NewOrderLine) => Math.round(l.totalFcfa / Math.max(l.quantity, 1))

export function newOrderTotals(f: NewOrderInput, config?: LoyaltyConfig | null) {
  const items = f.lines.reduce((s, l) => s + l.totalFcfa, 0)
  const fee = f.fulfillment === 'delivery' ? (f.deliveryFee ?? 0) : 0
  const line = f.loyalty ? f.lines.find((l) => l.variantId === f.loyalty!.variantId) : undefined
  const points = config && line ? Math.min(rewardDiscount(config, unitOf(line), f.loyalty), items) : 0
  return { items, fee, points, total: items + fee - points }
}

export async function createOrder(f: NewOrderInput): Promise<{ id: string; number: string }> {
  const { data, error } = await supabase.rpc('admin_create_order', {
    p_customer: {
      ...(f.customerId
        ? { user_id: f.customerId }
        : { phone: f.phone, last_name: f.lastName.trim(), first_name: f.firstName.trim() }),
      ...(f.email.trim() ? { email: f.email.trim() } : {}),
    },
    p_items: f.lines.map((l) => ({
      product_id: l.productId,
      lines: [{ variant_id: l.variantId, quantity: l.quantity }],
    })),
    p_fulfillment: f.fulfillment,
    p_address:
      f.fulfillment === 'delivery'
        ? { city: f.city.trim(), district: f.district.trim(), landmark: f.landmark.trim() }
        : null,
    p_delivery_fee: f.fulfillment === 'delivery' ? f.deliveryFee : null,
    p_note: f.note.trim() || null,
    p_channel: f.channel,
    p_confirm: f.confirm,
    p_payment: f.paymentAmount > 0 ? { amount: f.paymentAmount, method: f.paymentMethod } : null,
    p_loyalty: f.loyalty && f.customerId ? rewardParam(f.loyalty) : null,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ id: z.string(), number: z.string() }).parse(data)
}
