import { useQuery } from '@tanstack/react-query'
import { supabase } from './supabase'

/** Réglages publics de la boutique lus par la console hors de la page Paramètres (lot F2). */
export interface PublicSettings {
  sizes: string[]
  palette: string[]
  loyalMin: number
  relaunchDays: number
  growthThreshold: number
  cancelThreshold: number
}

export const DEFAULT_PUBLIC_SETTINGS: PublicSettings = {
  sizes: ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'],
  palette: [],
  loyalMin: 2,
  relaunchDays: 60,
  growthThreshold: 10,
  cancelThreshold: 10,
}

const KEYS = [
  'catalog.sizes',
  'catalog.color_palette',
  'customers.loyal_min_orders',
  'customers.relaunch_days',
  'stats.growth_threshold',
  'stats.cancel_threshold',
]

export async function getPublicSettings(): Promise<PublicSettings> {
  const { data, error } = await supabase.from('app_settings').select('key, value').in('key', KEYS)
  if (error) return DEFAULT_PUBLIC_SETTINGS
  const v = Object.fromEntries((data ?? []).map((r) => [r.key as string, r.value as unknown]))
  const n = (k: string, d: number) => (typeof v[k] === 'number' ? (v[k] as number) : d)
  const l = (k: string, d: string[]) =>
    Array.isArray(v[k]) ? (v[k] as unknown[]).filter((x): x is string => typeof x === 'string') : d
  return {
    sizes: l('catalog.sizes', DEFAULT_PUBLIC_SETTINGS.sizes),
    palette: l('catalog.color_palette', []),
    loyalMin: n('customers.loyal_min_orders', 2),
    relaunchDays: n('customers.relaunch_days', 60),
    growthThreshold: n('stats.growth_threshold', 10),
    cancelThreshold: n('stats.cancel_threshold', 10),
  }
}

/** Réglages publics ; valeurs par défaut pendant le chargement ou en cas d'erreur. */
export function usePublicSettings(): PublicSettings {
  const q = useQuery({ queryKey: ['settings', 'public'], queryFn: getPublicSettings, staleTime: 60_000 })
  return q.data ?? DEFAULT_PUBLIC_SETTINGS
}
