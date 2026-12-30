import { z } from 'zod'
import { type Choice, choiceSchema, type ComboPrice, comboPriceSchema, type Feature, featureSchema, templateSchema, type TypeTemplate } from '../features/catalog/choices'
import { useQuery } from '@tanstack/react-query'
import { useSession } from '../app/session-context'
import { supabase } from '../lib/supabase'
import type { ReturnInfo } from '../returns/api'
import { prepareImage } from '../features/catalog/helpers'
import { rpc, SiteError, siteError } from '../site/api'

/** Accès de « Ma boutique ». Mêmes fonctions que l'application Android ; la base contrôle chaque droit et chaque règle. */

export interface MarketInfo {
  open_enabled: boolean
  badge_enabled: boolean
  pickup_enabled: boolean
  commission_rate: number | null
  payout_min_fcfa: number
  payout_delay_hours: number
  max_photos: number
  brand_proposals: boolean
}
export interface MyShop {
  id: string
  name: string
  description: string | null
  seller_type: 'individual' | 'company'
  city: string
  district: string | null
  logo_path: string | null
  banner_path: string | null
  /** on, réservées aux boutiques vérifiées, ou coupées par BurkiBuy. */
  banner_state: 'on' | 'verified_only' | 'off'
  pickup_enabled: boolean
  return_days: number | null
  return_days_common: number
  return_days_max: number
  status: 'open' | 'suspended'
  verified: boolean
  created_at: string
  suspended_reason: string | null
  whatsapp: string | null
  debt_blocked: boolean
  commission_rate: number | null
  /** Taux propres à des catégories (lot 5) ; vide si la boutique a son taux. */
  category_rates?: { id: string; name: string; rate: number }[]
  /** Paiement à la livraison, réglé par BurkiBuy pour chaque boutique. */
  cod_enabled?: boolean
  slug?: string
  paused_until?: string | null
  pause_message?: string | null
  opening?: Record<string, [string, string] | null> | null
  closed_days?: { date: string; label?: string | null }[]
  badge: { status: 'pending' | 'approved' | 'rejected'; reason: string | null; created_at: string } | null
}
export type ProductState = 'published' | 'draft' | 'archived' | 'withdrawn'
export type ProductFilter = 'all' | ProductState | 'low_stock'
export interface SellerProduct {
  id: string
  slug: string
  name: string
  price_fcfa: number | null
  promo_price_fcfa: number | null
  promo_starts_at: string | null
  promo_ends_at: string | null
  category: string | null
  withdrawn_reason: string | null
  was_published: boolean
  thumb_path: string | null
  state: ProductState
  available: number
  low_stock: boolean
  sold: number
  sizes: number
  colors: number
}
export interface ProductList {
  counts: Record<ProductFilter, number>
  items: SellerProduct[]
}
export type OrderTab = 'to_confirm' | 'to_prepare' | 'to_deliver' | 'done'
export interface SellerOrderRow {
  id: string
  number: string
  status: string
  tab: OrderTab
  fulfillment: 'delivery' | 'pickup'
  handed_by: 'seller' | 'platform'
  /** Montant des articles, sans la livraison. */
  total_fcfa: number
  items_fcfa: number
  actions?: OrderAction[]
  created_at: string
  city: string | null
  customer: string
  paid_fcfa: number
  summary: string | null
  thumbs: string[]
}
export interface OrderList {
  counts: Partial<Record<OrderTab, number>>
  oldest_at: string | null
  alert_hours: number
  items: SellerOrderRow[]
}
export type OrderAction = 'confirm' | 'refuse' | 'ready' | 'depart' | 'deliver' | 'absent'
export interface SellerOrder {
  id: string
  number: string
  status: string
  fulfillment: 'delivery' | 'pickup'
  handed_by: 'seller' | 'platform'
  created_at: string
  confirm_before: string | null
  estimated_at: string | null
  customer: string
  phone: string | null
  address: { city?: string; district?: string | null; sector?: string | null; landmark?: string | null } | null
  note: string | null
  total_fcfa: number
  discount_fcfa: number
  delivery_fee_fcfa: number
  /** Sans la livraison, payée au livreur. */
  due_fcfa?: number
  paid_fcfa: number
  balance_fcfa: number
  proof_pending: boolean
  /** Capture du client pour cette commande seulement (jamais le total d'une commande à plusieurs boutiques). */
  proof_fcfa?: number | null
  received_confirmed_at?: string | null
  cash_confirmed?: boolean
  release_on_confirm?: boolean
  return_days?: number
  handed_at?: string | null
  money: { items_fcfa: number; delivery_fcfa: number; commission_rate: number | null; commission_fcfa: number; earnings_fcfa: number; offered_fcfa?: number; offered_by?: 'platform' | 'shop' }
  actions: OrderAction[]
  cancel_reason: string | null
  steps: Record<string, string>
  items: {
    id: string
    name: string
    quantity: number
    total_fcfa: number
    thumb: string | null
    available: number | null
    lines: { size: string | null; color_name: string | null; quantity: number }[]
  }[]
}
export interface Month {
  from: string
  sales_fcfa: number
  commission_fcfa: number
  earnings_fcfa: number
  /** Livrées, en attente de la confirmation du client ou du délai de retour. */
  awaiting_client?: number
}
export interface Movement {
  id: number
  kind: string
  amount_fcfa: number
  cash_fcfa: number
  commission_fcfa: number
  created_at: string
  order_id: string | null
  order_number: string | null
  payout_number: string | null
  available_at: string | null
  held_by_return: boolean
  awaiting_client?: boolean
  /** Article vendu, ou moyen et état du retrait (lot 4). */
  title?: string | null
  payout_method?: Wallet | null
  payout_status?: Payout['status'] | null
}
export type Wallet = 'orange_money' | 'moov_money'
export const WALLETS: Record<Wallet, string> = { orange_money: 'Orange Money', moov_money: 'Moov Money' }
export interface Payout {
  id: string
  number: string
  amount_fcfa: number
  method: Wallet
  phone: string
  holder: string
  status: 'requested' | 'paid' | 'refused' | 'cancelled'
  requested_at: string
  due_at: string
  decided_at: string | null
  reference: string | null
  reason: string | null
  can_cancel: boolean
}
export interface Money {
  available_fcfa: number
  pending_fcfa: number
  /** Déjà retiré depuis l'ouverture. */
  paid_fcfa?: number
  debt_fcfa: number
  debt_limit_fcfa: number
  debt_warning: boolean
  blocked: boolean
  auto_reopen: boolean
  min_amount_fcfa: number
  delay_hours: number
  return_days: number
  commission_rate: number | null
  identity_needed: boolean
  accounts: { method: Wallet; phone: string; holder: string; is_default?: boolean }[]
  payout: Payout | null
  settlement: { amount_fcfa: number; method: Wallet; status: 'pending' | 'accepted' | 'rejected'; reason: string | null; created_at: string } | null
  debt_reason: { cash_fcfa: number; commission_fcfa: number; other_fcfa: number } | null
  /** Argent disponible dès la confirmation du client (réglage de BurkiBuy). */
  release_on_confirm?: boolean
  month: Month
  courier?: Courier
  movements: Movement[]
}
/** Frais de livraison payés par les clients dans le mois : pour le livreur, hors de l'argent du vendeur (B87). */
export interface Courier {
  fcfa: number
  count: number
}

