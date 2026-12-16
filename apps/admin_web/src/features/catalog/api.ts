import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import type { MediaKind, PublicationStatus, VariantDraft } from './helpers'

/**
 * Accès au catalogue (lot 3.1). Les droits sont vérifiés par la base (RLS,
 * permission catalog.manage) : l'interface ne fait que refléter ce que le serveur autorise.
 */
const BUCKET = 'catalog-public'
const status = z.enum(['draft', 'published', 'archived'])

function fail(error: { code?: string; message: string } | null): asserts error is null {
  if (error) throw new Error(toFrench(error))
}

export function publicUrl(path: string): string {
  return supabase.storage.from(BUCKET).getPublicUrl(path).data.publicUrl
}

// --- Catégories ---------------------------------------------------------------
export const categorySchema = z.object({
  id: z.uuid(),
  parent_id: z.uuid().nullable(),
  slug: z.string(),
  name: z.string(),
  description: z.string().nullable(),
  position: z.number(),
  status,
})
export type Category = z.infer<typeof categorySchema>
export type CategoryInput = Omit<Category, 'id'> & { id?: string }

export async function listCategories(): Promise<Category[]> {
  const { data, error } = await supabase
    .from('categories')
    .select('id, parent_id, slug, name, description, position, status')
    .order('position')
    .order('name')
  fail(error)
  return z.array(categorySchema).parse(data ?? [])
}

export async function saveCategory(input: CategoryInput): Promise<void> {
  const { id, ...row } = input
  const { error } = id
    ? await supabase.from('categories').update(row).eq('id', id)
    : await supabase.from('categories').insert(row)
  fail(error)
}

export async function deleteCategory(id: string): Promise<void> {
  const { error } = await supabase.from('categories').delete().eq('id', id)
  fail(error)
}

// --- Produits -----------------------------------------------------------------
const productRowSchema = z.object({
  id: z.uuid(),
  slug: z.string(),
  name: z.string(),
  status,
  category_id: z.uuid().nullable(),
  updated_at: z.string(),
  categories: z.object({ name: z.string() }).nullable(),
  product_media: z.array(z.object({ path: z.string(), position: z.number() })),
  product_variants: z.array(z.object({ count: z.number() })),
})
export type ProductRow = z.infer<typeof productRowSchema>

export const PRODUCTS_PAGE_SIZE = 25

export async function listProducts(params: {
  search: string
  status: PublicationStatus | 'all'
  page: number
}): Promise<{ rows: ProductRow[]; total: number }> {
  let query = supabase
    .from('products')
    .select(
      'id, slug, name, status, category_id, updated_at, categories(name), product_media(path, position), product_variants(count)',
      { count: 'exact' },
    )
    .order('position')
    .order('name')
    .order('position', { referencedTable: 'product_media' })
    .limit(1, { referencedTable: 'product_media' })
    .range(params.page * PRODUCTS_PAGE_SIZE, params.page * PRODUCTS_PAGE_SIZE + PRODUCTS_PAGE_SIZE - 1)
  if (params.status !== 'all') query = query.eq('status', params.status)
  if (params.search) query = query.textSearch('search', params.search, { type: 'websearch', config: 'french' })
  const { data, error, count } = await query
  fail(error)
  return { rows: z.array(productRowSchema).parse(data ?? []), total: count ?? 0 }
}

export const productSchema = z.object({
  id: z.uuid(),
  category_id: z.uuid().nullable(),
  slug: z.string(),
  name: z.string(),
  description: z.string().nullable(),
  product_kind: z.string().nullable(),
  position: z.number(),
  status,
  published_at: z.string().nullable(),
  // Lot 7.1 (D20) : prix de vente et promotion ; sans prix, l'article n'est pas en vente.
  price_fcfa: z.number().nullable(),
  promo_price_fcfa: z.number().nullable(),
  promo_starts_at: z.string().nullable(),
  promo_ends_at: z.string().nullable(),
})
export type Product = z.infer<typeof productSchema>
export type ProductInput = Omit<Product, 'id' | 'published_at'>

export async function getProduct(id: string): Promise<Product> {
  const { data, error } = await supabase
    .from('products')
    .select(
      'id, category_id, slug, name, description, product_kind, position, status, published_at, price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at',
    )
    .eq('id', id)
    .single()
  fail(error)
  return productSchema.parse(data)
}

