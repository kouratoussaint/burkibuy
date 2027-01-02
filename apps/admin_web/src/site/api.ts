import type { Choice, Feature, VariantOption } from '../features/catalog/choices'
import { supabase } from '../lib/supabase'
import { type Place, uploadVoice } from '../ui/place/place'

/** Accès du site des clients : pages prêtes à afficher (fonctions `site_*`), panier, commandes, compte. */

export interface Card {
  id: string
  slug: string
  name: string
  brand: string | null
  thumb: string | null
  shop_id: string
  shop: string
  shop_city: string
  verified: boolean
  price: number
  regular: number
  on_promo: boolean
  varies: boolean
  ends_at: string | null
  sold_percent: number | null
  rating: number | null
  reviews: number
  sold: number | null
  in_stock: boolean
  variant_id: string | null
  today: boolean
  lead_hours: number
}

export interface Category {
  id: string
  parent_id: string | null
  slug: string
  name: string
  image_path: string | null
  description: string | null
  count: number
}
export interface Brand {
  slug: string
  name: string
  logo_path: string | null
  count: number
  categories: string[]
}
export interface Menu {
  categories: Category[]
  brands: Brand[]
  settings: Record<string, unknown>
  loyalty: boolean
  delivery_from: number | null
}
export interface ShopCardData {
  id: string
  name: string
  city: string
  district: string | null
  logo_path: string | null
  verified: boolean
  products: number
  rating: number | null
  reviews: number
  sold: number
  promo: boolean
  pickup: boolean
  categories: string[]
  created_at: string
  thumbs: string[]
  /** Adresse courte, et pause en cours (lot 4). */
  slug?: string | null
  paused_until?: string | null
}
export interface ShopReview {
  id: string
  rating: number
  comment: string | null
  created_at: string
  reply: string | null
  reply_by: string | null
  author: string
  initials: string | null
  avatar: string | null
  product: string
  slug: string
}
export interface ShopPageData extends ShopCardData {
  description: string | null
  is_platform: boolean
  return_days: number
  /** Bannière, si les réglages l'affichent. */
  banner: string | null
  /** Bannière faite d'un modèle : passe avant l'image. */
  banner_view?: Record<string, unknown> | null
  pause_message?: string | null
  opening?: Record<string, [string, string] | null> | null
  closed_days?: { date: string; label?: string | null }[]
  /** Demande déjà faite : « Me prévenir à la réouverture ». */
  alerted?: boolean
  /** Catégories principales, dans l'ordre du catalogue. */
  groups: { id: string; slug: string; name: string; count: number }[]
  /** Types qui ont un article ; [parent] : adresse de la catégorie principale. */
  rayons: { id: string; slug: string; name: string; count: number; parent: string }[]
  avis: ShopReview[]
}
export interface HomeBanner {
  id: string
  title: string
  subtitle: string | null
  image_path: string | null
  background: string
  link_kind: 'none' | 'promo' | 'newest' | 'category' | 'product' | 'shop' | 'shops'
  link_value: string | null
  design?: Record<string, unknown> | null
}
export interface HomeData {
  banners: HomeBanner[]
  flash: Card[]
  best: Card[]
  new: Card[]
  reco: Card[]
  blocks: { slug: string; name: string; items: Card[] }[]
  shops: ShopCardData[]
  trending: string[]
  total: number
}
export interface CategoryRef {
  id: string
  slug: string
  name: string
}
export interface Facets {
  categories: (CategoryRef & { count: number })[]
  brands: { slug: string; name: string; count: number }[]
  colors: { name: string; hex: string; count: number }[]
  price: { min: number | null; max: number | null }
  rating4: number
  rating3: number
  quick: number
  pickup: number
  verified: number
  promo: number
  stock: number
}
export interface SearchResult {
  total: number
  page: number
  size: number
  items: Card[]
  category: (CategoryRef & { description: string | null; path: CategoryRef[] }) | null
  facets: Facets
}
export interface Variant {
  id: string
  size: string | null
  color: string | null
  hex: string | null
  material: string | null
  available: boolean
  regular: number
  price: number
  /** Combinaison des choix (B72) et son libellé « 512 Go · 12 Go · Noir ». */
  options?: VariantOption[]
  label?: string | null
}
export interface ProductData extends Card {
  /** Choix du client et caractéristiques (B72). */
  choices?: Choice[]
  features?: Feature[]
  description: string | null
  brand_slug: string | null
  available: number
  published_at: string | null
  path: CategoryRef[]
  variants: Variant[]
  media: { path: string; alt: string | null; color: string | null }[]
  size_guide: { title: string; columns: string[]; rows: string[][]; note: string | null } | null
  seller: ShopCardData & { is_platform: boolean; cod?: boolean }
  return_days: number
  pickup: boolean
  delivery_fee: number | null
  same_shop: Card[]
  similar: Card[]
}
export interface Reviews {
  average: number | null
  count: number
  distribution: Record<string, number>
  items: { id: string; rating: number; comment: string | null; created_at: string; author: string; initials: string | null; avatar: string | null; variant: string | null; reply: string | null; reply_by: string | null; photos: { id: string; path: string }[] }[]
}

