import { useQuery } from '@tanstack/react-query'
import { supabase } from './supabase'

/** Coordonnées publiques de BurkiBuy (Paramètres › Identité) ; valeurs de départ en attendant la base (B26). */
export interface ShopContact {
  name: string
  place: string
  phone: string
  email: string
}

export const DEFAULT_CONTACT: ShopContact = {
  name: 'BurkiBuy',
  place: 'Ouagadougou',
  phone: '+226 65 25 82 01',
  email: 'contact@burkibuy.com',
}

export async function getShopContact(): Promise<ShopContact> {
  const { data, error } = await supabase.from('app_settings').select('value').eq('key', 'shop.identity').maybeSingle()
  const v = data?.value as Record<string, unknown> | null | undefined
  if (error || !v || typeof v !== 'object') return DEFAULT_CONTACT
  const s = (k: string) => (typeof v[k] === 'string' ? (v[k] as string).trim() : '')
  return {
    name: s('name') || 'BurkiBuy',
    place: [s('address'), s('city')].filter(Boolean).join(', '),
    phone: s('phone'),
    email: s('email'),
  }
}

export function useShopContact(): ShopContact {
  const q = useQuery({ queryKey: ['settings', 'contact'], queryFn: getShopContact, staleTime: 300_000 })
  return q.data ?? DEFAULT_CONTACT
}