export async function createProduct(input: ProductInput): Promise<string> {
  const { data, error } = await supabase.from('products').insert(input).select('id').single()
  fail(error)
  return z.object({ id: z.uuid() }).parse(data).id
}

export async function updateProduct(id: string, input: Partial<ProductInput>): Promise<void> {
  const { error } = await supabase.from('products').update(input).eq('id', id)
  fail(error)
}

export async function setProductStatus(id: string, next: PublicationStatus): Promise<void> {
  await updateProduct(id, { status: next })
}

/** Seuls les brouillons se suppriment (règle de la base) ; renvoie false si rien n'a été supprimé. */
export async function deleteDraftProduct(id: string): Promise<boolean> {
  const { data, error } = await supabase.from('products').delete().eq('id', id).select('id')
  fail(error)
  return (data ?? []).length > 0
}

/** Liste légère de tous les produits (sélecteurs), sans pagination. */
export async function listProductOptions(): Promise<{ id: string; name: string; status: PublicationStatus }[]> {
  const { data, error } = await supabase.from('products').select('id, name, status').order('name').limit(1000)
  fail(error)
  return z.array(z.object({ id: z.uuid(), name: z.string(), status })).parse(data ?? [])
}

// --- Variantes ----------------------------------------------------------------
export const variantSchema = z.object({
  id: z.uuid(),
  product_id: z.uuid(),
  sku: z.string(),
  size: z.string().nullable(),
  color_name: z.string().nullable(),
  color_hex: z.string().nullable(),
  material: z.string().nullable(),
  availability: z.enum(['available', 'unavailable']),
  position: z.number(),
  archived_at: z.string().nullable(),
  price_fcfa: z.number().nullable(),
  promo_price_fcfa: z.number().nullable(),
})
export type Variant = z.infer<typeof variantSchema>
export type VariantInput = Omit<Variant, 'id' | 'archived_at'> & { id?: string }

const VARIANT_COLUMNS =
  'id, product_id, sku, size, color_name, color_hex, material, availability, position, archived_at, price_fcfa, promo_price_fcfa'

export async function listVariants(productId: string): Promise<Variant[]> {
  const { data, error } = await supabase
    .from('product_variants')
    .select(VARIANT_COLUMNS)
    .eq('product_id', productId)
    .is('archived_at', null)
    .order('position')
    .order('size')
  fail(error)
  return z.array(variantSchema).parse(data ?? [])
}

const variantWithProductSchema = variantSchema.extend({
  products: z.object({ name: z.string(), status }),
})
export type VariantWithProduct = z.infer<typeof variantWithProductSchema>

export async function listAllVariants(search: string): Promise<VariantWithProduct[]> {
  let query = supabase
    .from('product_variants')
    .select(`${VARIANT_COLUMNS}, products!inner(name, status)`)
    .is('archived_at', null)
    .order('sku')
    .limit(200)
  if (search) query = query.ilike('sku', `%${search.toUpperCase()}%`)
  const { data, error } = await query
  fail(error)
  return z.array(variantWithProductSchema).parse(data ?? [])
}

export async function saveVariant(input: VariantInput): Promise<void> {
  const { id, ...row } = input
  const { error } = id
    ? await supabase.from('product_variants').update(row).eq('id', id)
    : await supabase.from('product_variants').insert(row)
  fail(error)
}

export async function setVariantAvailability(id: string, availability: Variant['availability']): Promise<void> {
  const { error } = await supabase.from('product_variants').update({ availability }).eq('id', id)
  fail(error)
}

/** Une variante s'archive (les commandes futures y feront référence) au lieu d'être supprimée. */
/** Tailles proposées pour la création automatique des variantes. */
export const AUTO_SIZES = ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'] as const

/** Crée en une fois les variantes de taille ; renvoie le nombre ajouté (tailles existantes ignorées). */
export async function createSizeVariants(
  productId: string,
  sizes: readonly string[],
  colorName?: string,
): Promise<number> {
  const { data, error } = await supabase.rpc('create_size_variants', {
    p_product_id: productId,
    p_sizes: sizes,
    p_color_name: colorName || null,
  })
  if (error) throw new Error(toFrench(error))
  return z.number().parse(data)
}