export interface CartLine {
  variant_id: string
  quantity: number
  size: string | null
  color_name: string | null
}
export interface CartShop {
  id: string
  name: string
  city: string
  district: string | null
  logo_path: string | null
  verified: boolean
  is_platform: boolean
  pickup: boolean
  /** Paiement à la livraison accepté (réglé par BurkiBuy, 29/12/2026) ; sinon payé à la commande. */
  cod?: boolean
}
export interface CartItem {
  id: string
  product_id: string
  title: string
  lines: CartLine[]
  quote: { total_fcfa: number } | null
  error: string | null
  shop: CartShop
}
export interface Cart {
  items: CartItem[]
  total_fcfa: number
  complete: boolean
  /** Commande minimum et livraison offerte (lot 5). */
  rules?: { min_shop: number; free_min: number | null; free_cities: string[] }
}
export interface Address {
  id: string
  label: string | null
  city: string
  district: string | null
  sector: string | null
  landmark: string | null
  phone: string | null
  is_default: boolean
  lat?: number | null
  lng?: number | null
  voice_path?: string | null
  voice_seconds?: number | null
}
export interface Profile {
  id: string
  first_name: string | null
  last_name: string | null
  whatsapp_e164: string | null
  gender?: 'female' | 'male' | null
}
export interface OrderSummary {
  id: string
  number: string
  group_number: string
  group_id: string
  part: number
  parts: number
  status: string
  fulfillment: 'delivery' | 'pickup'
  total_fcfa: number
  /** Sans la livraison, payée au livreur (B87). */
  due_fcfa?: number
  paid_fcfa: number
  created_at: string
  shop_name: string | null
  articles: number
  thumbs: string[]
  reviewed: boolean
  proof_pending: boolean
}
export interface OrderItem {
  id: string
  title: string
  product_id: string | null
  quantity: number
  total_fcfa: number
  lines: { size: string | null; color_name: string | null; quantity: number }[]
  can_review: boolean
  review: { id: string; rating: number; comment: string | null; anonymous?: boolean } | null
}
export interface OrderPart {
  id: string
  number: string
  status: string
  part: number
  fulfillment: 'delivery' | 'pickup'
  shop: Omit<CartShop, 'pickup'>
  items: OrderItem[]
  thumbs: Record<string, string>
  events: { to_status: string; comment: string | null; created_at: string }[]
  address: { label?: string; city: string; district?: string | null; landmark?: string | null; lat?: number | null; lng?: number | null; voice?: string | null; voice_seconds?: number | null } | null
  contact_phone: string | null
  courier: { first_name: string | null; phone: string | null } | null
  can_cancel: boolean
  pickup_place: string | null
  estimated_delivery_at: string | null
  items_total_fcfa: number
  delivery_fee_fcfa: number
  discount_fcfa: number
  total_fcfa: number
  /** À payer à la boutique ou à BurkiBuy : le total sans la livraison (B87). */
  due_fcfa?: number
  /** La livraison se paie en espèces au livreur. */
  delivery_apart?: boolean
  /** Livraison offerte : frais du livreur, payés par BurkiBuy ou par la boutique. */
  delivery_offered_fcfa?: number
  delivery_offered_by?: 'platform' | 'shop' | null
  paid_fcfa: number
  balance_fcfa: number | null
  step_messages: { to_status: string; message: string }[]
  /** Payée à la commande, pas encore payée : la boutique ne l'a pas encore reçue. */
  awaiting_payment?: boolean
  /** Capture en vérification pour cette partie (son montant seulement). */
  part_proof_fcfa?: number | null
  can_confirm_receipt?: boolean
  /** Espèces remises au vendeur, à confirmer par le client. */
  cash_to_confirm_fcfa?: number
  received_confirmed_at?: string | null
}
export interface OrderGroup {
  number: string
  created_at: string
  total_fcfa: number
  paid_fcfa: number
  balance_fcfa: number
  /** Livraisons à payer en espèces aux livreurs, hors du reste à payer. */
  delivery_fcfa?: number
  proof_pending: boolean
  parts: OrderPart[]
}
export interface Loyalty {
  enabled: boolean
  balance: number
  config: { mode: string; point_value: number; min_points: number }
  pending: { number: string; points: number }[]
  history: { label: string | null; points: number; created_at: string }[]
}