export const KEY = 'boutique'

/** Ma boutique ; null : pas encore de boutique. */
export function useMyShop() {
  const { session } = useSession()
  const id = session && !session.user.is_anonymous ? session.user.id : undefined
  return useQuery({ queryKey: [KEY, 'shop', id], queryFn: () => rpc<MyShop | null>('my_shop'), enabled: Boolean(id), staleTime: 60_000 })
}
export const useMarketInfo = (enabled = true) =>
  useQuery({ queryKey: [KEY, 'info'], queryFn: () => rpc<MarketInfo>('marketplace_info'), enabled, staleTime: 300_000 })

export const getProducts = (filter: ProductFilter, search: string, sort: string, offset = 0, limit = 50) =>
  rpc<ProductList>('my_shop_products', { p_filter: filter, p_search: search || null, p_sort: sort, p_limit: limit, p_offset: offset })
export const getShopOrders = (filter: OrderTab | 'all', search = '', offset = 0, limit = 50) =>
  rpc<OrderList>('my_shop_orders', { p_filter: filter, p_search: search || null, p_limit: limit, p_offset: offset })
export const getShopOrder = (id: string) => rpc<SellerOrder>('my_shop_order', { p_order_id: id })
export const orderStep = (id: string, action: OrderAction, more: { reason?: string; payment?: 'cash' | 'mobile' } = {}) =>
  rpc<SellerOrder>('my_shop_order_step', { p_order_id: id, p_action: action, p_reason: more.reason ?? null, p_payment: more.payment ?? null })
