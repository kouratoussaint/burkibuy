import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Market place (lot V1) : boutiques, signalements, badges et réglages. Droits contrôlés par la base. */
async function rpc<T>(name: string, args: Record<string, unknown> | undefined, schema: z.ZodType<T>): Promise<T> {
  const { data, error } = await supabase.rpc(name, args)
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}
async function run(name: string, args: Record<string, unknown>): Promise<void> {
  const { error } = await supabase.rpc(name, args)
  if (error) throw new Error(toFrench(error))
}

// --- Boutiques ----------------------------------------------------------------
export type Carrier = 'seller' | 'platform'
export const SHOP_FILTERS = ['all', 'open', 'badge_pending', 'suspended', 'closed'] as const
export type ShopFilter = (typeof SHOP_FILTERS)[number]

const shopSchema = z.object({
  id: z.string(),
  name: z.string(),
  seller_type: z.enum(['individual', 'company']),
  city: z.string(),
  district: z.string().nullable(),
  status: z.enum(['open', 'suspended', 'closed']),
  is_platform: z.boolean(),
  pickup_enabled: z.boolean(),
  /** Paiement à la livraison accepté (réglé par BurkiBuy pour chaque boutique, B79). */
  cod_enabled: z.boolean().default(true),
  created_at: z.string(),
  verified: z.boolean(),
  badge_pending: z.boolean(),
  owner_name: z.string().nullable(),
  whatsapp: z.string().nullable(),
  own_rate: z.number().nullable(),
  /** Qui livre cette boutique ; vide : règle de la ville ou règle générale. */
  carrier: z.enum(['seller', 'platform']).nullable().default(null),
  suspended_reason: z.string().nullable(),
  logo_path: z.string().nullable().optional(),
  banner_path: z.string().nullable().default(null),
  /** Bloquée par la somme due à BurkiBuy (lot V3), et cette somme. */
  debt_blocked: z.boolean().default(false),
  debt_fcfa: z.number().nullable().default(0),
  products_online: z.number(),
  open_reports: z.number(),
})
export type Shop = z.infer<typeof shopSchema>
const shopsSchema = z.object({
  counts: z.record(z.enum(SHOP_FILTERS), z.number()),
  general_rate: z.number().nullable(),
  items: z.array(shopSchema),
})
export type ShopList = z.infer<typeof shopsSchema>

export const SHOPS_PAGE_SIZE = 50
export const fetchShops = (search: string, filter: ShopFilter, page: number) =>
  rpc(
    'admin_shops',
    { p_search: search || null, p_filter: filter, p_limit: SHOPS_PAGE_SIZE, p_offset: page * SHOPS_PAGE_SIZE },
    shopsSchema,
  )
/** Retire la bannière d'une boutique ; le vendeur reçoit le motif (B97). */
export const removeShopBanner = (shopId: string, reason: string) => run('admin_remove_shop_banner', { p_shop_id: shopId, p_reason: reason })
export const setShopSuspended = (shopId: string, suspended: boolean, reason?: string) =>
  run('admin_set_shop_suspended', { p_shop_id: shopId, p_suspended: suspended, p_reason: reason ?? null })
/** Rappelle au vendeur ses commandes à confirmer (une fois par heure au plus) ; renvoie leur nombre. */
export const remindShop = (shopId: string) => rpc('admin_remind_shop', { p_shop_id: shopId }, z.number())
export const setCommission = (rate: number | null, shopId: string | null) =>
  run('admin_set_commission', { p_rate: rate, p_shop_id: shopId })

const categoryRates = z.object({
  general_rate: z.number(),
  can_edit: z.boolean(),
  own_shops: z.number(),
  categories: z.array(z.object({ id: z.string(), name: z.string(), rate: z.number().nullable(), products: z.number() })),
})
export type CategoryRates = z.infer<typeof categoryRates>
export const getCategoryRates = () => rpc('admin_category_commissions', undefined, categoryRates)
export const saveCategoryRates = (rates: Record<string, number | null>) => rpc('admin_set_category_commissions', { p_rates: rates }, categoryRates)