/** Message affichable ; les règles métier de la base arrivent déjà en français. */
export class SiteError extends Error {
  readonly code: string | undefined
  constructor(message: string, code?: string) {
    super(message)
    this.code = code
  }
}
export function siteError(e: { code?: string; message?: string } | null): SiteError {
  const code = e?.code
  if (e instanceof SiteError) return e
  if (code && ['22023', 'P0002', '55000', '40001'].includes(code) && e?.message) return new SiteError(e.message, code)
  if (code === '42501') {
    return new SiteError(e?.message && /^(Votre compte|Connectez|Créez)/.test(e.message) ? e.message : 'Connectez-vous pour continuer.', code)
  }
  if (code === '23514') return new SiteError('Une information saisie n’est pas au bon format.', code)
  return new SiteError('Connexion impossible. Vérifiez votre réseau et réessayez.', code)
}

export async function rpc<T>(name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(name, args)
  if (error) throw siteError(error)
  return data as T
}

export const imageUrl = (path: string) => supabase.storage.from('catalog-public').getPublicUrl(path).data.publicUrl

export const getMenu = () => rpc<Menu>('site_menu')
export const getHome = (city: string) => rpc<HomeData>('site_home', { p_city: city })
/** « Recommandé pour vous » selon les goûts ; vide quand la fonction est coupée dans la console. */
export const getFeed = (city: string, seen: string[]) => rpc<Card[]>('site_feed', { p_city: city, p_seen: seen, p_limit: 12 })
/** Article ou catégorie ouverts : compte pour les goûts d'un compte connecté. Une erreur est sans conséquence. */
export const logInterest = (p: { product?: string; category?: string }) =>
  void supabase.rpc('log_interest', { p_product: p.product ?? null, p_category: p.category ?? null }).then(() => undefined)
export interface Tastes {
  open: boolean
  on: boolean
  names: string[]
}
export const getTastes = () => rpc<Tastes>('my_tastes')
export const getProduct = (slug: string, city: string) => rpc<ProductData>('site_product', { p_slug: slug, p_city: city })
export const getCards = (ids: string[], city: string) =>
  ids.length ? rpc<Card[]>('site_products', { p_ids: ids, p_city: city }) : Promise.resolve([])
export const search = (p: Record<string, unknown>) => rpc<SearchResult>('site_search', { p })
export const getReviews = (id: string, limit = 5) => rpc<Reviews | null>('product_reviews_list', { p_product_id: id, p_limit: limit })
export const logSearch = (term: string) => void supabase.rpc('log_search', { p_term: term }).then(() => undefined)

// ------------------------------------------------------------------------------------------------ Panier

/** Visiteur : la session invitée naît au premier ajout, comme dans l'application. Aucun compte n'est créé. */
export async function ensureSession(): Promise<void> {
  const { data } = await supabase.auth.getSession()
  if (data.session) return
  const { error } = await supabase.auth.signInAnonymously()
  if (error) throw new SiteError('Connexion impossible. Vérifiez votre réseau et réessayez.')
}

