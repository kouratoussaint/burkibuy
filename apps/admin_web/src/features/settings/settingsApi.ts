import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Paramètres de la boutique (lot 8.1), lus et enregistrés par RPC avec contrôles côté serveur (settings.manage). */
export type CancelRule = 'none' | 'received' | 'approved'

export interface ShopSettings {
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
}

export const DEFAULT_SHARE_MESSAGE = 'Regarde « {nom} » sur MON MOOD. : {prix}. {lien}'
export const DEFAULT_APP_URL = 'https://play.google.com/store/apps/details?id=com.fasosoft.monmood'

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
    prefix: typeof v['orders.number_prefix'] === 'string' ? (v['orders.number_prefix'] as string) : 'MM-',
    digits: typeof v['orders.number_digits'] === 'number' ? (v['orders.number_digits'] as number) : 6,
    cities: Array.isArray(v['address.cities']) ? (v['address.cities'] as string[]) : [],
    discountAsAmount: v['shop.discount_as_amount'] !== false,
    salesMin: typeof v['shop.sales_badge_min'] === 'number' ? String(v['shop.sales_badge_min']) : '10',
    salesOnCards: v['shop.sales_badge_cards'] !== false,
    salesOnProduct: v['shop.sales_badge_product'] !== false,
    shareMessage: typeof v['share.message'] === 'string' ? (v['share.message'] as string) : DEFAULT_SHARE_MESSAGE,
    appUrl: typeof v['share.app_url'] === 'string' ? (v['share.app_url'] as string) : '',
    limitToStock: v['orders.limit_qty_to_stock'] !== false,
    maxQty: typeof v['orders.max_qty_per_item'] === 'number' ? String(v['orders.max_qty_per_item']) : '0',
    lowStockNote: v['product.low_stock_note'] !== false,
  }
}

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
  const { error } = await supabase.rpc('admin_update_settings', {
    p_values: {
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
    },
  })
  if (error) throw new Error(toFrench(error))
}
