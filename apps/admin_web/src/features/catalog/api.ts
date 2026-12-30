import { type Choice, choiceSchema, type ComboPrice, comboPriceSchema, type Feature, featureSchema, templateSchema, type TypeTemplate } from './choices'
import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { type MediaKind, prepareImage, type PublicationStatus } from './helpers'

/**
 * Accès au catalogue (lot 3.1). Les droits sont vérifiés par la base (RLS,
 * permission catalog.manage) : l'interface ne fait que refléter ce que le serveur autorise.
 */
const BUCKET = 'catalog-public'
/** Boutique de BurkiBuy (base, migration des boutiques). */
export const PLATFORM_SHOP_ID = '00000000-0000-4000-8000-000000000001'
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
  /** Image montrée sur le site ; vide : la photo de l'article le plus vendu. */
  image_path: z.string().nullable().optional(),
})
export type Category = z.infer<typeof categorySchema>
export type CategoryInput = Omit<Category, 'id'> & { id?: string }

export async function listCategories(): Promise<Category[]> {
  const { data, error } = await supabase
    .from('categories')
    .select('id, parent_id, slug, name, description, position, status, image_path')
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

/** Image d'une catégorie ou logo d'une marque, réduit avant l'envoi. */
export async function uploadCatalogImage(folder: 'categories' | 'marques', file: File, max = 600): Promise<string> {
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type)) throw new Error('Choisissez une image JPEG, PNG ou WebP.')
  const { blob, extension } = await prepareImage(file, max)
  const path = `${folder}/${crypto.randomUUID()}.${extension}`
  const { error } = await supabase.storage.from(BUCKET).upload(path, blob, { contentType: blob.type || undefined, cacheControl: '31536000' })
  if (error) throw new Error('Envoi de l’image impossible. Vérifiez votre réseau et réessayez.')
  return path
}

// --- Marques ------------------------------------------------------------------
export const brandSchema = z.object({
  id: z.string(),
  slug: z.string(),
  name: z.string(),
  logo_path: z.string().nullable(),
  status,
  /** Proposée par un vendeur, pas encore vérifiée. */
  pending: z.boolean(),
  position: z.number(),
  created_at: z.string(),
  products: z.number(),
  shop: z.string().nullable(),
})
export type Brand = z.infer<typeof brandSchema>
export type BrandInput = Pick<Brand, 'name' | 'slug' | 'logo_path' | 'position' | 'status'> & { id?: string }

export async function listBrands(): Promise<Brand[]> {
  const { data, error } = await supabase.rpc('admin_brands')
  if (error) throw new Error(toFrench(error))
  return z.array(brandSchema).parse(data ?? [])
}
export async function saveBrand({ id, ...row }: BrandInput): Promise<void> {
  const { error } = id ? await supabase.from('brands').update(row).eq('id', id) : await supabase.from('brands').insert(row)
  if (error?.code === '23505') throw new Error('Cette marque existe déjà.')
  fail(error)
}
export async function deleteBrand(id: string): Promise<void> {
  const { error } = await supabase.from('brands').delete().eq('id', id)
  fail(error)
}
export async function decideBrand(
  id: string,
  action: 'accept' | 'refuse' | 'merge',
  more: { name?: string; into?: string; reason?: string } = {},
): Promise<void> {
  const { error } = await supabase.rpc('admin_decide_brand', {
    p_id: id,
    p_action: action,
    p_name: more.name ?? null,
    p_into: more.into ?? null,
    p_reason: more.reason ?? null,
  })
  if (error) throw new Error(toFrench(error))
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
  product_variants: z.array(
    z.object({ size: z.string().nullable(), color_name: z.string().nullable(), archived_at: z.string().nullable() }),
  ),
})
export type ProductRow = z.infer<typeof productRowSchema>

/** Couleurs et tailles d'un article (combinaisons actives) : « 3 couleurs · 5 tailles ». */
export function optionCounts(p: Pick<ProductRow, 'product_variants'>): { colors: number; sizes: number } {
  const active = p.product_variants.filter((v) => !v.archived_at)
  return {
    colors: new Set(active.flatMap((v) => (v.color_name ? [v.color_name.toLowerCase()] : []))).size,
    sizes: new Set(active.flatMap((v) => (v.size ? [v.size.toUpperCase()] : []))).size,
  }
}