export const getCart = () => rpc<Cart>('get_cart')
export const toLines = (lines: CartLine[]) => lines.map((l) => ({ variant_id: l.variant_id, quantity: l.quantity }))

/** Ajoute au panier ; le même choix déjà présent voit sa quantité augmenter. */
export async function addToCart(productId: string, variantId: string, quantity: number, cart: Cart | undefined): Promise<void> {
  await ensureSession()
  const same = cart?.items.find((i) => i.product_id === productId && i.lines.length === 1 && i.lines[0]?.variant_id === variantId)
  if (same) await setQuantity(same, (same.lines[0]?.quantity ?? 0) + quantity)
  else await rpc('add_to_cart', { p_product_id: productId, p_lines: [{ variant_id: variantId, quantity }] })
}
export const setQuantity = (item: CartItem, quantity: number) =>
  rpc('update_cart_item', { p_id: item.id, p_lines: [{ variant_id: item.lines[0]?.variant_id, quantity }] })
export async function removeFromCart(id: string): Promise<void> {
  const { error } = await supabase.from('cart_items').delete().eq('id', id)
  if (error) throw siteError(error)
}

// ------------------------------------------------------------------------------------------------ Compte

export async function getFavorites(): Promise<string[]> {
  const { data, error } = await supabase.from('favorites').select('product_id').order('created_at', { ascending: false })
  if (error) throw siteError(error)
  return (data ?? []).map((r) => r.product_id as string)
}
export async function setFavorite(productId: string, on: boolean): Promise<void> {
  const { error } = on
    ? await supabase.from('favorites').upsert({ product_id: productId }, { ignoreDuplicates: true })
    : await supabase.from('favorites').delete().eq('product_id', productId)
  if (error) throw siteError(error)
}
export async function getProfile(userId: string): Promise<Profile | null> {
  const { data, error } = await supabase.from('profiles').select('id, first_name, last_name, whatsapp_e164, gender').eq('id', userId).maybeSingle()
  if (error) throw siteError(error)
  return data as Profile | null
}
export async function saveProfile(userId: string, p: Partial<Omit<Profile, 'id'>>): Promise<void> {
  const { error } = await supabase.from('profiles').update(p).eq('id', userId)
  if (error) throw siteError(error)
}
export type PayChoice = 'orange_money' | 'moov_money' | 'cod' | 'ask'
export interface Preferences {
  payment: PayChoice
  city: string | null
  address_id: string | null
}
export const getPreferences = () => rpc<Preferences>('my_shopping_preferences')
export const savePreferences = (p: { payment?: PayChoice; city?: string }) =>
  rpc<Preferences>('set_my_shopping_preferences', { ...(p.payment ? { p_payment: p.payment } : {}), ...(p.city !== undefined ? { p_city: p.city } : {}) })
export async function getAddresses(userId: string): Promise<Address[]> {
  const { data, error } = await supabase
    .from('addresses')
    .select('id, label, city, district, sector, landmark, phone, is_default, lat, lng, voice_path, voice_seconds')
    .eq('user_id', userId)
    .order('is_default', { ascending: false })
    .order('created_at')
  if (error) throw siteError(error)
  return (data ?? []) as Address[]
}
/** « Gounghin, près de la pharmacie » : quartier avant la première virgule, repère après. */
export function splitPlace(text: string): { district: string | null; landmark: string | null } {
  const t = text.trim()
  const i = t.indexOf(',')
  const clean = (s: string) => s.trim() || null
  return i < 0 ? { district: clean(t), landmark: null } : { district: clean(t.slice(0, i)), landmark: clean(t.slice(i + 1)) }
}
export async function saveAddress(
  userId: string,
  a: { id?: string; label: string; city: string; place: string; makeDefault: boolean; spot?: Place },
): Promise<string> {
  const spot = a.spot
  const voice = spot?.blob ? await uploadVoice(userId, spot.blob) : (spot?.voice ?? null)
  const row = {
    user_id: userId,
    label: a.label.trim() || 'Adresse',
    city: a.city,
    ...splitPlace(a.place),
    ...(spot ? { lat: spot.lat, lng: spot.lng, voice_path: voice, voice_seconds: voice ? spot.seconds : null } : {}),
  }
  let id = a.id
  if (id) {
    const { error } = await supabase.from('addresses').update(row).eq('id', id)
    if (error) throw siteError(error)
  } else {
    const { data, error } = await supabase.from('addresses').insert(row).select('id').single()
    if (error) throw siteError(error)
    id = data.id as string
  }
  if (a.makeDefault) await rpc('set_default_address', { p_address_id: id })
  return id
}
export async function deleteAddress(id: string): Promise<void> {
  const { error } = await supabase.from('addresses').delete().eq('id', id)
  if (error) throw siteError(error)
}
export interface Notice {
  id: string
  title: string
  body: string
  created_at: string
  read_at: string | null
  data: { order_id?: string; return_id?: string; route?: string }
}
export async function getNotices(userId: string): Promise<Notice[]> {
  const { data, error } = await supabase
    .from('notifications')
    .select('id, title, body, created_at, read_at, data')
    .eq('user_id', userId)
    .order('created_at', { ascending: false })
    .limit(50)
  if (error) throw siteError(error)
  return (data ?? []) as Notice[]
}