export const setShopCod = (shopId: string, enabled: boolean) => run('admin_set_shop_cod', { p_shop_id: shopId, p_enabled: enabled })

export const setShopCarrier = (shopId: string, carrier: Carrier | null) =>
  run('admin_set_shop_carrier', { p_shop_id: shopId, p_carrier: carrier })

/** « 7,5 » → 7.5 ; null si vide ; NaN si ce n'est pas un taux entre 0 et 100 avec deux décimales au plus. */
export function parseRate(input: string): number | null {
  const t = input.replace(/[\s%]/g, '').replace(',', '.')
  if (t === '') return null
  return /^\d{1,3}(\.\d{1,2})?$/.test(t) && Number(t) <= 100 ? Number(t) : Number.NaN
}
export const rateLabel = (rate: number) => `${String(rate).replace('.', ',')} %`

/** Colonne « Commission » : taux propre, taux général (ou « à régler »), aucune pour BurkiBuy. */
export function commissionLabel(shop: Pick<Shop, 'is_platform' | 'own_rate'>, general: number | null): string {
  if (shop.is_platform) return 'Sans commission'
  if (shop.own_rate != null) return `Taux propre, ${rateLabel(shop.own_rate)}`
  return general == null ? 'Taux général, à régler' : `Taux général, ${rateLabel(general)}`
}

export const withdrawProduct = (productId: string, reason: string) =>
  run('admin_set_product_withdrawn', { p_product_id: productId, p_reason: reason })

// --- Signalements -------------------------------------------------------------
export const REPORT_REASONS = {
  forbidden: 'Produit interdit',
  counterfeit: 'Contrefaçon',
  fraud: 'Arnaque',
  offensive: 'Contenu choquant',
  other: 'Autre',
} as const
const reportSchema = z.object({
  id: z.string(),
  reason: z.enum(['forbidden', 'counterfeit', 'fraud', 'offensive', 'other']),
  details: z.string().nullable(),
  status: z.enum(['open', 'dismissed', 'product_removed', 'shop_suspended']),
  created_at: z.string(),
  handled_at: z.string().nullable(),
  shop_id: z.string(),
  shop_name: z.string(),
  shop_status: z.string(),
  shop_verified: z.boolean(),
  shop_is_platform: z.boolean(),
  product_id: z.string().nullable(),
  product_name: z.string().nullable(),
  product_price: z.number().nullable(),
  product_status: z.string().nullable(),
  product_thumb: z.string().nullable(),
})
export type Report = z.infer<typeof reportSchema>
export const fetchReports = (openOnly = true) =>
  rpc('admin_shop_reports', { p_open_only: openOnly }, z.array(reportSchema))
export type ReportAction = 'dismiss' | 'remove_product' | 'suspend_shop'
export const handleReport = (id: string, action: ReportAction, reason: string | null) =>
  run('admin_handle_report', { p_report_id: id, p_action: action, p_reason: reason })

/** Un même article (ou une même boutique) signalé plusieurs fois : une seule ligne dans la file. */
export interface ReportGroup {
  key: string
  first: Report
  reports: Report[]
}
export function groupReports(reports: Report[]): ReportGroup[] {
  const groups = new Map<string, ReportGroup>()
  for (const r of reports) {
    const key = r.product_id ?? `shop:${r.shop_id}`
    const g = groups.get(key)
    if (g) g.reports.push(r)
    else groups.set(key, { key, first: r, reports: [r] })
  }
  return [...groups.values()]
}