/** Nouvel article (brouillon) avec ses tailles, couleurs et stock initial, en une transaction (D72). */
export async function createProductWithVariants(
  product: ProductInput,
  variants: VariantDraft[],
): Promise<{ id: string; added: number; units: number }> {
  const { data, error } = await supabase.rpc('create_product_with_variants', {
    p_product: product,
    p_variants: variants,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ id: z.string(), added: z.number(), units: z.number() }).parse(data)
}

/** Article existant : ajoute des tailles × couleurs (combinaisons déjà présentes ignorées) et leur stock. */
export async function addVariants(
  productId: string,
  variants: VariantDraft[],
): Promise<{ added: number; skipped: number; units: number }> {
  const { data, error } = await supabase.rpc('add_variants', { p_product_id: productId, p_variants: variants })
  if (error) throw new Error(toFrench(error))
  return z.object({ added: z.number(), skipped: z.number(), units: z.number() }).parse(data)
}

export async function archiveVariant(id: string): Promise<void> {
  const { error } = await supabase
    .from('product_variants')
    .update({ archived_at: new Date().toISOString() })
    .eq('id', id)
  fail(error)
}

// --- Médias -------------------------------------------------------------------
export const mediaSchema = z.object({
  id: z.uuid(),
  product_id: z.uuid(),
  variant_id: z.uuid().nullable(),
  kind: z.enum(['photo', 'face_front', 'face_back', 'face_left', 'face_right', 'model_3d']),
  path: z.string(),
  alt_text: z.string().nullable(),
  position: z.number(),
})
export type Media = z.infer<typeof mediaSchema>

export async function listMedia(productId: string): Promise<Media[]> {
  const { data, error } = await supabase
    .from('product_media')
    .select('id, product_id, variant_id, kind, path, alt_text, position')
    .eq('product_id', productId)
    .order('position')
  fail(error)
  return z.array(mediaSchema).parse(data ?? [])
}

export async function uploadMedia(params: {
  productId: string
  blob: Blob
  extension: string
  kind: MediaKind
  variantId: string | null
  altText: string | null
  position: number
}): Promise<void> {
  const path = `products/${params.productId}/${crypto.randomUUID()}.${params.extension}`
  const upload = await supabase.storage.from(BUCKET).upload(path, params.blob, {
    contentType: params.blob.type || undefined,
    cacheControl: '31536000',
    upsert: false,
  })
  if (upload.error) throw new Error('Envoi du fichier impossible (10 Mo maximum ; JPEG, PNG, WebP ou GLB).')
  const { error } = await supabase.from('product_media').insert({
    product_id: params.productId,
    variant_id: params.variantId,
    kind: params.kind,
    path,
    alt_text: params.altText,
    position: params.position,
  })
  if (error) {
    await supabase.storage.from(BUCKET).remove([path])
    fail(error)
  }
}

export async function updateMedia(
  id: string,
  patch: Partial<Pick<Media, 'kind' | 'variant_id' | 'alt_text' | 'position'>>,
) {
  const { error } = await supabase.from('product_media').update(patch).eq('id', id)
  fail(error)
}

export async function deleteMedia(media: Media): Promise<void> {
  const { error } = await supabase.from('product_media').delete().eq('id', media.id)
  fail(error)
  await supabase.storage.from(BUCKET).remove([media.path])
}

/** Montant en FCFA saisi (espaces ignorés) ; null si vide, NaN si invalide. */
export function parseFcfa(input: string): number | null {
  const digits = input.replace(/[\s\u202f.,]/g, '')
  if (!digits) return null
  return /^\d{1,9}$/.test(digits) ? Number(digits) : Number.NaN
}

/** Date du jour (AAAA-MM-JJ, heure locale) ↔ instant : début à 0 h ; fin le lendemain à 0 h (jour inclus). */
export function dayToInstant(day: string, end: boolean): string | null {
  if (!day) return null
  const d = new Date(`${day}T00:00:00`)
  if (end) d.setDate(d.getDate() + 1)
  return d.toISOString()
}
export function instantToDay(iso: string | null, end: boolean): string {
  if (!iso) return ''
  const d = new Date(iso)
  if (end) d.setDate(d.getDate() - 1)
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}
