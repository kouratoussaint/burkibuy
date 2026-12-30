import type { Brand, Card, Cart, CartItem, OrderSummary, Variant } from './api'
import { splitPlace } from './api'
import { pageList, readFilters, toQuery } from './filters'
import {
  arrivalDay,
  arrivalLabel,
  discountPercent,
  groupOrders,
  isDark,
  isToPay,
  leadHours,
  localPhone,
  overallStatus,
  stepIndex,
  toE164,
} from './format'
import { bannerPath, cartGroups, groupBrands, regularOf, splitName } from './logic'
import { colorsOf, pickVariant, sizesOf } from './variants'
import { quickLabel } from './rules'

const S = { 'delivery.lead_hours': { Ouagadougou: 6 }, 'delivery.default_lead_hours': 24 }

describe('Délais de livraison', () => {
  const at = (h: number, m = 0) => new Date(Date.UTC(2026, 11, 25, h, m))
  it('même règle que le serveur : le délai de la ville seulement si le vendeur y est', () => {
    expect(leadHours(S, 'Ouagadougou', 'ouagadougou ')).toBe(6)
    expect(leadHours(S, 'Ouagadougou', 'Bobo-Dioulasso')).toBe(24)
    expect(leadHours(S, 'Bobo-Dioulasso', 'Bobo-Dioulasso')).toBe(24)
  })
  it('jour et heure d’arrivée, à l’heure du Burkina Faso', () => {
    expect(arrivalLabel(6, at(17, 32))).toBe('Aujourd’hui avant 23:45')
    expect(arrivalLabel(6, at(18, 5))).toBe('Demain')
    expect(arrivalDay(24, at(9))).toBe('demain')
    expect(arrivalDay(48, at(9))).toBe('dans 2 jours')
  })
  it('raccourci de livraison rapide : jamais de promesse impossible', () => {
    expect(quickLabel(S, 'Ouagadougou', at(10))).toBe('Livré aujourd’hui')
    expect(quickLabel(S, 'Ouagadougou', at(20))).toBe('Livré en 6 h')
    expect(quickLabel(S, 'Banfora', at(10))).toBeNull()
    expect(quickLabel({ ...S, 'orders.delivery_enabled': false }, 'Ouagadougou', at(10))).toBeNull()
  })
})

describe('Saisies', () => {
  it('numéros du Burkina Faso', () => {
    expect(toE164('70 00 00 00')).toBe('+22670000000')
    expect(toE164('+226 70000000')).toBe('+22670000000')
    expect(toE164('0022670000000')).toBe('+22670000000')
    expect(toE164('7000000')).toBeNull()
    expect(localPhone('+226 65 25 82 01')).toBe('65 25 82 01')
  })
  it('nom et adresse', () => {
    expect(splitName(' Zongo  Awa Marie ')).toEqual({ last_name: 'Zongo', first_name: 'Awa Marie' })
    expect(splitName('')).toEqual({ last_name: null, first_name: null })
    expect(splitPlace('Gounghin, près de la pharmacie, porte bleue')).toEqual({ district: 'Gounghin', landmark: 'près de la pharmacie, porte bleue' })
    expect(splitPlace('Gounghin')).toEqual({ district: 'Gounghin', landmark: null })
  })
})

describe('Filtres dans l’adresse', () => {
  it('lit, nettoie et transmet au serveur', () => {
    const f = readFilters(new URLSearchParams('q= robe &marque=faabo&marque=zindo&max=25000&min=abc&note=9&tri=pirate&page=-2&rapide=1&promo=oui'))
    expect(f).toMatchObject({ q: 'robe', marques: ['faabo', 'zindo'], min: '', max: '25000', note: '', tri: 'relevance', page: 1, rapide: true, promo: false })
    expect(toQuery(f, 'Ouagadougou')).toEqual({ city: 'Ouagadougou', sort: 'relevance', page: '1', q: 'robe', brands: ['faabo', 'zindo'], max: '25000', quick: true })
  })
  it('pages : la première, la dernière et les voisines', () => {
    expect(pageList(1, 3)).toEqual([1, 2, 3])
    expect(pageList(6, 12)).toEqual([1, null, 5, 6, 7, null, 12])
  })
})