// --- Demandes de badge --------------------------------------------------------
export const DOCUMENT_LABELS = {
  id_front: 'Pièce d’identité, recto',
  id_back: 'Pièce d’identité, verso',
  rccm: 'RCCM',
  ifu: 'IFU',
} as const
const badgeSchema = z.object({
  id: z.string(),
  shop_id: z.string(),
  shop_name: z.string(),
  city: z.string(),
  seller_type: z.enum(['individual', 'company']),
  legal_name: z.string().nullable(),
  rccm: z.string().nullable(),
  ifu: z.string().nullable(),
  created_at: z.string(),
  owner_name: z.string().nullable(),
  whatsapp: z.string().nullable(),
  documents: z.array(z.object({ id: z.string(), kind: z.enum(['id_front', 'id_back', 'rccm', 'ifu']) })).nullable(),
})
export type BadgeRequest = z.infer<typeof badgeSchema>
export const fetchBadgeRequests = () => rpc('admin_badge_requests', undefined, z.array(badgeSchema))
export const decideBadge = (id: string, approve: boolean, reason?: string) =>
  run('admin_decide_badge', { p_request_id: id, p_approve: approve, p_reason: reason ?? null })

/** Inscrit l'ouverture au journal, puis donne un lien temporaire vers la pièce. */
export async function openShopDocument(documentId: string): Promise<string> {
  const path = await rpc('admin_open_shop_document', { p_document_id: documentId }, z.string())
  const { data, error } = await supabase.storage.from('shop-documents').createSignedUrl(path, 300)
  if (error || !data) throw new Error('Document indisponible. Réessayez.')
  return data.signedUrl
}

// --- Réglages -----------------------------------------------------------------
export interface MarketSettings {
  openEnabled: boolean
  badgeEnabled: boolean
  pickupEnabled: boolean
  reportsEnabled: boolean
  staffEdits: boolean
  returnDaysMax: string
  reportsDailyMax: string
  documentMinutes: string
  maxProducts: string
  maxPhotos: string
  brandProposals: boolean
  /** Les vendeurs répondent aux avis de leurs articles. */
  reviewReplies: boolean
  questions: boolean
  position: boolean
  voice: boolean
  brandAuto: boolean
  bannersEnabled: boolean
  bannersVerifiedOnly: boolean
  sellerPromos: boolean
  sellerCodes: boolean
  thanks: boolean
  pause: boolean
  pauseMaxDays: string
  brandPendingMax: string
  invitationDays: string
  /** E-mail automatique à la personne invitée. */
  invitationEmail: boolean
  /** {{roles}}, {{email}}, {{date}} remplacés ; vide : texte de départ. */
  invitationMessage: string
  blockedWords: string[]
  /** Livraison des vendeurs (lot V2) : règle générale, exceptions par ville, relances. */
  defaultCarrier: Carrier
  cityCarriers: { city: string; carrier: Carrier }[]
  cities: string[]
  remindHours: string
  alertHours: string
  autoCancel: boolean
  /** Argent des vendeurs (lot V3). */
  payoutMin: string
  payoutHours: string
  payoutIdentity: boolean
  debtLimit: string
  debtWarn: string
  debtBlock: boolean
  debtReopen: boolean
  /** Paiement par boutique (B79) : défaut des nouvelles boutiques, argent dès la confirmation, sans délai (tests). */
  codDefault: boolean
  releaseOnConfirm: boolean
  noDelay: boolean
  /** Rappels « J'ai bien reçu » au client (lot C3) : premier après N h, second après N h (0 : aucun). */
  receiptReminder: boolean
  receiptHours: string
  receiptAgainHours: string
  /** Retours (B11, B57, B58). */
  returnHours: string
  returnRemind: string
  contestDays: string
  returnClientPays: boolean
  /** Sections de l'accueil du site, dans l'ordre ; celles qui sont coupées restent listées. */
  siteSections: { id: string; on: boolean }[]
  appSections: { id: string; on: boolean }[]
  siteHero: string
  siteFlashDays: string
  siteBudget: string
  siteBlocks: string
  sitePage: string
  siteEmptyTypes: boolean
  siteApp: boolean
  /** Taux général affiché ; vide tant qu'il n'est pas réglé. */
  rate: string
}
const n = (v: unknown, d: number) => String(typeof v === 'number' ? v : d)

