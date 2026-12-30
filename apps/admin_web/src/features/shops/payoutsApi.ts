import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Argent des vendeurs (lot V3) : retraits, règlements des sommes dues, chiffres. Droits contrôlés par la base. */
async function rpc<T>(name: string, args: Record<string, unknown>, schema: z.ZodType<T>): Promise<T> {
  const { data, error } = await supabase.rpc(name, args)
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}
async function run(name: string, args: Record<string, unknown>): Promise<void> {
  const { error } = await supabase.rpc(name, args)
  if (error) throw new Error(toFrench(error))
}

export const PAYOUT_FILTERS = [
  { id: 'all', label: 'Tous' },
  { id: 'requested', label: 'À envoyer' },
  { id: 'paid', label: 'Envoyés' },
  { id: 'refused', label: 'Refusés' },
] as const
export type PayoutFilter = (typeof PAYOUT_FILTERS)[number]['id']

const method = z.enum(['orange_money', 'moov_money'])
export const METHOD_LABELS = { orange_money: 'Orange Money', moov_money: 'Moov Money' } as const

const shop = z.object({
  id: z.string(),
  name: z.string(),
  city: z.string().default(''),
  seller_type: z.enum(['individual', 'company']).optional(),
})
const payout = z.object({
  id: z.string(),
  number: z.string(),
  amount_fcfa: z.number(),
  method,
  phone: z.string(),
  holder: z.string(),
  status: z.enum(['requested', 'paid', 'refused', 'cancelled']),
  requested_at: z.string(),
  due_at: z.string(),
  decided_at: z.string().nullable(),
  reference: z.string().nullable(),
  reason: z.string().nullable(),
  shop,
})
export type Payout = z.infer<typeof payout>

const settlement = z.object({
  id: z.string(),
  shop: z.object({ id: z.string(), name: z.string() }),
  method,
  amount_fcfa: z.number(),
  image_path: z.string(),
  created_at: z.string(),
})
export type Settlement = z.infer<typeof settlement>
const debtor = z.object({
  id: z.string(),
  name: z.string(),
  city: z.string(),
  debt_fcfa: z.number(),
  blocked: z.boolean(),
  warned: z.boolean(),
})
const listSchema = z.object({
  counts: z.record(z.string(), z.number()),
  due_fcfa: z.number(),
  delay_hours: z.number(),
  debt_limit_fcfa: z.number(),
  items: z.array(payout),
  debtors: z.array(debtor),
  settlements: z.array(settlement),
})
export type PayoutList = z.infer<typeof listSchema>
export const fetchPayouts = (status: PayoutFilter) => rpc('admin_payouts', { p_status: status }, listSchema)

const line = z.object({
  kind: z.string(),
  order_number: z.string().nullable(),
  order_id: z.string().nullable(),
  amount_fcfa: z.number(),
  cash: z.boolean(),
})
export type PayoutLine = z.infer<typeof line>
const detailSchema = payout.extend({
  lines: z.array(line),
  carried_fcfa: z.number(),
  left_fcfa: z.number(),
  proof_path: z.string().nullable(),
  decided_by: z.string().nullable(),
  own_shop: z.boolean(),
  can_verify: z.boolean(),
  identity: z.array(z.object({ id: z.string(), kind: z.enum(['id_front', 'id_back']) })),
})
export type PayoutDetail = z.infer<typeof detailSchema>
/** Ouvrir une demande la réserve : le vendeur ne peut plus l'annuler pendant l'envoi. */
export const fetchPayout = (id: string) => rpc('admin_payout', { p_id: id }, detailSchema)

const BUCKET = 'shop-payments'
export async function payPayout(p: PayoutDetail, reference: string, proof: File | null): Promise<void> {
  let path: string | null = null
  if (proof) {
    if (!/^image\/(jpeg|png|webp)$/.test(proof.type)) throw new Error('Choisissez une image JPEG, PNG ou WebP.')
    if (proof.size > 5 * 1024 * 1024) throw new Error('Image trop lourde (5 Mo au plus).')
    path = `${p.shop.id}/${crypto.randomUUID()}.${proof.type === 'image/jpeg' ? 'jpg' : proof.type.slice(6)}`
    const { error } = await supabase.storage.from(BUCKET).upload(path, proof, { contentType: proof.type })
    if (error) throw new Error('Envoi de la capture impossible. Réessayez.')
  }
  await run('admin_pay_payout', { p_id: p.id, p_reference: reference, p_proof_path: path })
}
export const refusePayout = (id: string, reason: string) => run('admin_refuse_payout', { p_id: id, p_reason: reason })
export const decideSettlement = (id: string, accept: boolean, amount: number | null, reason: string | null) =>
  run('admin_decide_settlement', { p_id: id, p_accept: accept, p_amount_fcfa: amount, p_reason: reason })

/** Lien temporaire (10 minutes) vers une capture. */
export async function captureUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from(BUCKET).createSignedUrl(path, 600)
  if (error || !data) throw new Error('Capture introuvable.')
  return data.signedUrl
}

const figure = z.object({
  id: z.string(),
  name: z.string(),
  city: z.string(),
  is_platform: z.boolean(),
  status: z.enum(['open', 'suspended', 'closed']),
  blocked: z.boolean(),
  warned: z.boolean(),
  sales_fcfa: z.number(),
  commission_fcfa: z.number(),
  orders: z.number(),
  available_fcfa: z.number(),
  pending_fcfa: z.number(),
  debt_fcfa: z.number(),
})
export type ShopFigure = z.infer<typeof figure>
const figuresSchema = z.object({
  items: z.array(figure),
  sales_fcfa: z.number(),
  seller_sales_fcfa: z.number(),
  commission_fcfa: z.number(),
  available_fcfa: z.number(),
  pending_fcfa: z.number(),
  debt_fcfa: z.number(),
  debtors: z.number(),
  requested_fcfa: z.number(),
  requested: z.number(),
})
export type ShopFigures = z.infer<typeof figuresSchema>
export const fetchShopFigures = (from: string, to: string) =>
  rpc('admin_shop_figures', { p_from: from, p_to: to }, figuresSchema)

/** « 70 00 00 01 » à partir de +22670000001. */
export const localPhone = (e164: string) => {
  const l = e164.replace(/\D/g, '').replace(/^226(?=\d{8}$)/, '')
  return l.length === 8 ? l.replace(/(\d{2})(?=\d)/g, '$1 ') : e164
}

/** « 2 h 10 », « 45 min » ou « En retard ». */
export function timeLeft(due: string, now = Date.now()): { label: string; tone: 'ok' | 'warn' | 'bad' } {
  const min = Math.floor((new Date(due).getTime() - now) / 60_000)
  if (min < 0) return { label: 'En retard', tone: 'bad' }
  const h = Math.floor(min / 60)
  const m = min % 60
  const label = h === 0 ? `${m} min` : `${h} h${m === 0 ? '' : ` ${String(m).padStart(2, '0')}`}`
  return { label, tone: h < 6 ? 'warn' : 'ok' }
}

export function lineLabel(l: PayoutLine): string {
  if (l.kind === 'settlement') return 'Règlement du vendeur'
  if (l.kind === 'return') return `Retour, ${l.order_number}`
  if (l.kind === 'correction') return `Correction, ${l.order_number}`
  return l.cash && l.amount_fcfa < 0 ? `Commission sur espèces, ${l.order_number}` : (l.order_number ?? 'Vente')
}
