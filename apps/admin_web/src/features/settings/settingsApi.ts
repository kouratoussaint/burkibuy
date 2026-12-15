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
}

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
  }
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
    },
  })
  if (error) throw new Error(toFrench(error))
}
