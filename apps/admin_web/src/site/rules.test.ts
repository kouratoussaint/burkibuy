import { describe, expect, it } from 'vitest'
import { arrivalHours, currentNotice, maintenance, missingFree, missingMin, quickLabel, serviceHours, shareDiscount } from './rules'

const week = { '1': ['08:00', '19:00'], '2': ['08:00', '19:00'], '3': ['08:00', '19:00'], '4': ['08:00', '19:00'], '5': ['08:00', '19:00'], '6': ['08:00', '17:00'] }
const saturday = new Date('2027-01-09T16:00:00Z')

describe('Règles du lot 5', () => {
  it('heures de service : samedi 16 h + 6 h donne lundi 13 h, comme le serveur', () => {
    const at = (s: Record<string, unknown>) => new Date(saturday.getTime() + serviceHours(s, 6, saturday) * 3_600_000).toISOString()
    expect(at({})).toBe('2027-01-09T22:00:00.000Z')
    expect(at({ 'delivery.service_hours': week })).toBe('2027-01-11T13:00:00.000Z')
    expect(at({ 'delivery.service_hours': week, 'delivery.holidays': [{ date: '2027-01-11' }] })).toBe('2027-01-12T13:00:00.000Z')
  })
  it('raccourci rapide et délai suivent ces heures', () => {
    const s = { 'delivery.lead_hours': { Ouagadougou: 6 }, 'delivery.default_lead_hours': 24, 'delivery.service_hours': week }
    expect(quickLabel(s, 'Ouagadougou', saturday)).toBe('Livré dans 2 jours')
    expect(quickLabel(s, 'Ouagadougou', new Date('2027-01-11T09:00:00Z'))).toBe('Livré aujourd’hui')
    expect(arrivalHours(s, 'Ouagadougou', 'Ouagadougou', saturday)).toBe(45)
  })
  it('bandeau entre ses deux dates', () => {
    const n = { on: true, text: 'Fêtes', from: '2027-01-09T08:00:00Z', to: '2027-01-10T08:00:00Z', color: 'red', link: 'promo' }
    expect(currentNotice({ 'app.notice': n }, saturday)).toEqual({ text: 'Fêtes', color: 'red', link: 'promo' })
    expect(currentNotice({ 'app.notice': n }, new Date('2027-01-10T08:00:00Z'))).toBeNull()
    expect(currentNotice({ 'app.notice': { ...n, on: false } }, saturday)).toBeNull()
    expect(currentNotice({}, saturday)).toBeNull()
  })
  it('maintenance', () => {
    expect(maintenance({})).toBeNull()
    expect(maintenance({ 'app.maintenance': { on: true, message: "BurkiBuy s'améliore. De retour ce soir." } })?.message).toBe('De retour ce soir.')
    expect(maintenance({ 'app.maintenance': { on: true, message: '' } })).toEqual({ message: 'Nous revenons très vite.', until: null })
  })
  it('livraison offerte et minimum', () => {
    const rules = { min_shop: 2000, free_min: 25000, free_cities: ['Ouagadougou'] }
    expect(missingMin(rules, 1500)).toBe(500)
    expect(missingMin(undefined, 1500)).toBe(0)
    expect(missingFree(rules, 'ouagadougou', 12500)).toBe(12500)
    expect(missingFree(rules, 'Ouagadougou', 26000)).toBe(0)
    expect(missingFree(rules, 'Koudougou', 26000)).toBeNull()
    expect(missingFree({ ...rules, free_cities: [] }, 'Koudougou', 5000)).toBe(20000)
    // Rien de commandable (boutique en pause) : ni minimum ni livraison offerte à compléter.
    expect(missingMin(rules, 0)).toBe(0)
    expect(missingFree(rules, 'Ouagadougou', 0)).toBeNull()
    expect(missingFree({ ...rules, free_min: null }, 'Ouagadougou', 0)).toBeNull()
  })
  it('partage de la remise sans perdre un franc', () => {
    expect(shareDiscount([10000, 10000, 10000], 1000, null)).toEqual([333, 333, 334])
    expect(shareDiscount([10000, 5000], 1000, 1)).toEqual([0, 1000])
  })
})
