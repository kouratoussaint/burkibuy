import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Lot C3 : promotions groupées (prix promotionnel écrit sur les articles) et codes promo appliqués à la commande. */
export type DiscountKind = 'percent' | 'amount'

const promotionSchema = z.object({
  id: z.string(),
  name: z.string(),
  kind: z.enum(['percent', 'amount']),
  value: z.number(),
  starts_at: z.string().nullable(),
  ends_at: z.string().nullable(),
  ended_at: z.string().nullable(),
  created_at: z.string(),
  category: z.string().nullable(),
  products: z.array(z.string()),
  state: z.enum(['active', 'scheduled', 'ended']),
})
export type Promotion = z.infer<typeof promotionSchema>

const codeSchema = z.object({
  id: z.string(),
  code: z.string(),
  kind: z.enum(['percent', 'amount']),
  value: z.number(),
  min_order_fcfa: z.number(),
  max_uses: z.number().nullable(),
  once_per_customer: z.boolean(),
  starts_at: z.string().nullable(),
  ends_at: z.string().nullable(),
  active: z.boolean(),
  uses: z.number(),
  discount_total_fcfa: z.number(),
})
export type PromoCode = z.infer<typeof codeSchema>

export interface PromotionDraft {
  name: string
  kind: DiscountKind
  value: number
  scope: 'products' | 'category'
  productIds: string[]
  categoryId: string
  /** Vente de saison choisie ; vide : aucune. */
  seasonId: string
  startsAt: string
  endsAt: string
}

export interface CodeDraft {
  id?: string
  code: string
  kind: DiscountKind
  value: number
  minOrder: number
  maxUses: number
  oncePerCustomer: boolean
  startsAt: string
  endsAt: string
  active: boolean
}

export const NEW_PROMOTION: PromotionDraft = {
  name: '',
  kind: 'percent',
  value: 10,
  scope: 'products',
  productIds: [],
  categoryId: '',
  seasonId: '',
  startsAt: '',
  endsAt: '',
}
export const NEW_CODE: CodeDraft = {
  code: '',
  kind: 'percent',
  value: 10,
  minOrder: 0,
  maxUses: 0,
  oncePerCustomer: true,
  startsAt: '',
  endsAt: '',
  active: true,
}

/** Date du champ `datetime-local` → ISO (heure locale du navigateur), ou null si vide. */
const iso = (v: string) => (v ? new Date(v).toISOString() : null)

export const discountLabel = (kind: DiscountKind, value: number) =>
  kind === 'percent' ? `−${value} %` : `−${value.toLocaleString('fr-FR')} FCFA`

export function promotionProblem(d: PromotionDraft): string | null {
  if (d.name.trim().length < 2) return 'Donnez un nom à la promotion.'
  if (d.value <= 0 || (d.kind === 'percent' && d.value > 90))
    return 'Réduction : pourcentage de 1 à 90, ou montant positif.'
  if (d.scope === 'products' && d.productIds.length === 0) return 'Choisissez au moins un article.'
  if (d.scope === 'category' && !d.categoryId) return 'Choisissez une catégorie.'
  if (d.startsAt && d.endsAt && d.endsAt <= d.startsAt) return 'La fin de la promotion doit suivre son début.'
  return null
}

export function codeProblem(d: CodeDraft): string | null {
  if (!/^[A-Z0-9_-]{3,20}$/.test(d.code.trim().toUpperCase()))
    return 'Code : 3 à 20 lettres, chiffres, tirets (ex. TABASKI25).'
  if (d.value <= 0 || (d.kind === 'percent' && d.value > 90))
    return 'Réduction : pourcentage de 1 à 90, ou montant positif.'
  if (d.startsAt && d.endsAt && d.endsAt <= d.startsAt) return 'La fin du code doit suivre son début.'
  return null
}

export async function listPromotions(): Promise<Promotion[]> {
  const { data, error } = await supabase.rpc('admin_list_promotions')
  if (error) throw new Error(toFrench(error))
  return z.array(promotionSchema).parse(data ?? [])
}

export async function createPromotion(d: PromotionDraft): Promise<{ products: number; skipped: number }> {
  const { data, error } = await supabase.rpc('admin_create_promotion', {
    p_name: d.name.trim(),
    p_kind: d.kind,
    p_value: d.value,
    p_product_ids: d.scope === 'products' ? d.productIds : null,
    p_category_id: d.scope === 'category' ? d.categoryId : null,
    p_starts_at: iso(d.startsAt),
    p_ends_at: iso(d.endsAt),
  })
  if (error) throw new Error(toFrench(error))
  const r = z.object({ id: z.string().optional(), products: z.number(), skipped: z.number() }).parse(data)
  if (d.seasonId && r.id) {
    const joined = await supabase.rpc('join_season', { p_promotion: r.id, p_season: d.seasonId })
    if (joined.error) throw new Error(toFrench(joined.error))
  }
  return r
}

export async function endPromotion(id: string): Promise<void> {
  const { error } = await supabase.rpc('admin_end_promotion', { p_id: id })
  if (error) throw new Error(toFrench(error))
}

export async function listCodes(): Promise<PromoCode[]> {
  const { data, error } = await supabase.rpc('admin_list_promo_codes')
  if (error) throw new Error(toFrench(error))
  return z.array(codeSchema.passthrough()).parse(data ?? [])
}

export async function saveCode(d: CodeDraft): Promise<void> {
  const { error } = await supabase.rpc('admin_save_promo_code', {
    p_code: {
      id: d.id ?? null,
      code: d.code.trim().toUpperCase(),
      kind: d.kind,
      value: d.value,
      min_order_fcfa: d.minOrder,
      max_uses: d.maxUses || null,
      once_per_customer: d.oncePerCustomer,
      starts_at: iso(d.startsAt),
      ends_at: iso(d.endsAt),
      active: d.active,
    },
  })
  if (error) throw new Error(toFrench(error))
}

/** ISO → valeur d'un champ `datetime-local` (heure locale). */
export function toLocalInput(v: string | null): string {
  if (!v) return ''
  const d = new Date(v)
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`
}

export const codeToDraft = (c: PromoCode): CodeDraft => ({
  id: c.id,
  code: c.code,
  kind: c.kind,
  value: c.value,
  minOrder: c.min_order_fcfa,
  maxUses: c.max_uses ?? 0,
  oncePerCustomer: c.once_per_customer,
  startsAt: toLocalInput(c.starts_at),
  endsAt: toLocalInput(c.ends_at),
  active: c.active,
})
