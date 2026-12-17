import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Lot P2-B (D101) : prix d'achat et marge (C8), fournisseurs et réceptions (C10). Coûts lisibles avec
 * « Statistiques financières » seulement ; fournisseurs avec « Stock ».
 */
export const FINANCE_BUCKET = 'finance-docs'

const costsSchema = z.object({
  product_id: z.string(),
  price_fcfa: z.number().nullable(),
  promo_price_fcfa: z.number().nullable(),
  cost_fcfa: z.number().nullable(),
  updated_at: z.string().nullable(),
  can_edit: z.boolean(),
  on_hand: z.number(),
  sizes: z.array(z.object({ size: z.string(), price_fcfa: z.number().nullable(), cost_fcfa: z.number().nullable() })),
  unknown_sold: z.number(),
  receipts: z.array(
    z.object({
      created_at: z.string(),
      quantity: z.number(),
      unit_cost_fcfa: z.number().nullable(),
      supplier: z.string().nullable(),
    }),
  ),
})
export type ProductCosts = z.infer<typeof costsSchema>

export async function getProductCosts(productId: string): Promise<ProductCosts> {
  const { data, error } = await supabase.rpc('product_costs_get', { p_product_id: productId })
  if (error) throw new Error(toFrench(error))
  return costsSchema.parse(data)
}

export async function saveProductCosts(
  productId: string,
  cost: number | null,
  sizeCosts: Record<string, string>,
): Promise<ProductCosts> {
  const { data, error } = await supabase.rpc('product_costs_save', {
    p_product_id: productId,
    p_cost: cost,
    p_size_costs: sizeCosts,
  })
  if (error) throw new Error(toFrench(error))
  return costsSchema.parse(data)
}

/** Marge d'un prix de vente au prix d'achat : montant et pourcentage arrondi. */
export function margin(price: number | null | undefined, cost: number | null | undefined) {
  if (price == null || cost == null || price <= 0) return null
  return { amount: price - cost, pct: Math.round(((price - cost) / price) * 100) }
}

/** Coût moyen pondéré après une réception (même calcul que le serveur, arrondi au franc). */
export function weightedCost(stockBefore: number, costBefore: number | null, qty: number, unitCost: number): number {
  const before = Math.max(0, stockBefore)
  if (costBefore == null || before === 0) return unitCost
  return Math.round((before * costBefore + qty * unitCost) / (before + qty))
}

const supplierSchema = z.object({
  id: z.string(),
  name: z.string(),
  phone: z.string().nullable(),
  city: z.string().nullable(),
  note: z.string().nullable(),
  active: z.boolean(),
  receipts: z.number(),
  last_at: z.string().nullable(),
  total_fcfa: z.number().nullable(),
})
export type Supplier = z.infer<typeof supplierSchema>
const suppliersSchema = z.object({ can_manage: z.boolean(), can_finance: z.boolean(), items: z.array(supplierSchema) })
export type Suppliers = z.infer<typeof suppliersSchema>

export async function listSuppliers(search = '', includeInactive = false): Promise<Suppliers> {
  const { data, error } = await supabase.rpc('suppliers_list', {
    p_search: search.trim() || null,
    p_include_inactive: includeInactive,
  })
  if (error) throw new Error(toFrench(error))
  return suppliersSchema.parse(data)
}

export interface SupplierInput {
  id?: string | null
  name: string
  phone?: string | null
  city?: string | null
  note?: string | null
  active?: boolean
}
export async function saveSupplier(s: SupplierInput): Promise<string> {
  const { data, error } = await supabase.rpc('supplier_save', {
    p_id: s.id ?? null,
    p_name: s.name,
    p_phone: s.phone || null,
    p_city: s.city || null,
    p_note: s.note || null,
    p_active: s.active ?? true,
  })
  if (error) throw new Error(toFrench(error))
  return z.string().parse(data)
}

const purchaseSchema = z.object({
  id: z.string(),
  created_at: z.string(),
  product_id: z.string(),
  product_name: z.string(),
  thumb: z.string().nullable(),
  supplier_id: z.string().nullable(),
  supplier_name: z.string().nullable(),
  quantity: z.number(),
  invoice_ref: z.string().nullable(),
  invoice_path: z.string().nullable(),
  unit_cost_fcfa: z.number().nullable(),
  total_fcfa: z.number().nullable(),
  cost_after: z.number().nullable(),
})
export type Purchase = z.infer<typeof purchaseSchema>
const purchasesSchema = z.object({
  can_finance: z.boolean(),
  pieces: z.number(),
  total_fcfa: z.number().nullable(),
  avg_cost_fcfa: z.number().nullable(),
  items: z.array(purchaseSchema),
})
export type Purchases = z.infer<typeof purchasesSchema>

export async function listPurchases(f: {
  supplierId?: string | null
  productId?: string | null
  from?: string | null
  to?: string | null
}): Promise<Purchases> {
  const { data, error } = await supabase.rpc('purchases_list', {
    p_supplier_id: f.supplierId ?? null,
    p_product_id: f.productId ?? null,
    p_from: f.from ?? null,
    p_to: f.to ?? null,
    p_limit: 500,
  })
  if (error) throw new Error(toFrench(error))
  return purchasesSchema.parse(data)
}

export interface ReceiveInput {
  productId: string
  quantity: number
  note?: string
  supplierId?: string | null
  unitCost?: number | null
  invoiceRef?: string
  invoicePath?: string | null
}
export async function receiveStock(r: ReceiveInput): Promise<void> {
  const { error } = await supabase.rpc('stock_receive', {
    p_product_id: r.productId,
    p_quantity: r.quantity,
    p_note: r.note || null,
    p_supplier_id: r.supplierId ?? null,
    p_unit_cost: r.unitCost ?? null,
    p_invoice_ref: r.invoiceRef || null,
    p_invoice_path: r.invoicePath ?? null,
  })
  if (error) throw new Error(toFrench(error))
}

/** Dépose une photo (facture ou justificatif) dans le dossier privé ; renvoie son chemin. */
export async function uploadFinanceDoc(folder: 'invoices' | 'expenses', file: File): Promise<string> {
  if (!/^image\/(jpeg|png|webp)$/.test(file.type)) throw new Error('Choisissez une photo JPEG, PNG ou WebP.')
  if (file.size > 5 * 1024 * 1024) throw new Error('Photo trop lourde (5 Mo au plus).')
  const ext = file.type === 'image/png' ? 'png' : file.type === 'image/webp' ? 'webp' : 'jpg'
  const path = `${folder}/${crypto.randomUUID()}.${ext}`
  const { error } = await supabase.storage.from(FINANCE_BUCKET).upload(path, file, { contentType: file.type })
  if (error) throw new Error('Envoi de la photo impossible. Réessayez.')
  return path
}

/** Lien temporaire (5 minutes) vers une facture ou un justificatif. */
export async function financeDocUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from(FINANCE_BUCKET).createSignedUrl(path, 300)
  if (error || !data) throw new Error('Photo introuvable.')
  return data.signedUrl
}
