import { fromLoyaltyDraft, type LoyaltyDraft, parseLoyalty, toLoyaltyDraft } from './loyalty'
import { toFrench } from '../../lib/errors'
import { type NewSettings, newSettingsValues, parseNewSettings } from './newSettings'
import { supabase } from '../../lib/supabase'

/** Paramètres de la boutique (lot 8.1), lus et enregistrés par RPC avec contrôles côté serveur (settings.manage). */
export type CancelRule = 'none' | 'received' | 'approved'

export interface ShopSettings extends NewSettings {
  deliveryEnabled: boolean
  pickupEnabled: boolean
  pickupPlace: string
  whatsapp: string
  defaultFee: string
  cityFees: { city: string; fee: string }[]
  cancel: CancelRule
  prefix: string
  digits: number
  cities: string[]
  /** Boutique en ligne (lot F1, maquette FP-W-Reglages). */
  discountAsAmount: boolean
  salesMin: string
  salesOnCards: boolean
  salesOnProduct: boolean
  shareMessage: string
  appUrl: string
  limitToStock: boolean
  maxQty: string
  lowStockNote: boolean
  promoBlink: boolean
  imageDownload: boolean
  /** Lot F2 (maquettes F2-W) : réglages rendus modifiables. */
  leadHours: { city: string; hours: string }[]
  defaultLeadHours: string
  returnsEnabled: boolean
  returnDays: string
  returnConditions: string
  mobileMoney: Record<MobileMoneyCode, MobileMoney>
  proofsEnabled: boolean
  quickMessages: string[]
  faq: { q: string; a: string }[]
  /** Aide aux vendeurs (lot 4) : fiches et questions, lues dans « Ma boutique ». */
  sellerHelp: { kind: 'guide' | 'faq'; q: string; a: string }[]
  guarantees: Guarantee[]
  reassurance: { title: string; subtitle: string }[]
  sizes: string[]
  palette: string[]
  loyalMin: string
  relaunchDays: string
  announcementsWeekly: string
  growthThreshold: string
  cancelThreshold: string
  /** Marge brute à surveiller si elle baisse de plus de N points (P2-B). */
  marginDrop: string
  identity: ShopIdentity
  loyalty: LoyaltyDraft
}

export type MobileMoneyCode = 'orange_money' | 'moov_money'
export interface MobileMoney {
  enabled: boolean
  number: string
  holder: string
  ussd: string
}
export const GUARANTEE_ICONS = ['cash', 'return', 'truck', 'shield', 'star', 'chat', 'gift', 'clock'] as const
export type GuaranteeIcon = (typeof GUARANTEE_ICONS)[number]
export interface Guarantee {
  icon: GuaranteeIcon
  text: string
  enabled: boolean
}
export interface ShopIdentity {
  name: string
  address: string
  city: string
  phone: string
  email: string
  rccm: string
  ifu: string
  receiptFooter: string
  showWhatsapp: boolean
}

const str = (x: unknown, d = '') => (typeof x === 'string' ? x : d)
const num = (x: unknown, d: number) => String(typeof x === 'number' ? x : d)
const strList = (x: unknown, d: string[]) =>
  Array.isArray(x) ? x.filter((e): e is string => typeof e === 'string') : d
const rec = (x: unknown) => (x && typeof x === 'object' && !Array.isArray(x) ? (x as Record<string, unknown>) : {})
const list = (x: unknown) => (Array.isArray(x) ? x.map(rec) : [])

/** Aperçu d'un code USSD : {numero} (8 derniers chiffres) et {montant}. */
export function ussdPreview(ussd: string, number: string, amount: number) {
  return ussd.replaceAll('{numero}', number.replace(/\D/g, '').slice(-8)).replaceAll('{montant}', String(amount))
}

export const DEFAULT_SHARE_MESSAGE = 'Regarde « {nom} » sur BurkiBuy : {prix}. {lien}'
export const DEFAULT_APP_URL = 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy'

const cancelValues: Record<CancelRule, string[]> = {
  none: [],
  received: ['received'],
  approved: ['received', 'approved'],
}