export const PRODUCTS_PAGE_SIZE = 25

export async function listProducts(params: {
  search: string
  /** « Sans catégorie » (lot C3) : articles non archivés à qui il manque la catégorie pour être publiés. */
  status: PublicationStatus | 'all' | 'no_category'
  page: number
}): Promise<{ rows: ProductRow[]; total: number }> {
  let query = supabase
    .from('products')
    .select(
      'id, slug, name, status, category_id, updated_at, categories(name), product_media(path, position), product_variants(size, color_name, archived_at)',
      { count: 'exact' },
    )
    .order('position')
    .order('name')
    .order('position', { referencedTable: 'product_media' })
    .limit(1, { referencedTable: 'product_media' })
    // Les articles des vendeurs ne se mêlent pas à ceux de BurkiBuy (V1-B).
    .eq('shop_id', PLATFORM_SHOP_ID)
    .range(params.page * PRODUCTS_PAGE_SIZE, params.page * PRODUCTS_PAGE_SIZE + PRODUCTS_PAGE_SIZE - 1)
  if (params.status === 'no_category') query = query.is('category_id', null).neq('status', 'archived')
  else if (params.status !== 'all') query = query.eq('status', params.status)
  if (params.search) query = query.textSearch('search', params.search, { type: 'websearch', config: 'french' })
  const { data, error, count } = await query
  fail(error)
  return { rows: z.array(productRowSchema).parse(data ?? []), total: count ?? 0 }
}