export const SITE_SECTIONS: Record<string, string> = {
  shortcuts: 'Raccourcis ronds',
  flash: 'Promo',
  categories: 'Tous les produits',
  brands: 'Les marques',
  best: 'Meilleures ventes',
  banners: 'Petites bannières',
  blocks: 'Produits détaillés',
  shops: 'Boutiques à découvrir',
  reco: 'Recommandé pour vous',
  trending: 'Recherches populaires',
}
/** Accueil de l'application Android ; les quatre dernières sont coupées au départ. */
export const APP_SECTIONS: Record<string, string> = {
  order: 'Commande en cours',
  shortcuts: 'Raccourcis',
  banners: 'Bannières',
  flash: 'Promo',
  categories: 'Catégories',
  again: 'Acheter de nouveau',
  shops: 'Boutiques près de vous',
  brands: 'Marques',
  guarantees: 'Garanties',
  reco: 'Pour vous',
  best: 'Meilleures ventes',
  newest: 'Nouveautés',
  viewed: 'Vus récemment',
  points: 'Points à utiliser',
}
const APP_START = Object.keys(APP_SECTIONS).slice(0, 10)
/** Ordre enregistré d'abord, puis les sections coupées. */
export function orderSections(value: unknown, names = SITE_SECTIONS, start = Object.keys(names)): { id: string; on: boolean }[] {
  const all = Object.keys(names)
  const on = Array.isArray(value) ? [...new Set(value.filter((x): x is string => all.includes(x as string)))] : start
  return [...on.map((id) => ({ id, on: true })), ...all.filter((x) => !on.includes(x)).map((id) => ({ id, on: false }))]
}

export async function getMarketSettings(): Promise<MarketSettings> {
  const v = await rpc('admin_get_settings', undefined, z.record(z.string(), z.unknown()))
  const words = v['marketplace.blocked_words']
  const rate = v['marketplace.commission_rate']
  const byCity = v['delivery.city_carriers']
  const cities = v['address.cities']
  return {
    openEnabled: v['marketplace.open_enabled'] !== false,
    badgeEnabled: v['marketplace.badge_enabled'] !== false,
    pickupEnabled: v['marketplace.pickup_enabled'] !== false,
    reportsEnabled: v['marketplace.reports_enabled'] !== false,
    staffEdits: v['marketplace.staff_edits_products'] === true,
    returnDaysMax: n(v['marketplace.return_days_max'], 90),
    reportsDailyMax: n(v['marketplace.reports_daily_max'], 10),
    documentMinutes: n(v['marketplace.document_minutes'], 10),
    maxProducts: n(v['marketplace.max_products'], 0),
    maxPhotos: n(v['marketplace.max_photos'], 10),
    brandProposals: v['marketplace.brand_proposals'] !== false,
    reviewReplies: v['marketplace.review_replies'] !== false,
    questions: v['marketplace.questions'] !== false,
    position: v['addresses.position'] !== false,
    voice: v['addresses.voice'] !== false,
    brandAuto: v['marketplace.brand_auto'] === true,
    bannersEnabled: v['marketplace.banners_enabled'] !== false,
    bannersVerifiedOnly: v['marketplace.banners_verified_only'] === true,
    sellerPromos: v['marketplace.seller_promos'] !== false,
    sellerCodes: v['marketplace.seller_codes'] !== false,
    thanks: v['marketplace.thanks_enabled'] !== false,
    pause: v['marketplace.pause_enabled'] !== false,
    pauseMaxDays: n(v['marketplace.pause_max_days'], 60),
    brandPendingMax: n(v['marketplace.brand_pending_max'], 10),
    invitationDays: n(v['team.invitation_days'], 7),
    invitationEmail: v['team.invitation_email'] !== false,
    invitationMessage: typeof v['team.invitation_message'] === 'string' ? v['team.invitation_message'] : '',
    blockedWords: Array.isArray(words) ? words.filter((w): w is string => typeof w === 'string') : [],
    defaultCarrier: v['delivery.default_carrier'] === 'platform' ? 'platform' : 'seller',
    cityCarriers:
      byCity !== null && typeof byCity === 'object'
        ? Object.entries(byCity).map(([city, c]) => ({ city, carrier: c === 'platform' ? 'platform' : 'seller' }))
        : [],
    cities: Array.isArray(cities) ? cities.filter((c): c is string => typeof c === 'string') : [],
    remindHours: n(v['orders.seller_remind_hours'], 2),
    alertHours: n(v['orders.seller_alert_hours'], 6),
    autoCancel: v['orders.seller_auto_cancel'] === true,
    payoutMin: n(v['payouts.min_amount'], 5000),
    payoutHours: n(v['payouts.delay_hours'], 24),
    payoutIdentity: v['payouts.identity_required'] !== false,
    debtLimit: n(v['payouts.debt_limit'], 10000),
    debtWarn: n(v['payouts.debt_warn_percent'], 80),
    debtBlock: v['payouts.debt_block'] !== false,
    debtReopen: v['payouts.debt_reopen'] !== false,
    codDefault: v['payments.cod_default'] === true,
    releaseOnConfirm: v['payouts.release_on_confirm'] !== false,
    noDelay: v['returns.no_delay'] === true,
    receiptReminder: v['orders.receipt_reminder'] !== false,
    receiptHours: n(v['orders.receipt_remind_hours'], 24),
    receiptAgainHours: n(v['orders.receipt_remind_again_hours'], 48),
    returnHours: n(v['returns.seller_hours'], 48),
    returnRemind: n(v['returns.remind_hours'], 12),
    contestDays: n(v['returns.contest_days'], 3),
    returnClientPays: v['returns.client_pays'] !== false,
    siteSections: orderSections(v['site.sections']),
    appSections: orderSections(v['app.home_sections'], APP_SECTIONS, APP_START),
    siteHero: n(v['site.hero_banners'], 3),
    siteFlashDays: n(v['site.flash_days'], 7),
    siteBudget: n(v['site.budget_price'], 5000),
    siteBlocks: n(v['site.rayon_blocks'], 3),
    sitePage: n(v['site.page_size'], 20),
    siteEmptyTypes: v['site.empty_types'] !== false,
    siteApp: v['site.android_app'] === true,
    rate: typeof rate === 'number' ? String(rate).replace('.', ',') : '',
  }
}