// ------------------------------------------------------------------------------------------------ Commandes

export const getOrders = () => rpc<OrderSummary[]>('my_orders', { p_limit: 100 })
export const getOrderGroup = (id: string) => rpc<OrderGroup>('my_order_group', { p_order_id: id })
export interface PlaceArgs {
  key: string
  modes: Record<string, 'delivery' | 'pickup'>
  addressId: string | null
  note: string
  expectedTotal: number
  promo: string | null
  /** Boutiques payées maintenant par choix du client (les autres sont imposées par le serveur). */
  payNow: string[]
}
export interface PlacedOrder {
  id: string
  number: string
  total_fcfa: number
  parts: number
  orders: { id: string; number: string; total_fcfa: number; pay_first?: boolean; shop?: string }[]
}
export function placeOrder(a: PlaceArgs): Promise<PlacedOrder> {
  const values = Object.values(a.modes)
  return rpc('place_order', {
    p_idempotency_key: a.key,
    p_fulfillment: values.includes('delivery') ? 'delivery' : 'pickup',
    p_address_id: values.includes('delivery') ? a.addressId : null,
    p_note: a.note.trim() || null,
    p_expected_total_fcfa: a.expectedTotal,
    ...(a.promo ? { p_promo_code: a.promo } : {}),
    // Remise choisie vendeur par vendeur, seulement quand elle n'est pas la même pour tous.
    ...(new Set(values).size > 1 ? { p_modes: a.modes } : {}),
    ...(a.payNow.length ? { p_pay_now: a.payNow } : {}),
  })
}

/** « J'ai bien reçu » : la partie remise, et les espèces payées au vendeur s'il y en a. */
export const confirmReceived = (orderId: string) => rpc('confirm_order_received', { p_order_id: orderId })
const hex = () => crypto.randomUUID().replaceAll('-', '')
const imageExt = (f: File) => (f.type === 'image/png' ? 'png' : f.type === 'image/webp' ? 'webp' : 'jpg')

/** Dépose la capture puis la déclare ; elle est retirée si la déclaration échoue. */
export async function sendProof(orderId: string, method: string, amount: number, file: File, wholeOrder: boolean, partIds?: string[]): Promise<void> {
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type)) throw new SiteError('Choisissez une image JPEG, PNG ou WebP.')
  const path = `${orderId}/${hex()}.${imageExt(file)}`
  const bucket = supabase.storage.from('payment-proofs')
  const { error } = await bucket.upload(path, file, { contentType: file.type })
  if (error) throw new SiteError('Envoi de l’image impossible (10 Mo au plus).')
  try {
    await rpc('submit_payment_proof', {
      p_order_id: orderId,
      p_method: method,
      p_amount_fcfa: amount,
      p_image_path: path,
      ...(wholeOrder ? { p_group: true } : {}),
      // Capture commune : les parties que le client paie ; l'équipe choisit en vérifiant.
      ...(wholeOrder && partIds?.length ? { p_parts: partIds } : {}),
    })
  } catch (e) {
    await bucket.remove([path])
    throw e
  }
}