export const productSchema = z.object({
  id: z.uuid(),
  category_id: z.uuid().nullable(),
  brand_id: z.uuid().nullable().optional(),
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
      'id, category_id, brand_id, slug, name, description, product_kind, position, status, published_at, price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at',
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
  // Une ligne écartée par les droits ne renvoie pas d'erreur : sans ligne en retour, rien n'est enregistré (B96).
  const { data, error } = await supabase.from('products').update(input).eq('id', id).select('id')
  fail(error)
  if (!data?.length) {
    throw new Error('Cet article appartient à une boutique : seul son vendeur peut le modifier. Pour l’ouvrir à l’équipe, activez « L’équipe modifie leurs articles » dans Place de marché.')
  }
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
  const { data, error } = await supabase.from('products').select('id, name, status').eq('shop_id', PLATFORM_SHOP_ID).order('name').limit(1000)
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
    .eq('products.shop_id', PLATFORM_SHOP_ID)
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
/** Tailles proposées (cochées dans la fiche). */
export const AUTO_SIZES = ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'] as const

// --- Couleurs, tailles, prix par taille et stock de l'article (D73) --------------
export const optionsSchema = z.object({
  colors: z.array(z.object({ name: z.string(), hex: z.string().nullable(), photos: z.number().optional() })),
  sizes: z.array(z.string()),
  size_prices: z.record(z.string(), z.number()),
  stock: z.object({ on_hand: z.number(), reserved: z.number(), available: z.number(), reorder_threshold: z.number() }),
  choices: z.array(choiceSchema).default([]),
  prices: z.array(comboPriceSchema).default([]),
  features: z.array(featureSchema).default([]),
})
export type ProductOptions = z.infer<typeof optionsSchema>
export interface ColorInput {
  name: string
  hex: string | null
  /** Ancien nom d'une couleur renommée (ses photos la suivent). */
  from?: string | null
}

export async function getProductOptions(productId: string): Promise<ProductOptions> {
  const { data, error } = await supabase.rpc('product_options', { p_product_id: productId })
  if (error) throw new Error(toFrench(error))
  return optionsSchema.parse(data)
}

export async function setProductOptions(
  productId: string,
  colors: ColorInput[],
  sizes: string[],
  sizePrices: Record<string, number>,
): Promise<ProductOptions> {
  const { data, error } = await supabase.rpc('set_product_options', {
    p_product_id: productId,
    p_colors: colors,
    p_sizes: sizes,
    p_size_prices: sizePrices,
  })
  if (error) throw new Error(toFrench(error))
  return optionsSchema.parse(data)
}

/** Choix du client et prix par combinaison (B72) ; le serveur tient les combinaisons. */
export async function setProductChoices(productId: string, choices: Choice[], prices: ComboPrice[]): Promise<ProductOptions> {
  const { data, error } = await supabase.rpc('set_product_choices', { p_product_id: productId, p_choices: choices, p_prices: prices })
  if (error) throw new Error(toFrench(error))
  return optionsSchema.parse(data)
}

/** Caractéristiques affichées sur la fiche (B72). */
export async function setProductFeatures(productId: string, features: Feature[]): Promise<void> {
  const { error } = await supabase.rpc('set_product_features', { p_product_id: productId, p_features: features })
  if (error) throw new Error(toFrench(error))
}

/** Modèle d'un type de produit : choix et caractéristiques proposés (B72). */
export async function getTypeTemplate(categoryId: string): Promise<TypeTemplate> {
  const { data, error } = await supabase.rpc('category_template', { p_category_id: categoryId })
  if (error) throw new Error(toFrench(error))
  return templateSchema.parse(data)
}

/** Console : enregistre le modèle d'un type de produit. */
export async function saveTypeTemplate(categoryId: string, t: Pick<TypeTemplate, 'choices' | 'features'>): Promise<TypeTemplate> {
  const { data, error } = await supabase.rpc('admin_save_category_template', { p_category_id: categoryId, p_template: t })
  if (error) throw new Error(toFrench(error))
  return templateSchema.parse(data)
}

/** Console : le type reprend le modèle de sa catégorie. */
export async function resetTypeTemplate(categoryId: string): Promise<TypeTemplate> {
  const { data, error } = await supabase.rpc('admin_reset_category_template', { p_category_id: categoryId })
  if (error) throw new Error(toFrench(error))
  return templateSchema.parse(data)
}

/** Nouvel article (brouillon) avec choix, prix par combinaison, caractéristiques et stock de départ, en une transaction. */
export async function createProductFull(
  product: ProductInput,
  choices: { choices: Choice[]; prices: ComboPrice[]; features: Feature[] },
  stock: number,
  threshold: number,
): Promise<string> {
  const { data, error } = await supabase.rpc('create_product_full', {
    p_product: { ...product, ...choices },
    p_stock: stock,
    p_threshold: threshold,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ id: z.string() }).parse(data).id
}

/** Photo rattachée à une couleur (null = toutes couleurs). */
export async function setMediaColor(mediaId: string, color: string | null): Promise<void> {
  const { error } = await supabase.rpc('set_media_color', { p_media_id: mediaId, p_color: color })
  if (error) throw new Error(toFrench(error))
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

/** Suppression de plusieurs photos en une opération serveur, puis effacement de leurs fichiers. */
export async function deleteMediaMany(productId: string, ids: string[]): Promise<number> {
  const { data, error } = await supabase.rpc('admin_delete_media', { p_product_id: productId, p_ids: ids })
  fail(error)
  const r = z.object({ deleted: z.number(), paths: z.array(z.string()) }).parse(data)
  if (r.paths.length) await supabase.storage.from(BUCKET).remove(r.paths)
  return r.deleted
}

/** Nouvel ordre de toutes les photos (glisser-déposer) : la première sert de vignette. */
export async function reorderMedia(productId: string, ids: string[]): Promise<void> {
  const { error } = await supabase.rpc('admin_reorder_media', { p_product_id: productId, p_ids: ids })
  fail(error)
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

// --- Lot C6 : actions groupées -------------------------------------------------------------------
export type BulkAction = 'publish' | 'draft' | 'archive' | 'category' | 'duplicate'

/** Publier, passer en brouillon, archiver, changer de catégorie ou dupliquer plusieurs articles (serveur). */
export async function bulkProducts(
  ids: string[],
  action: BulkAction,
  categoryId: string | null = null,
): Promise<{ done: number; skipped: string[] }> {
  const { data, error } = await supabase.rpc('admin_bulk_products', {
    p_ids: ids,
    p_action: action,
    p_category_id: categoryId,
  })
  fail(error)
  return z.object({ done: z.number(), skipped: z.array(z.string()) }).parse(data)
}