export async function getSettings(): Promise<ShopSettings> {
  const { data, error } = await supabase.rpc('admin_get_settings')
  if (error) throw new Error(toFrench(error))
  const v = (data ?? {}) as Record<string, unknown>
  const statuses = Array.isArray(v['orders.client_cancel_statuses'])
    ? (v['orders.client_cancel_statuses'] as string[])
    : ['received']
  const fees = (v['delivery.city_fees'] ?? {}) as Record<string, number>
  return {
    ...parseNewSettings(v),
    deliveryEnabled: v['orders.delivery_enabled'] !== false,
    pickupEnabled: v['orders.pickup_enabled'] !== false,
    pickupPlace: typeof v['orders.pickup_place'] === 'string' ? (v['orders.pickup_place'] as string) : '',
    whatsapp: typeof v['support.whatsapp_e164'] === 'string' ? (v['support.whatsapp_e164'] as string) : '',
    defaultFee: typeof v['delivery.default_fee'] === 'number' ? String(v['delivery.default_fee']) : '',
    cityFees: Object.entries(fees).map(([city, fee]) => ({
      city,
      fee: String(fee),
    })),
    cancel: statuses.includes('approved') ? 'approved' : statuses.includes('received') ? 'received' : 'none',
    prefix: typeof v['orders.number_prefix'] === 'string' ? (v['orders.number_prefix'] as string) : 'BB-',
    digits: typeof v['orders.number_digits'] === 'number' ? (v['orders.number_digits'] as number) : 6,
    cities: Array.isArray(v['address.cities']) ? (v['address.cities'] as string[]) : [],
    discountAsAmount: v['shop.discount_as_amount'] !== false,
    salesMin: typeof v['shop.sales_badge_min'] === 'number' ? String(v['shop.sales_badge_min']) : '0',
    salesOnCards: v['shop.sales_badge_cards'] !== false,
    salesOnProduct: v['shop.sales_badge_product'] !== false,
    shareMessage: typeof v['share.message'] === 'string' ? (v['share.message'] as string) : DEFAULT_SHARE_MESSAGE,
    appUrl: typeof v['share.app_url'] === 'string' ? (v['share.app_url'] as string) : '',
    limitToStock: v['orders.limit_qty_to_stock'] !== false,
    maxQty: typeof v['orders.max_qty_per_item'] === 'number' ? String(v['orders.max_qty_per_item']) : '0',
    lowStockNote: v['product.low_stock_note'] !== false,
    promoBlink: v['promo.blink'] !== false,
    imageDownload: v['product.image_download'] !== false,
    leadHours: Object.entries(rec(v['delivery.lead_hours'])).map(([city, h]) => ({ city, hours: num(h, 24) })),
    defaultLeadHours: num(v['delivery.default_lead_hours'], 24),
    returnsEnabled: v['returns.enabled'] !== false,
    returnDays: num(v['returns.window_days'], 7),
    returnConditions: str(v['returns.conditions']),
    mobileMoney: {
      orange_money: mobileMoney(rec(v['payments.mobile_money'])['orange_money']),
      moov_money: mobileMoney(rec(v['payments.mobile_money'])['moov_money']),
    },
    proofsEnabled: v['payments.proofs_enabled'] !== false,
    quickMessages: strList(v['orders.quick_messages'], []),
    faq: list(v['help.faq']).map((f) => ({ q: str(f['q']), a: str(f['a']) })),
    sellerHelp: list(v['help.sellers']).map((h) => ({ kind: h['kind'] === 'guide' ? ('guide' as const) : ('faq' as const), q: str(h['q']), a: str(h['a']) })),
    guarantees: list(v['home.guarantees']).map((g) => ({
      icon: (GUARANTEE_ICONS as readonly string[]).includes(str(g['icon'])) ? (g['icon'] as GuaranteeIcon) : 'shield',
      text: str(g['text']),
      enabled: g['enabled'] !== false,
    })),
    reassurance: list(v['product.reassurance']).map((r) => ({ title: str(r['title']), subtitle: str(r['subtitle']) })),
    sizes: strList(v['catalog.sizes'], ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL']),
    palette: strList(v['catalog.color_palette'], []),
    loyalMin: num(v['customers.loyal_min_orders'], 2),
    relaunchDays: num(v['customers.relaunch_days'], 60),
    announcementsWeekly: num(v['announcements.weekly_max'], 2),
    growthThreshold: num(v['stats.growth_threshold'], 10),
    cancelThreshold: num(v['stats.cancel_threshold'], 10),
    marginDrop: num(v['stats.margin_drop_pts'], 5),
    identity: identity(rec(v['shop.identity'])),
    loyalty: toLoyaltyDraft(parseLoyalty(v['loyalty.config'])),
  }
}

function mobileMoney(x: unknown): MobileMoney {
  const m = rec(x)
  return { enabled: m['enabled'] === true, number: str(m['number']), holder: str(m['holder']), ussd: str(m['ussd']) }
}

function identity(i: Record<string, unknown>): ShopIdentity {
  return {
    name: str(i['name'], 'BurkiBuy'),
    address: str(i['address']),
    city: str(i['city']),
    phone: str(i['phone']),
    email: str(i['email']),
    rccm: str(i['rccm']),
    ifu: str(i['ifu']),
    receiptFooter: str(i['receipt_footer']),
    showWhatsapp: i['show_whatsapp'] !== false,
  }
}

const int = (label: string, s: string, min = 0) => {
  const n = parseAmount(s)
  if (n === null || Number.isNaN(n) || n < min)
    throw new Error(`${label} : un nombre entier${min > 0 ? ` (${min} ou plus)` : ''}.`)
  return n
}
const clean = (s: string) => s.trim() || null

/** Aperçu du message de partage (mêmes repères que l'application). */
export function sharePreview(message: string, appUrl: string) {
  return (message || DEFAULT_SHARE_MESSAGE)
    .replaceAll('{nom}', 'T-shirt Burkina Fière')
    .replaceAll('{prix}', '4 000 FCFA')
    .replaceAll('{ancien_prix}', '5 000 FCFA')
    .replaceAll('{lien}', appUrl.trim())
    .replace(/[ \t]+/g, ' ')
    .trim()
    .replace(/\s+([.,;!?])$/, '$1')
}

/** Montant FCFA saisi : entier positif, espaces acceptés ; null si vide ; NaN si invalide. */
export function parseAmount(s: string): number | null {
  const t = s.replace(/[\s  ]/g, '')
  if (t === '') return null
  return /^\d+$/.test(t) ? Number(t) : Number.NaN
}

export function exampleNumber(prefix: string, digits: number) {
  return `${prefix}${'1'.padStart(Math.max(digits, 1), '0')}`
}

export async function saveSettings(s: ShopSettings): Promise<void> {
  const fees: Record<string, number> = {}
  for (const f of s.cityFees) {
    const amount = parseAmount(f.fee)
    if (!f.city.trim()) throw new Error('Choisissez la ville de chaque frais de livraison.')
    if (amount === null || Number.isNaN(amount)) throw new Error(`Frais de « ${f.city} » : un montant entier en FCFA.`)
    fees[f.city.trim()] = amount
  }
  const def = parseAmount(s.defaultFee)
  if (Number.isNaN(def)) throw new Error('Frais par défaut : un montant entier en FCFA, ou vide.')
  const salesMin = parseAmount(s.salesMin)
  if (salesMin === null || Number.isNaN(salesMin)) throw new Error('Nombre de ventes : un nombre entier (0 ou plus).')
  const maxQty = parseAmount(s.maxQty)
  if (Number.isNaN(maxQty)) throw new Error('Maximum par article : un nombre entier (0 = sans maximum).')
  const url = s.appUrl.trim()
  if (url && !/^https:\/\/\S+$/.test(url)) throw new Error('Lien de l’application : une adresse https://…')
  const lead: Record<string, number> = {}
  for (const l of s.leadHours) {
    if (!l.city.trim()) throw new Error('Choisissez la ville de chaque délai de livraison.')
    lead[l.city.trim()] = int(`Délai de « ${l.city} »`, l.hours, 1)
  }
  const mm: Record<string, unknown> = {}
  for (const code of ['orange_money', 'moov_money'] as const) {
    const m = s.mobileMoney[code]
    if (m.enabled && (!/^\+?[0-9 ]{8,16}$/.test(m.number.trim()) || !m.ussd.trim())) {
      throw new Error(
        `${code === 'orange_money' ? 'Orange Money' : 'Moov Money'} : numéro et code à composer obligatoires.`,
      )
    }
    mm[code] = { enabled: m.enabled, number: m.number.replace(/\s/g, ''), holder: m.holder.trim(), ussd: m.ussd.trim() }
  }
  const faq = s.faq.filter((f) => f.q.trim() || f.a.trim())
  if (s.sellerHelp.some((h) => !h.q.trim() !== !h.a.trim())) throw new Error('Aide aux vendeurs : chaque titre a besoin d’un texte.')
  if (faq.some((f) => !f.q.trim() || !f.a.trim())) throw new Error('FAQ : chaque question a besoin d’une réponse.')
  const sizes = [...new Set(s.sizes.map((x) => x.trim().toUpperCase()).filter(Boolean))]
  if (sizes.some((x) => x.length > 20)) throw new Error('Tailles : 20 caractères au plus.')
  if (s.palette.some((c) => !/^#[0-9A-F]{6}$/i.test(c))) throw new Error('Teintes : codes #RRGGBB.')
  const { error } = await supabase.rpc('admin_update_settings', {
    p_values: {
      ...newSettingsValues(s),
      'orders.delivery_enabled': s.deliveryEnabled,
      'orders.pickup_enabled': s.pickupEnabled,
      'orders.pickup_place': s.pickupPlace.trim() || null,
      'support.whatsapp_e164': s.whatsapp.replace(/\s/g, '') || null,
      'delivery.default_fee': def,
      'delivery.city_fees': fees,
      'orders.client_cancel_statuses': cancelValues[s.cancel],
      'orders.number_prefix': s.prefix.trim().toUpperCase(),
      'orders.number_digits': s.digits,
      'shop.discount_as_amount': s.discountAsAmount,
      'shop.sales_badge_min': salesMin,
      'shop.sales_badge_cards': s.salesOnCards,
      'shop.sales_badge_product': s.salesOnProduct,
      'share.message': s.shareMessage.trim() || DEFAULT_SHARE_MESSAGE,
      'share.app_url': url || null,
      'orders.limit_qty_to_stock': s.limitToStock,
      'orders.max_qty_per_item': maxQty ?? 0,
      'product.low_stock_note': s.lowStockNote,
      'promo.blink': s.promoBlink,
      'product.image_download': s.imageDownload,
      'delivery.lead_hours': lead,
      'delivery.default_lead_hours': int('Délai des autres villes', s.defaultLeadHours, 1),
      'returns.enabled': s.returnsEnabled,
      'returns.window_days': int('Délai de retour', s.returnDays, 1),
      'returns.conditions': clean(s.returnConditions),
      'payments.mobile_money': mm,
      'payments.proofs_enabled': s.proofsEnabled,
      'orders.quick_messages': s.quickMessages.map((m) => m.trim()).filter(Boolean),
      'help.faq': faq.map((f) => ({ q: f.q.trim(), a: f.a.trim() })),
      'help.sellers': s.sellerHelp.filter((h) => h.q.trim() && h.a.trim()).map((h) => ({ kind: h.kind, q: h.q.trim(), a: h.a.trim() })),
      'home.guarantees': s.guarantees.map((g) => ({ icon: g.icon, text: g.text.trim(), enabled: g.enabled })),
      'product.reassurance': s.reassurance.map((r) => ({ title: r.title.trim(), subtitle: r.subtitle.trim() })),
      'catalog.sizes': sizes,
      'catalog.color_palette': s.palette.map((c) => c.toUpperCase()),
      'customers.loyal_min_orders': int('Seuil « Fidèle »', s.loyalMin, 1),
      'customers.relaunch_days': int('Seuil « À relancer »', s.relaunchDays, 1),
      'announcements.weekly_max': int('Annonces par semaine', s.announcementsWeekly),
      'stats.growth_threshold': int('Forte hausse', s.growthThreshold),
      'stats.cancel_threshold': int('Annulations à surveiller', s.cancelThreshold),
      'stats.margin_drop_pts': int('Baisse de marge à surveiller', s.marginDrop, 1),
      'loyalty.config': fromLoyaltyDraft(s.loyalty),
      'shop.identity': {
        name: s.identity.name.trim() || 'BurkiBuy',
        address: clean(s.identity.address),
        city: clean(s.identity.city),
        phone: clean(s.identity.phone),
        email: clean(s.identity.email),
        rccm: clean(s.identity.rccm),
        ifu: clean(s.identity.ifu),
        receipt_footer: clean(s.identity.receiptFooter),
        show_whatsapp: s.identity.showWhatsapp,
      },
    },
  })
  if (error) throw new Error(toFrench(error))
}
