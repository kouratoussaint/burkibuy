import type { Card, Cart, CartItem, CartShop, HomeBanner, Menu } from './api'
import { searchPath } from './context'

export function bannerPath(b: HomeBanner): string | null {
  switch (b.link_kind) {
    case 'promo':
      return searchPath({ promo: true })
    case 'newest':
      return searchPath({ tri: 'new' })
    case 'category':
      return b.link_value ? `/produits/${b.link_value}` : null
    case 'product':
      return b.link_value ? `/article/${b.link_value}` : null
    default:
      return null
  }
}

const letterOf = (name: string) => {
  const l = name.normalize('NFD').replace(/[\u0300-\u036f]/g, '').charAt(0).toUpperCase()
  return /[A-Z]/.test(l) ? l : '0-9'
}
export function groupBrands(brands: Menu['brands']): [string, Menu['brands']][] {
  const by = new Map<string, Menu['brands']>()
  for (const b of [...brands].sort((a, z) => a.name.localeCompare(z.name, 'fr'))) by.set(letterOf(b.name), [...(by.get(letterOf(b.name)) ?? []), b])
  return [...by.entries()].sort(([a], [z]) => a.localeCompare(z))
}

/** « Nom Prénom » : le premier mot est le nom, le reste le prénom ; même règle que l'application. */
export function splitName(text: string): { last_name: string | null; first_name: string | null } {
  const w = text.trim().split(/\s+/).filter(Boolean)
  return { last_name: w[0] ?? null, first_name: w.length > 1 ? w.slice(1).join(' ') : null }
}

// ------------------------------------------------------------------------------------------------ Panier

export interface CartGroup {
  shop: CartShop
  items: CartItem[]
}
/** Un groupe par vendeur, dans l'ordre des ajouts : une livraison chacun. */
export function cartGroups(cart: Cart | undefined): CartGroup[] {
  const by = new Map<string, CartGroup>()
  for (const i of cart?.items ?? []) {
    const g = by.get(i.shop.id) ?? { shop: i.shop, items: [] }
    g.items.push(i)
    by.set(i.shop.id, g)
  }
  return [...by.values()]
}
export const itemCount = (items: CartItem[]) => items.reduce((n, i) => n + i.lines.reduce((a, l) => a + l.quantity, 0), 0)
export const lineLabel = (i: CartItem) => i.lines.map((l) => [l.size && `Taille ${l.size}`, l.color_name].filter(Boolean).join(', ')).filter(Boolean).join(' ; ')
/** Prix avant remise d'une ligne, d'après la carte de l'article. */
export function regularOf(item: CartItem, card: Card | undefined): number | null {
  const n = itemCount([item])
  const total = item.quote?.total_fcfa ?? 0
  return card?.on_promo && !card.varies && card.price * n === total ? card.regular * n : null
}

// ------------------------------------------------------------------------------------------------ Retours

export const RETURN_REASONS: Record<string, string> = {
  defective: 'Article défectueux',
  not_conforming: 'Article non conforme (modèle, couleur, taille)',
  size: 'La taille ne convient pas',
}
export const RETURN_WISHES: Record<string, string> = { exchange: 'Échange', refund: 'Remboursement' }
export const RETURN_STATUS: Record<string, string> = { pending: 'en attente de réponse', accepted: 'accepté', rejected: 'refusé', closed: 'terminé' }
