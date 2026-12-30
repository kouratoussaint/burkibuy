import { heading, leftParts, readDesign, ready, startDesign, toSave } from '../banners/design'
import { type Opening, openState, openSummary, suggestCode } from './options'
import type { Movement, MyShop } from './api'
import { bannerCrop, currentPrice, earnings, moment, monthLabel, monthsSince, moved, movementDetail, movementTitle, moveMatches, orderStepIndex, sellerStatus, shopChanges, signed, since } from './logic'

const now = new Date('2026-12-25T18:34:00Z')

describe('Prix et gain', () => {
  const p = { price_fcfa: 22500, promo_price_fcfa: 18000, promo_starts_at: null, promo_ends_at: null }
  it('la promotion ne compte que pendant ses dates', () => {
    expect(currentPrice(p, now)).toEqual({ price: 18000, old: 22500 })
    expect(currentPrice({ ...p, promo_ends_at: '2026-12-25T00:00:00Z' }, now)).toEqual({ price: 22500, old: null })
    expect(currentPrice({ ...p, promo_starts_at: '2026-12-26T00:00:00Z' }, now)).toEqual({ price: 22500, old: null })
    expect(currentPrice({ ...p, price_fcfa: null }, now)).toEqual({ price: null, old: null })
  })
  it('commission arrondie comme la base', () => {
    expect(earnings(18000, 5)).toEqual({ fee: 900, gain: 17100 })
    expect(earnings(1990, 7.5)).toEqual({ fee: 149, gain: 1841 })
    expect(earnings(5000, null)).toEqual({ fee: 0, gain: 5000 })
  })
})

describe('Temps', () => {
  it('depuis', () => {
    expect(since('2026-12-25T18:33:50Z', now)).toBe('1 min')
    expect(since('2026-12-25T17:14:00Z', now)).toBe('1 h 20')
    expect(since('2026-12-23T18:00:00Z', now)).toBe('2 jours')
  })
  it('échéance', () => {
    expect(moment('2026-12-25T23:14:00Z', now)).toBe('23:14')
    expect(moment('2026-12-26T01:32:00Z', now)).toBe('demain à 01:32')
  })
  it('mois au choix, de maintenant à l’ouverture', () => {
    expect(monthsSince('2026-10-03T10:00:00Z', now)).toEqual(['2026-12-01', '2026-11-01', '2026-10-01'])
    expect(monthsSince('2026-12-25T10:15:00Z', now)).toEqual(['2026-12-01'])
    expect(monthsSince('2020-01-01T00:00:00Z', now)).toHaveLength(24)
    expect(monthLabel('2026-12-01')).toBe('Décembre 2026')
  })
})

describe('Commande', () => {
  it('étape en cours selon la remise', () => {
    expect(orderStepIndex({ fulfillment: 'delivery', status: 'received' })).toBe(0)
    expect(orderStepIndex({ fulfillment: 'delivery', status: 'out_for_delivery' })).toBe(3)
    expect(orderStepIndex({ fulfillment: 'delivery', status: 'closed' })).toBe(5)
    expect(orderStepIndex({ fulfillment: 'pickup', status: 'collected' })).toBe(4)
    expect(orderStepIndex({ fulfillment: 'delivery', status: 'cancelled' })).toBeNull()
  })
  it('mots du vendeur', () => {
    expect(sellerStatus('approved').label).toBe('À préparer')
    expect(sellerStatus('cancelled')).toEqual({ label: 'Annulée', tone: 'bad' })
  })
})

describe('Argent', () => {
  const m = { id: 1, kind: 'order', amount_fcfa: -900, cash_fcfa: 19000, commission_fcfa: 900, created_at: '2026-12-24T11:20:00Z', order_id: 'o', order_number: 'BB-000201', payout_number: null, available_at: null, held_by_return: false } as Movement
  it('un mouvement porte le nom de l’article, sa nature et sa date (lot 4)', () => {
    expect(movementTitle({ ...m, title: 'Ballon de football' })).toBe('Ballon de football')
    expect(movementTitle(m)).toBe('BB-000201')
    expect(movementDetail(m)).toBe('Vente en espèces, 24/12/2026 à 11:20')
    expect(movementDetail({ ...m, cash_fcfa: 0 })).toBe('Vente, 24/12/2026 à 11:20')
    expect(movementTitle({ ...m, kind: 'payout', payout_method: 'moov_money' })).toBe('Retrait sur Moov Money')
    expect(signed(m.amount_fcfa)).toBe('−900\u00a0F')
  })
  it('filtres des mouvements (lot 4)', () => {
    const wait = { ...m, available_at: '2026-12-31T10:00:00Z' }
    expect(moveMatches('pending', wait)).toBe(true)
    expect(moveMatches('pending', m)).toBe(false)
    expect(moveMatches('sales', wait)).toBe(true)
    expect(moveMatches('payouts', { ...m, kind: 'payout_back' })).toBe(true)
    expect(moveMatches('returns', m)).toBe(false)
  })
})