describe('Fiche article', () => {
  const v = (id: string, color: string | null, size: string | null, available = true): Variant => ({ id, color, size, available, hex: null, material: null, regular: 1000, price: 1000 })
  it('demande une taille quand il y en a', () => {
    const list = [v('a', 'Noir', '41'), v('b', 'noir', '42'), v('c', 'Blanc', '42', false)]
    expect(colorsOf(list).map((x) => x.color)).toEqual(['Noir', 'Blanc'])
    expect(sizesOf(list)).toEqual(['41', '42'])
    expect(pickVariant(list, 'Noir', null)).toBeNull()
    expect(pickVariant(list, 'Noir', '42')?.id).toBe('b')
  })
  it('un article simple est choisi d’office', () => {
    expect(pickVariant([v('x', null, null)], null, null)?.id).toBe('x')
  })
  it('remise', () => {
    expect(discountPercent(24500, 32000)).toBe(23)
    expect(discountPercent(1000, 1000)).toBe(0)
  })
})

describe('Panier et commandes', () => {
  const item = (id: string, shop: string, total: number, quantity = 1) =>
    ({ id, product_id: id, title: id, error: null, quote: { total_fcfa: total }, lines: [{ variant_id: id, quantity, size: null, color_name: null }], shop: { id: shop, name: shop } }) as unknown as CartItem
  it('un groupe par vendeur', () => {
    const cart = { items: [item('a', 'X', 10), item('b', 'Y', 20), item('c', 'X', 30)], total_fcfa: 60, complete: true } as Cart
    expect(cartGroups(cart).map((g) => [g.shop.id, g.items.length])).toEqual([
      ['X', 2],
      ['Y', 1],
    ])
    expect(cartGroups(undefined)).toEqual([])
  })
  it('l’ancien prix ne s’affiche que s’il correspond à ce que le serveur a compté', () => {
    const card = { on_promo: true, varies: false, price: 24500, regular: 32000 } as Card
    expect(regularOf(item('a', 'X', 49000, 2), card)).toBe(64000)
    expect(regularOf(item('a', 'X', 64000, 2), card)).toBeNull()
    expect(regularOf(item('a', 'X', 49000, 2), undefined)).toBeNull()
  })
  const order = (o: Partial<OrderSummary>) =>
    ({ id: 'o1', group_id: 'g1', group_number: 'BB-1', part: 1, status: 'received', total_fcfa: 100, paid_fcfa: 0, thumbs: [], shop_name: null, reviewed: false, proof_pending: false, created_at: '', ...o }) as OrderSummary
  it('réunit les parts, sans compter celles qui sont annulées', () => {
    const [g] = groupOrders([order({ id: 'o2', part: 2, status: 'cancelled', shop_name: 'Awa Mode' }), order({ id: 'o1', shop_name: 'Kadi Sport' })])
    expect(g).toMatchObject({ id: 'o1', number: 'BB-1', shops: 'Kadi Sport et Awa Mode', total: 100 })
    expect(overallStatus(g!.statuses)).toBe('received')
    expect(isToPay(g!)).toBe(true)
  })
  it('état d’ensemble : la part la moins avancée', () => {
    expect(overallStatus(['delivered', 'out_for_delivery'])).toBe('out_for_delivery')
    expect(overallStatus(['cancelled', 'cancelled'])).toBe('cancelled')
    expect(['received', 'approved', 'ready', 'out_for_delivery', 'closed', 'cancelled'].map(stepIndex)).toEqual([0, 1, 1, 2, 3, null])
  })
})

describe('Accueil et marques', () => {
  it('liens des bannières', () => {
    const b = { id: '1', title: '', subtitle: null, image_path: null, background: '#306E35', link_kind: 'category', link_value: 'mode' } as const
    expect(bannerPath(b)).toBe('/produits/mode')
    expect(bannerPath({ ...b, link_value: null })).toBeNull()
    expect(bannerPath({ ...b, link_kind: 'promo' })).toBe('/recherche?promo=1')
  })
  it('texte clair sur une bannière foncée, foncé sur une claire', () => {
    expect(isDark('#306E35')).toBe(true)
    expect(isDark('#EDC307')).toBe(false)
  })
  it('marques par lettre, accents compris', () => {
    const b = (name: string) => ({ name, slug: name, logo_path: null, count: 1, categories: [] }) as Brand
    expect(groupBrands([b('Zindo'), b('Élan'), b('3M'), b('Etna')]).map(([l, x]) => [l, x.map((y) => y.name)])).toEqual([
      ['0-9', ['3M']],
      ['E', ['Élan', 'Etna']],
      ['Z', ['Zindo']],
    ])
  })
})