function int(label: string, value: string, min: number, max: number): number {
  const x = /^\d+$/.test(value.trim()) ? Number(value.trim()) : Number.NaN
  if (!(x >= min && x <= max)) throw new Error(`${label} : un nombre entre ${min} et ${max}.`)
  return x
}

export async function saveMarketSettings(s: MarketSettings): Promise<void> {
  const remind = int('Rappel au vendeur', s.remindHours, 1, 168)
  const alert = int('Alerte à BurkiBuy', s.alertHours, 1, 168)
  if (remind > alert) throw new Error('Le rappel au vendeur vient avant l’alerte à BurkiBuy.')
  const answer = int('Réponse du vendeur à un retour', s.returnHours, 1, 336)
  const before = int('Rappel avant la fin du délai', s.returnRemind, 0, 335)
  if (before >= answer) throw new Error('Le rappel d’un retour vient avant la fin du délai du vendeur.')
  const first = int('Premier rappel « J’ai bien reçu »', s.receiptHours, 1, 720)
  const again = int('Second rappel « J’ai bien reçu »', s.receiptAgainHours, 0, 720)
  if (again > 0 && again <= first) throw new Error('Le second rappel « J’ai bien reçu » vient après le premier.')
  await run('admin_update_settings', {
    p_values: {
      'marketplace.open_enabled': s.openEnabled,
      'marketplace.badge_enabled': s.badgeEnabled,
      'marketplace.pickup_enabled': s.pickupEnabled,
      'marketplace.reports_enabled': s.reportsEnabled,
      'marketplace.staff_edits_products': s.staffEdits,
      'marketplace.return_days_max': int('Délai de retour le plus long', s.returnDaysMax, 1, 365),
      'marketplace.reports_daily_max': int('Signalements par jour', s.reportsDailyMax, 1, 100),
      'marketplace.document_minutes': int('Lecture d’une pièce', s.documentMinutes, 1, 60),
      'returns.seller_hours': answer,
      'returns.remind_hours': before,
      'returns.contest_days': int('Contestation d’un refus', s.contestDays, 0, 60),
      'returns.client_pays': s.returnClientPays,
      'site.sections': s.siteSections.filter((x) => x.on).map((x) => x.id),
      'app.home_sections': s.appSections.filter((x) => x.on).map((x) => x.id),
      'site.hero_banners': int('Bannières dans le grand cadre', s.siteHero, 1, 10),
      'site.flash_days': int('Compte à rebours des promos', s.siteFlashDays, 1, 60),
      'site.budget_price': int('Raccourci « Moins de »', s.siteBudget, 100, 1000000),
      'site.rayon_blocks': int('Produits détaillés', s.siteBlocks, 0, 10),
      'site.page_size': int('Articles par page', s.sitePage, 6, 60),
      'site.android_app': s.siteApp,
      'site.empty_types': s.siteEmptyTypes,
      'marketplace.max_products': int('Articles par boutique', s.maxProducts, 0, 100000),
      'marketplace.max_photos': int('Photos par article', s.maxPhotos, 1, 50),
      'marketplace.brand_proposals': s.brandProposals,
      'marketplace.review_replies': s.reviewReplies,
      'marketplace.questions': s.questions,
      'addresses.position': s.position,
      'addresses.voice': s.voice,
      'marketplace.brand_auto': s.brandAuto,
      'marketplace.banners_enabled': s.bannersEnabled,
      'marketplace.banners_verified_only': s.bannersVerifiedOnly,
      'marketplace.seller_promos': s.sellerPromos,
      'marketplace.seller_codes': s.sellerCodes,
      'marketplace.thanks_enabled': s.thanks,
      'marketplace.pause_enabled': s.pause,
      'marketplace.pause_max_days': int('Pause la plus longue', s.pauseMaxDays, 1, 365),
      'marketplace.brand_pending_max': int('Marques en attente par boutique', s.brandPendingMax, 1, 200),
      'team.invitation_days': int('Durée d’une invitation', s.invitationDays, 1, 90),
      'team.invitation_email': s.invitationEmail,
      'team.invitation_message': s.invitationMessage.trim(),
      'delivery.default_carrier': s.defaultCarrier,
      'delivery.city_carriers': Object.fromEntries(s.cityCarriers.filter((c) => c.city).map((c) => [c.city, c.carrier])),
      'orders.seller_remind_hours': remind,
      'orders.seller_alert_hours': alert,
      'orders.seller_auto_cancel': s.autoCancel,
      'payouts.min_amount': int('Montant minimum d’un retrait', s.payoutMin, 1, 1000000),
      'payouts.delay_hours': int('Retrait envoyé en', s.payoutHours, 1, 720),
      'payouts.identity_required': s.payoutIdentity,
      'payouts.debt_limit': int('Limite avant blocage', s.debtLimit, 1, 1000000),
      'payouts.debt_warn_percent': int('Prévenir le vendeur à', s.debtWarn, 1, 100),
      'payouts.debt_block': s.debtBlock,
      'payouts.debt_reopen': s.debtReopen,
      'payments.cod_default': s.codDefault,
      'payouts.release_on_confirm': s.releaseOnConfirm,
      'returns.no_delay': s.noDelay,
      'orders.receipt_reminder': s.receiptReminder,
      'orders.receipt_remind_hours': first,
      'orders.receipt_remind_again_hours': again,
      'marketplace.blocked_words': [...new Set(s.blockedWords.map((w) => w.trim()).filter(Boolean))],
    },
  })
}