describe('Horaires (lot 4)', () => {
  const week: [string, string] = ['08:00', '19:00']
  const o: Opening = { 1: week, 2: week, 3: week, 4: week, 5: week, 6: ['08:30', '13:00'], 7: null }
  const at = (iso: string) => openState(o, [{ date: '2027-01-01', label: 'Nouvel An' }], new Date(iso))
  it('état du moment', () => {
    expect(at('2026-12-30T10:00:00Z')).toEqual({ open: true, label: 'Ouverte, ferme à 19 h' })
    expect(at('2026-12-30T20:00:00Z')?.label).toBe('Fermée, ouvre demain à 8 h')
    expect(at('2026-12-31T20:00:00Z')?.label).toBe('Fermée, ouvre samedi à 8 h 30')
    expect(at('2027-01-02T14:00:00Z')?.label).toBe('Fermée, ouvre lundi à 8 h')
    expect(openState(null)).toBeNull()
    expect(openState({}, [])?.label).toBe('Fermée')
  })
  it('résumé de la semaine', () => {
    expect(openSummary(o)).toBe('Lundi à vendredi, 8 h à 19 h ; samedi, 8 h 30 à 13 h')
    expect(openSummary({})).toBe('Fermée')
  })
})

describe('Codes et bannières (lot 4)', () => {
  it('code proposé à partir du nom', () => {
    expect(suggestCode('Awa Mode')).toMatch(/^AWAMODE-[A-Z2-9]{4}$/)
    expect(suggestCode('é')).toMatch(/^PROMO-/)
  })
  it('bannière : prête, enregistrée sans les noms ni les photos', () => {
    const d = startDesign('star')
    expect(ready(d)).toBe(false)
    const full = { ...d, product_ids: ['p1'], products: [{ id: 'p1', name: 'Robe', thumb: null, price: 9000 }], title: '  ' }
    expect(ready(full)).toBe(true)
    expect(heading({ ...full, title: null })).toBe('Robe')
    expect(toSave(full)).toEqual({ template: 'star', color: 'green', product_ids: ['p1'], link: 'product' })
    expect(readDesign({ template: 'inconnu' })).toBeNull()
    expect(leftParts('2026-12-31T12:30:00Z', Date.parse('2026-12-29T10:00:00Z'))).toEqual({ jours: 2, h: 2, min: 30 })
    expect(leftParts('2026-12-01T00:00:00Z', Date.parse('2026-12-29T10:00:00Z'))).toBeNull()
  })
})

describe('Réglages et photos', () => {
  const shop = { name: 'Awa Mode', description: null, city: 'Bobo-Dioulasso', district: null, pickup_enabled: false, whatsapp: '+22670000001', return_days: null } as MyShop
  const same = { name: 'Awa Mode', description: '', city: 'Bobo-Dioulasso', district: '', pickup: false, whatsapp: '+22670000001', returnDays: null }
  it('n’envoie que ce qui change', () => {
    expect(shopChanges(shop, same)).toEqual({})
    expect(shopChanges(shop, { ...same, pickup: true, returnDays: 10 })).toEqual({ pickup_enabled: true, return_days: 10 })
  })
  it('déplace une photo', () => {
    expect(moved(['a', 'b', 'c'], 2, 0)).toEqual(['c', 'a', 'b'])
    expect(moved(['a'], 0, 3)).toEqual(['a'])
  })
})

describe('Bannière', () => {
  it('cadre trois fois plus large que haut, toujours dans l’image', () => {
    for (const [w, h] of [[1600, 1000], [4000, 500], [900, 1600]] as const)
      for (const zoom of [1, 2.5])
        for (const center of [{ x: 0.5, y: 0.5 }, { x: -1, y: 2 }]) {
          const c = bannerCrop(w, h, zoom, center)
          expect((c.w * w) / (c.h * h)).toBeCloseTo(3, 5)
          expect(c.x >= 0 && c.y >= 0 && c.x + c.w <= 1.0001 && c.y + c.h <= 1.0001).toBe(true)
        }
  })
})
