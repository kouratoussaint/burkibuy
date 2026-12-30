export const SORTS = {
  relevance: 'Pertinence',
  best: 'Meilleures ventes',
  new: 'Nouveautés',
  rated: 'Mieux notés',
  price_asc: 'Prix croissant',
  price_desc: 'Prix décroissant',
} as const
export type Sort = keyof typeof SORTS
/** Filtres lus dans l'adresse : une recherche se partage et se retrouve avec le bouton Retour. */
export interface Filters {
  q: string
  rayon: string
  marques: string[]
  min: string
  max: string
  note: string
  couleur: string
  tri: Sort
  page: number
  rapide: boolean
  retrait: boolean
  verifiee: boolean
  promo: boolean
  dispo: boolean
}
export const FLAGS = ['rapide', 'retrait', 'verifiee', 'promo', 'dispo'] as const
export function readFilters(p: URLSearchParams): Filters {
  const s = (k: string) => p.get(k)?.trim() ?? ''
  const digits = (k: string) => (/^\d{1,9}$/.test(s(k)) ? s(k) : '')
  const tri = s('tri')
  // « flash » : anciens liens « Ventes flash », devenus « Promo » (B98).
  return {
    q: s('q').slice(0, 100),
    rayon: s('produits'),
    marques: p.getAll('marque').filter(Boolean),
    min: digits('min'),
    max: digits('max'),
    note: /^[1-5]$/.test(s('note')) ? s('note') : '',
    couleur: s('couleur'),
    tri: tri in SORTS ? (tri as Sort) : 'relevance',
    page: Math.max(1, Number(digits('page')) || 1),
    ...(Object.fromEntries(FLAGS.map((k) => [k, s(k) === '1' || (k === 'promo' && s('flash') === '1')])) as Record<(typeof FLAGS)[number], boolean>),
  }
}
export function toQuery(f: Filters, city: string): Record<string, unknown> {
  return {
    city,
    sort: f.tri,
    page: String(f.page),
    ...(f.q ? { q: f.q } : {}),
    ...(f.rayon ? { category: f.rayon } : {}),
    ...(f.marques.length ? { brands: f.marques } : {}),
    ...(f.min ? { min: f.min } : {}),
    ...(f.max ? { max: f.max } : {}),
    ...(f.note ? { rating: f.note } : {}),
    ...(f.couleur ? { color: f.couleur } : {}),
    ...(f.rapide ? { quick: true } : {}),
    ...(f.retrait ? { pickup: true } : {}),
    ...(f.verifiee ? { verified: true } : {}),
    ...(f.promo ? { promo: true } : {}),
    ...(f.dispo ? { stock: true } : {}),
  }
}
export function pageList(page: number, pages: number): (number | null)[] {
  const keep = [1, page - 1, page, page + 1, pages].filter((p, i, l) => p >= 1 && p <= pages && l.indexOf(p) === i).sort((a, b) => a - b)
  return keep.flatMap((p, i) => (i > 0 && p - keep[i - 1]! > 1 ? [null, p] : [p]))
}