// --- Fiche d'une boutique et relevés (lot C3) ---------------------------------
export const SHEET_PERIODS = { '30d': '30 derniers jours', month: 'Ce mois', last_month: 'Mois dernier', year: 'Cette année' } as const
export type SheetPeriod = keyof typeof SHEET_PERIODS
const monthSchema = z.object({ month: z.string(), complete: z.boolean(), sales_fcfa: z.number() })
export type StatementMonth = z.infer<typeof monthSchema>
const historySchema = z.object({
  at: z.string(),
  kind: z.string(),
  data: z.record(z.string(), z.unknown()).nullable(),
  by: z.string().nullable(),
})
export type ShopHistoryItem = z.infer<typeof historySchema>
const sheetSchema = z.object({
  owner: z
    .object({ name: z.string().nullable(), email: z.string().nullable(), phone: z.string().nullable(), incomplete: z.boolean() })
    .nullable(),
  figures: z.object({
    sales_fcfa: z.number(),
    orders: z.number(),
    commission_fcfa: z.number(),
    rating: z.number().nullable(),
    reviews: z.number(),
    cancelled: z.number(),
    orders_total: z.number(),
    returns: z.number(),
  }),
  stockouts: z.array(z.object({ id: z.string(), name: z.string() })),
  statements: z.array(monthSchema),
  history: z.array(historySchema),
  // Fenêtre de la boutique (lot 3) : nombres des onglets, argent, ce qui attend, meilleures ventes.
  counts: z.object({ products: z.number(), orders: z.number(), reviews: z.number() }).optional(),
  money: z
    .object({
      available_fcfa: z.number(),
      pending_fcfa: z.number(),
      debt_fcfa: z.number(),
      requested_fcfa: z.number(),
      paid_fcfa: z.number(),
      moves: z.array(z.object({ kind: z.string(), order_id: z.string().nullable(), number: z.string().nullable(), amount_fcfa: z.number(), at: z.string() })),
    })
    .optional(),
  payout: z.object({ id: z.string(), number: z.string(), amount_fcfa: z.number(), due_at: z.string() }).nullable().optional(),
  to_confirm: z.object({ count: z.number(), oldest: z.string().nullable() }).optional(),
  top: z.array(z.object({ id: z.string(), name: z.string(), thumb: z.string().nullable(), price_fcfa: z.number().nullable(), sold: z.number() })).optional(),
  confirm_minutes: z.number().nullable().optional(),
  banner_at: z.string().nullable().optional(),
  /** Bannière faite d'un modèle, et pause en cours (lot 4). */
  banner_view: z.record(z.string(), z.unknown()).nullable().optional(),
  slug: z.string().nullable().optional(),
  paused_until: z.string().nullable().optional(),
})
export type ShopSheet = z.infer<typeof sheetSchema>
export const fetchShopSheet = (shopId: string, period: SheetPeriod) =>
  rpc('admin_shop_sheet', { p_shop_id: shopId, p_period: period }, sheetSchema)

