import type { Session } from '@supabase/supabase-js'
import { useQuery } from '@tanstack/react-query'
import { createContext, useContext } from 'react'
import { useSession } from '../app/session-context'
import { type Card, type Cart, type Category, getAddresses, getCart, getFavorites, getMenu, getOrders, getPreferences, getProfile, type Menu } from './api'

export interface SiteState {
  menu: Menu
  city: string
  setCity: (city: string) => void
  session: Session | null
  /** Connecté avec un vrai compte (et non une session invitée). */
  member: boolean
  staff: boolean
  /** Administrateur : sans boutique à lui, « Ma boutique » ouvre la boutique officielle dans la console. */
  admin: boolean
  favorites: ReadonlySet<string>
  toggleFavorite: (card: Pick<Card, 'id' | 'name'>) => void
  cart: Cart | undefined
  cartCount: number
  /** Ajout direct quand l'article n'a qu'un choix ; sinon ouvre sa fiche. */
  quickAdd: (card: Card) => void
  adding: string | null
  notify: (text: string, link?: { to: string; label: string }) => void
  /** Propose de se connecter et renvoie false sans compte. */
  needAccount: (reason: string) => boolean
}

/** Boutique officielle, dans la console. */
export const OFFICIAL_SHOP = '/vendeurs?q=BurkiBuy'

export const SiteContext = createContext<SiteState | null>(null)
export function useSite(): SiteState {
  const s = useContext(SiteContext)
  if (!s) throw new Error('useSite hors du site')
  return s
}

export const EMPTY_MENU: Menu = { categories: [], brands: [], settings: {}, loyalty: false, delivery_from: null }
export const useMenu = () => useQuery({ queryKey: ['site', 'menu'], queryFn: getMenu, staleTime: 300_000 })

/** Réglage public, avec sa valeur par défaut si la base ne répond pas. */
export function setting<T extends string | number | boolean>(menu: Menu, key: string, fallback: T): T {
  const v = menu.settings[key]
  return typeof v === typeof fallback ? (v as T) : fallback
}
export const rootCategories = (menu: Menu) => menu.categories.filter((c) => !c.parent_id)
/** Types d'une catégorie ; ceux sans article disparaissent si la console le demande, sauf avec [all] (saisie d'un article). */
export const childrenOf = (menu: Menu, id: string, all = false): Category[] => {
  const empty = all || setting(menu, 'site.empty_types', true)
  return menu.categories.filter((c) => c.parent_id === id && (empty || c.count > 0))
}
export const cities = (menu: Menu): string[] => {
  const v = menu.settings['address.cities']
  const list = Array.isArray(v) ? v.filter((c): c is string => typeof c === 'string') : []
  return list.length ? list : ['Ouagadougou', 'Bobo-Dioulasso']
}
export interface Identity {
  city: string
  phone: string
  email: string
}
export function identity(menu: Menu): Identity {
  const v = menu.settings['shop.identity'] as Record<string, unknown> | undefined
  const s = (k: string, d: string) => (typeof v?.[k] === 'string' && v[k] ? (v[k] as string) : d)
  return {
    city: [s('address', ''), s('city', 'Ouagadougou')].filter(Boolean).join(', '),
    phone: s('phone', '+226 65 25 82 01'),
    email: s('email', 'contact@burkibuy.com'),
  }
}
export function whatsappUrl(menu: Menu, text: string): string {
  const n = setting(menu, 'support.whatsapp_e164', '+22665258201').replace(/\D/g, '')
  return `https://wa.me/${n}?text=${encodeURIComponent(text)}`
}
export interface MobileMoney {
  code: 'orange_money' | 'moov_money'
  label: string
  number: string
  holder: string
  /** Code à composer, avec {numero} et {montant} (réglé dans la console). */
  ussd?: string
}

/** Code prêt à composer pour payer [amount] : un appui ouvre le paiement (comme l'application). */
export function dialCode(m: MobileMoney, amount: number): string | null {
  const t = m.ussd?.trim()
  if (!t) return null
  const digits = m.number.replace(/\D/g, '').replace(/^226(?=\d{8}$)/, '')
  return t.replaceAll('{numero}', digits).replaceAll('{montant}', String(amount))
}
export function mobileMoney(menu: Menu): MobileMoney[] {
  const v = menu.settings['payments.mobile_money'] as Record<string, { enabled?: boolean; number?: string; holder?: string; ussd?: string }> | undefined
  return (['orange_money', 'moov_money'] as const).flatMap((code) => {
    const m = v?.[code]
    return m?.enabled && m.number
      ? [{ code, label: code === 'orange_money' ? 'Orange Money' : 'Moov Money', number: m.number, holder: m.holder || 'BurkiBuy', ussd: m.ussd }]
      : []
  })
}

// ------------------------------------------------------------------------------------------------ Données du compte

export const useCart = (userId: string | undefined) =>
  useQuery({ queryKey: ['site', 'cart', userId], queryFn: getCart, enabled: Boolean(userId), staleTime: 30_000 })
export const useFavorites = (userId: string | undefined, member: boolean) =>
  useQuery({ queryKey: ['site', 'favorites', userId], queryFn: getFavorites, enabled: Boolean(userId) && member, staleTime: 60_000 })
export const usePreferences = (userId: string | undefined, member: boolean) =>
  useQuery({ queryKey: ['site', 'preferences', userId], queryFn: getPreferences, enabled: Boolean(userId) && member, staleTime: 300_000 })
export function useProfile() {
  const { session } = useSession()
  const id = session?.user.id
  return useQuery({ queryKey: ['site', 'profile', id], queryFn: () => getProfile(id!), enabled: Boolean(id), staleTime: 60_000 })
}
export function useAddresses() {
  const { session } = useSession()
  const id = session?.user.id
  return useQuery({ queryKey: ['site', 'addresses', id], queryFn: () => getAddresses(id!), enabled: Boolean(id) })
}
export function useOrders() {
  const { session } = useSession()
  return useQuery({ queryKey: ['site', 'orders', session?.user.id], queryFn: getOrders, enabled: Boolean(session) })
}

// ------------------------------------------------------------------------------------------------ Navigateur

/** Lecture et écriture tolérantes : un navigateur peut refuser le stockage. */
export function readLocal(key: string): string | null {
  try {
    return localStorage.getItem(key)
  } catch {
    return null
  }
}
export function writeLocal(key: string, value: string): void {
  try {
    localStorage.setItem(key, value)
  } catch {
    // Stockage indisponible : le choix vaut pour cette visite.
  }
}
const SEEN = 'bb.vus'
export function recentlySeen(): string[] {
  try {
    const v: unknown = JSON.parse(readLocal(SEEN) ?? '[]')
    return Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string').slice(0, 12) : []
  } catch {
    return []
  }
}
export const markSeen = (id: string) => writeLocal(SEEN, JSON.stringify([id, ...recentlySeen().filter((x) => x !== id)].slice(0, 12)))

/** Adresse de la page de résultats pour des filtres donnés. */
export function searchPath(p: Record<string, string | number | boolean | undefined>): string {
  const q = new URLSearchParams()
  for (const [k, v] of Object.entries(p)) if (v !== undefined && v !== '' && v !== false) q.set(k, v === true ? '1' : String(v))
  return `/recherche?${q.toString()}`
}
