import { describe, expect, it } from 'vitest'
import { countChanges } from './countChanges'
import { findSettings, SETTINGS_INDEX } from './settingsIndex'

const pages = Object.values(import.meta.glob(['./*.tsx', '../shops/MarketSettings.tsx', '../daily/DailySettings.tsx', '../taste/TasteSettings.tsx', '../offers/OffersSettings.tsx'], { query: '?raw', import: 'default', eager: true })).join('\n')

describe('Recherche d’un réglage (lot 3)', () => {
  it('chaque libellé connu existe dans les pages', () => {
    for (const label of Object.values(SETTINGS_INDEX).flat()) expect(pages, label).toContain(label)
  })
  it('sans accents, plusieurs mots', () => {
    expect(findSettings('delai retour')).toContainEqual({ section: 'commandes', label: 'Délai de retour' })
    expect(findSettings('  ')).toEqual([])
    expect(findSettings('introuvable')).toEqual([])
  })
  it('compte les réglages modifiés', () => {
    const a = { x: 1, list: [1, 2], sub: { a: true, b: 'non' } }
    expect(countChanges(a, null)).toBe(0)
    expect(countChanges(a, { ...a })).toBe(0)
    expect(countChanges(a, { x: 2, list: [2, 1], sub: { a: false, b: 'non' } })).toBe(3)
  })
})