export const statementSchema = z.object({
  month: z.string(),
  to: z.string(),
  issued_on: z.string(),
  complete: z.boolean(),
  shop: z.object({
    name: z.string(),
    city: z.string().nullable(),
    district: z.string().nullable(),
    owner: z.string().nullable(),
    phone: z.string().nullable(),
  }),
  totals: z.object({
    orders: z.number(),
    sales_fcfa: z.number(),
    delivery_fcfa: z.number(),
    commission_fcfa: z.number(),
    cash_fcfa: z.number(),
    returns_fcfa: z.number(),
    payouts_fcfa: z.number(),
    settlements_fcfa: z.number(),
    corrections_fcfa: z.number(),
  }),
  balance_fcfa: z.number(),
  available_fcfa: z.number(),
  debt_fcfa: z.number(),
  orders: z.array(
    z.object({
      number: z.string(),
      date: z.string(),
      sales_fcfa: z.number(),
      commission_fcfa: z.number(),
      delivery_fcfa: z.number(),
      methods: z.array(z.string()),
    }),
  ),
  payouts: z.array(z.object({ number: z.string(), date: z.string(), method: z.string(), amount_fcfa: z.number() })),
})
export type Statement = z.infer<typeof statementSchema>
/** Relevé d'un mois : celui de sa boutique (shopId vide) ou, pour l'équipe, celui d'une boutique. */
export const fetchStatement = (shopId: string | null, month: string) =>
  rpc('shop_statement', { p_shop_id: shopId, p_month: month }, statementSchema)
export const fetchMyStatements = () => rpc('my_shop_statements', {}, z.array(monthSchema))
