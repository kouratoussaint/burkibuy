import { describe, expect, it } from 'vitest'
import { statsFixture as s } from './fixture'
import { buildReport, defaultGroup, heatGrid, methods, peak, periodRange, statsSchema, trend } from './statsApi'
import { statsSheets } from './statsExport'

describe('Statistiques : calculs', () => {
  it('client sans nom (fiche boutique, invité) : la page s’affiche quand même', () => {
    const raw = { ...s, top_customers: [{ id: 'c1', name: null, orders: 1, amount_fcfa: 5000 }] }
    expect(statsSchema.parse(raw).top_customers?.[0]?.name).toBe('Client sans nom')
  })

  it('périodes', () => {
    const now = new Date(2026, 11, 16)
    expect(periodRange('week', now)).toEqual(['2026-12-10', '2026-12-16'])
    expect(periodRange('calendar', now)).toEqual(['2026-12-01', '2026-12-16'])
    expect(periodRange('lastmonth', now)).toEqual(['2026-11-01', '2026-11-30'])
    expect(periodRange('thisweek', now)).toEqual(['2026-12-14', '2026-12-16'])
    expect(periodRange('year', now)).toEqual(['2026-01-01', '2026-12-16'])
    expect(defaultGroup('2026-12-01', '2026-12-16')).toBe('day')
    expect(defaultGroup('2026-01-01', '2026-12-16')).toBe('month')
  })

  it('évolutions : sens, unité, bonne ou mauvaise nouvelle', () => {
    expect(trend(110, 100)).toEqual({ text: '+10 %', dir: 'up', good: true })
    expect(trend(4, 6, 'pts', true)).toEqual({ text: '−2 pts', dir: 'down', good: true })
    expect(trend(1.6, 2, 'days', true)?.text).toBe('−0,4 j')
    expect(trend(5, 0)).toBeNull()
  })

  it('moyens, heures fortes', () => {
    expect(methods(s).map((m) => [m.label, m.share])).toEqual([
      ['Espèces', 61],
      ['Orange Money', 30],
      ['Moov Money', 9],
    ])
    expect(heatGrid(s)[3]![5]).toBe(3)
    expect(peak(s)).toEqual({ day: 'Samedi', slot: '18 h', orders: 3 })
  })

  it('rapport : phrases construites par règles fixes', () => {
    const r = buildReport(s, 'Ce mois')
    expect(r.headline).toBe('Ce mois : l’encaissé progresse de 10 %.')
    expect(r.strengths[0]).toBe('Encaissé en hausse de 10 % : 66 000 F, soit 73 % du commandé.')
    expect(r.strengths).toContain('Le samedi vers 18 h concentre le plus de commandes.')
    expect(r.strengths).toContain('Tote bag MON MOOD. progresse de 150 %.')
    expect(r.watch[0]).toBe('24 000 F restent à encaisser, dont 5 000 F de commandes déjà remises.')
    expect(r.watch[1]).toBe('3 articles sous leur seuil, dont 1 épuisé.')
    expect(r.brief).toContainEqual(['Meilleur jour', 'Dimanche 13'])
    expect(r.brief).toContainEqual(['Moyen', 'Espèces · 61 %'])
  })

  it('rapport : seuils réglés dans la console (lot F2)', () => {
    const r = buildReport(s, 'Ce mois', { growth: 200, cancel: 10, relaunchDays: 60 })
    expect(r.strengths).not.toContain('Tote bag MON MOOD. progresse de 150 %.')
  })

  it('sans stats.finance : rapport sur les commandes, aucun montant', () => {
    const r = buildReport({ ...s, can_finance: false }, '7 jours')
    expect(r.headline).toBe('7 jours : 2 commandes de plus que la période précédente.')
    expect(JSON.stringify(r)).not.toMatch(/\d F/)
  })

  it('classeur : un onglet par partie, parties choisies', () => {
    expect(statsSheets(s).map((x) => x.title)).toEqual([
      'Chiffres clés',
      'Évolution',
      'Moyens de paiement',
      'Catégories',
      'Articles',
      'Remise et quartiers',
      'Clients',
      'Meilleurs clients',
      'À relancer',
      'Reste à payer',
      'Rapidité et qualité',
      'Jours et heures',
    ])
    expect(statsSheets(s, ['customers']).map((x) => x.title)).toEqual([
      'Clients',
      'Meilleurs clients',
      'À relancer',
      'Reste à payer',
    ])
    expect(statsSheets({ ...s, can_finance: false, by_method: null }, ['methods'])).toEqual([])
  })
})
