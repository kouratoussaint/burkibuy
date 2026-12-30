import type { SiteIconName } from '../site/SiteIcon'

/** Modèles de bannières (lot 4) : huit pour l'accueil de BurkiBuy, cinq pour une boutique. Mêmes données que l'application. */
export const TEMPLATES = {
  promo: { label: 'Promo', color: 'yellow', group: 'vendre' },
  new: { label: 'Nouveautés', color: 'mint', group: 'vendre' },
  star: { label: 'Article vedette', color: 'green', group: 'vendre' },
  holiday: { label: 'Fêtes', color: 'red', group: 'fetes' },
  delivery: { label: 'Livraison', color: 'blue', group: 'informer' },
  shop: { label: 'Boutique du moment', color: 'white', group: 'vendre' },
  category: { label: 'Catégorie', color: 'sand', group: 'vendre' },
  notice: { label: 'Annonce', color: 'ink', group: 'informer' },
} as const
export type Template = keyof typeof TEMPLATES
export const SELLER_TEMPLATES: Template[] = ['promo', 'new', 'star', 'holiday', 'notice']

export const COLORS = {
  yellow: { label: 'Jaune', bg: '#edc307', ink: '#14361a', accent: '#14361a', btn: '#ffffff' },
  green: { label: 'Vert', bg: '#14361a', ink: '#ffffff', accent: '#ffe15a', btn: '#111827' },
  red: { label: 'Rouge', bg: '#8f1d1d', ink: '#ffffff', accent: '#ffe15a', btn: '#111827' },
  blue: { label: 'Bleu', bg: '#dbeafe', ink: '#1e3a8a', accent: '#1e3a8a', btn: '#ffffff' },
  sand: { label: 'Sable', bg: '#fde9d9', ink: '#7c2d12', accent: '#7c2d12', btn: '#ffffff' },
  white: { label: 'Blanc', bg: '#ffffff', ink: '#111827', accent: '#306e35', btn: '#ffffff' },
  mint: { label: 'Vert clair', bg: '#e2efe3', ink: '#14361a', accent: '#306e35', btn: '#ffffff' },
  ink: { label: 'Noir', bg: '#111827', ink: '#ffffff', accent: '#ffe15a', btn: '#111827' },
} as const
export type BannerColor = keyof typeof COLORS

export const OCCASIONS: Record<string, { label: string; title: string; icon: SiteIconName }> = {
  year_end: { label: 'Fin d’année', title: 'Joyeuses fêtes', icon: 'gift' },
  tabaski: { label: 'Tabaski', title: 'Bonne fête de Tabaski', icon: 'mosque' },
  ramadan: { label: 'Ramadan', title: 'Bon Ramadan', icon: 'moon' },
  women: { label: '8 mars', title: 'Bonne fête du 8 mars', icon: 'flower' },
  school: { label: 'Rentrée', title: 'C’est la rentrée', icon: 'backpack' },
}

export interface BannerProduct {
  id: string
  slug?: string
  name: string
  thumb: string | null
  price: number | null
}
export interface BannerShop {
  id: string
  name: string
  logo_path: string | null
  rating: number | null
  reviews: number
}
export interface Design {
  template: Template
  title?: string | null
  text?: string | null
  button?: string | null
  color: BannerColor
  occasion?: string | null
  percent?: number | null
  ends_at?: string | null
  product_ids: string[]
  shop_id?: string | null
  link?: string | null
  products?: BannerProduct[]
  shop?: BannerShop | null
}

export function startDesign(template: Template): Design {
  const d: Design = { template, color: TEMPLATES[template].color, product_ids: [], products: [], link: 'none' }
  switch (template) {
    case 'promo':
      return { ...d, percent: 20, text: 'sur une sélection d’articles', link: 'promo' }
    case 'new':
      return { ...d, title: 'Nouveautés de la semaine', button: 'Découvrir', link: 'newest' }
    case 'star':
      return { ...d, link: 'product' }
    case 'holiday':
      return { ...d, occasion: 'year_end', title: OCCASIONS.year_end!.title, text: 'Trouvez vos cadeaux ici', button: 'Choisir un cadeau', link: 'newest' }
    case 'delivery':
      return { ...d, title: 'Livré vite chez vous', button: 'Commander' }
    case 'shop':
      return { ...d, button: 'Voir la boutique' }
    case 'category':
      return { ...d, button: 'Voir la catégorie' }
    default:
      return d
  }
}

/** Bannière d'un modèle connu, ou null : une version plus récente peut en ajouter. */
export const readDesign = (v: unknown): Design | null => {
  if (!v || typeof v !== 'object' || !((v as Design).template in TEMPLATES)) return null
  const d = v as Design
  return { ...d, color: d.color in COLORS ? d.color : TEMPLATES[d.template].color, product_ids: d.product_ids ?? [], products: d.products ?? [] }
}

/** Titre toujours rempli : lecteurs d'écran et anciennes versions de l'application. */
export function heading(d: Design): string {
  switch (d.template) {
    case 'promo':
      return `−${d.percent ?? 0} %`
    case 'star':
      return d.title || d.products?.[0]?.name || 'Article vedette'
    case 'shop':
      return d.shop?.name ?? 'Boutique du moment'
    default:
      return d.title || TEMPLATES[d.template].label
  }
}

/** Ce que l'on enregistre : sans les noms, prix et photos, relus par la base. */
export function toSave(d: Design): Record<string, unknown> {
  const { products: _p, shop: _s, ...rest } = d
  return Object.fromEntries(
    Object.entries({ ...rest, title: d.title?.trim(), text: d.text?.trim(), button: d.button?.trim(), occasion: d.template === 'holiday' ? d.occasion : null, shop_id: d.template === 'shop' ? d.shop_id : null }).filter(([, v]) => v != null && v !== ''),
  )
}
export const maxProducts = (t: Template) => (t === 'new' || t === 'shop' ? 3 : t === 'delivery' || t === 'notice' ? 0 : 1)
export function ready(d: Design): boolean {
  if (d.template === 'promo') return (d.percent ?? 0) >= 1 && (d.percent ?? 0) <= 90
  if (d.template === 'star') return d.product_ids.length === 1
  if (d.template === 'shop') return Boolean(d.shop_id)
  return d.template === 'new' || Boolean(d.title?.trim())
}

/** Champ date et heure : l'heure du Burkina Faso est l'heure universelle. */
export const toLocalInput = (iso: string | null | undefined) => (iso ? new Date(iso).toISOString().slice(0, 16) : '')
export const fromLocalInput = (v: string) => (v ? `${v}:00Z` : null)

export function leftParts(until: string, now = Date.now()): { jours: number; h: number; min: number } | null {
  const min = Math.floor((new Date(until).getTime() - now) / 60_000)
  return min < 0 ? null : { jours: Math.floor(min / 1440), h: Math.floor(min / 60) % 24, min: min % 60 }
}