export type ReturnTab = 'to_answer' | 'open' | 'done'
export interface ReturnList {
  seller_hours: number
  counts: Record<ReturnTab, number>
  items: ReturnInfo[]
}
export const getShopReturns = (filter: ReturnTab | 'all', limit = 200) => rpc<ReturnList>('my_shop_returns', { p_filter: filter, p_limit: limit, p_offset: 0 })
export const getShopReturn = (id: string) => rpc<ReturnInfo>('my_shop_return', { p_id: id })
export const answerReturn = (id: string, accept: boolean, note: string) => rpc<ReturnInfo>('answer_return', { p_id: id, p_accept: accept, p_note: note.trim() })
/** Retours à répondre : même lecture que l'onglet « À répondre ». */
export const useReturnsToAnswer = () =>
  useQuery({ queryKey: [KEY, 'returns', 'to_answer'], queryFn: () => getShopReturns('to_answer'), staleTime: 30_000, refetchInterval: 120_000 })
export const getMoney = () => rpc<Money>('my_shop_money')
export const getMonth = (month: string) => rpc<{ month: Month; courier?: Courier; movements: Movement[] }>('my_shop_month', { p_month: month })
export const getPayouts = () => rpc<Payout[]>('my_shop_payouts')

/** Boutique, compteurs du menu et tuiles : rafraîchis toutes les deux minutes pendant que la page est ouverte. */
export const useOrderCounts = () =>
  useQuery({ queryKey: [KEY, 'orders', 'recent'], queryFn: () => getShopOrders('all', '', 0, 4), staleTime: 30_000, refetchInterval: 120_000 })

// ------------------------------------------------------------------------------------------------ Fichiers

const TYPES = ['image/jpeg', 'image/png', 'image/webp']
/** Réduit l'image puis la dépose dans le dossier de la boutique. Rend son chemin. */
export async function sendImage(bucket: 'catalog-public' | 'shop-documents' | 'shop-payments', folder: string, file: File, max = 1600): Promise<string> {
  if (!TYPES.includes(file.type)) throw new SiteError('Choisissez une image JPEG, PNG ou WebP.')
  let image: { blob: Blob; extension: string }
  try {
    image = await prepareImage(file, max)
  } catch {
    throw new SiteError('Cette image ne s’ouvre pas. Choisissez-en une autre.')
  }
  const path = `${folder}/${crypto.randomUUID()}.${image.extension}`
  const { error } = await supabase.storage.from(bucket).upload(path, image.blob, {
    contentType: image.blob.type,
    ...(bucket === 'catalog-public' ? { cacheControl: '31536000' } : {}),
  })
  if (error) throw new SiteError('Envoi de l’image impossible. Vérifiez votre réseau et réessayez.')
  return path
}
export const removeImages = (bucket: string, paths: string[]) => supabase.storage.from(bucket).remove(paths)

// ------------------------------------------------------------------------------------------------ Fiche article

export interface ProductPhoto {
  id: string
  path: string
}
/** Marque d'un article ; sans [id] : proposée à l'enregistrement. */
export interface BrandChoice {
  id?: string
  name: string
  pending: boolean
}
/** Marques en ligne, et celles que ma boutique a proposées. */
export async function getBrands(): Promise<BrandChoice[]> {
  const { data, error } = await supabase.from('brands').select('id, name, pending').or('status.eq.published,pending.eq.true').order('name').limit(2000)
  if (error) throw siteError(error)
  return data as BrandChoice[]
}
export interface ProductDetail {
  id: string
  slug: string
  name: string
  description: string | null
  category_id: string | null
  brand: BrandChoice | null
  price_fcfa: number | null
  promo_price_fcfa: number | null
  promo_starts_at: string | null
  promo_ends_at: string | null
  status: 'draft' | 'published' | 'archived'
  published_at: string | null
  withdrawn_reason: string | null
  photos: ProductPhoto[]
  colors: { name: string; hex: string | null }[]
  sizes: string[]
  size_prices: Record<string, number>
  stock: { on_hand: number; reserved: number; available: number; reorder_threshold: number }
  /** Choix du client, prix par combinaison et caractéristiques (B72). */
  choices: Choice[]
  prices: ComboPrice[]
  features: Feature[]
}
export async function getMyProduct(id: string): Promise<ProductDetail> {
  const [row, media, options] = await Promise.all([
    supabase
      .from('products')
      .select('id, slug, name, description, category_id, brand:brands(id, name, pending), price_fcfa, promo_price_fcfa, promo_starts_at, promo_ends_at, status, published_at, withdrawn_reason')
      .eq('id', id)
      .maybeSingle(),
    supabase.from('product_media').select('id, path').eq('product_id', id).eq('kind', 'photo').order('position').order('created_at'),
    rpc<Pick<ProductDetail, 'colors' | 'sizes' | 'size_prices' | 'stock' | 'choices' | 'prices' | 'features'>>('product_options', { p_product_id: id }),
  ])
  if (row.error) throw siteError(row.error)
  if (media.error) throw siteError(media.error)
  if (!row.data) throw new SiteError('Article introuvable.')
  return {
    ...(row.data as unknown as Omit<ProductDetail, 'photos' | 'colors' | 'sizes' | 'size_prices' | 'stock' | 'choices' | 'prices' | 'features'>),
    photos: (media.data ?? []) as ProductPhoto[],
    ...options,
    choices: z.array(choiceSchema).parse(options.choices ?? []),
    prices: z.array(comboPriceSchema).parse(options.prices ?? []),
    features: z.array(featureSchema).parse(options.features ?? []),
  }
}

/** Modèle d'un type de produit : choix et caractéristiques proposés (B72). */
export async function getTypeTemplate(categoryId: string): Promise<TypeTemplate> {
  return templateSchema.parse(await rpc('category_template', { p_category_id: categoryId }))
}
export async function addPhoto(productId: string, file: File, position: number): Promise<string> {
  const path = await sendImage('catalog-public', `products/${productId}`, file)
  const { data, error } = await supabase
    .from('product_media')
    .insert({ product_id: productId, kind: 'photo', path, position })
    .select('id')
    .single()
  if (error) {
    await removeImages('catalog-public', [path])
    throw siteError(error)
  }
  return data.id as string
}
export async function deletePhotos(productId: string, ids: string[]): Promise<void> {
  const r = await rpc<{ paths: string[] }>('admin_delete_media', { p_product_id: productId, p_ids: ids })
  if (r.paths.length) await removeImages('catalog-public', r.paths)
}
export const setProductStatus = (id: string, status: 'published' | 'draft' | 'archived') => rpc('save_shop_product', { p_product_id: id, p_changes: { status } })
/** [available] est ce que voit le client : la base compte aussi ce qui est réservé par les commandes en cours. */
export async function setStock(id: string, available: number): Promise<void> {
  const o = await rpc<Pick<ProductDetail, 'stock'>>('product_options', { p_product_id: id })
  if (o.stock.available !== available) await rpc('stock_count', { p_product_id: id, p_counted: available + o.stock.reserved })
}
