import { describe, expect, it } from 'vitest'
import { statsFixture } from './fixture'
import type { Profit, ProfitPeriod } from './profitApi'
import { buildReport, profitTiles } from './statsApi'

const period = (o: Partial<ProfitPeriod>): ProfitPeriod => ({
  sales_fcfa: 318500,
  orders: 38,
  delivery_fees_fcfa: 0,
  items_sales_fcfa: 318500,
  known_sales_fcfa: 302000,
  unknown_sales_fcfa: 16500,
  unknown_pieces: 6,
  pieces: 102,
  cost_fcfa: 171200,
  gross_margin_fcfa: 130800,
  margin_pct: 43.3,
  expenses_fcfa: 58000,
  expenses_count: 6,
  profit_fcfa: 72800,
  commission_fcfa: 0,
  seller_sales_fcfa: 0,
  by_category: [],
  products: [],
  unknown_products: [],
  expenses_by_category: [],
  ...o,
})
const profit = (cur: Partial<ProfitPeriod>, prev: Partial<ProfitPeriod>): Profit => ({
  from: '2026-12-01',
  to: '2026-12-17',
  prev_from: '2026-11-14',
  prev_to: '2026-11-30',
  margin_drop_pts: 5,
  current: period(cur),
  previous: period(prev),
})

describe('Rapport : marge brute et gain de BurkiBuy (P2-B, lot C4)', () => {
  it('deux chiffres clés de plus', () => {
    const t = profitTiles(profit({}, { margin_pct: 41.3, profit_fcfa: 63800 }))
    expect(t.map((x) => x[0])).toEqual(['Marge brute', 'Gain de BurkiBuy'])
    expect(t[0]![1]).toBe('130 800 F · 43,3 %')
    expect(t[0]![2]?.text).toBe('+2 pts')
    expect(t[1]![2]?.text).toBe('+14 %')
    expect(profitTiles(null)).toEqual([])
  })

  it('point fort quand la marge progresse, à surveiller quand elle baisse au-delà du seuil', () => {
    const up = buildReport(statsFixture, 'Ce mois', undefined, profit({}, { margin_pct: 41.3 }))
    expect(up.strengths).toContain('Marge brute en hausse de 2 points.')
    const down = buildReport(statsFixture, 'Ce mois', undefined, profit({ unknown_pieces: 0 }, { margin_pct: 50 }))
    expect(down.watch).toContain('Marge brute en baisse de 6,7 points (43,3 %).')
  })

  it('ventes sans prix d’achat signalées', () => {
    const r = buildReport(statsFixture, 'Ce mois', undefined, profit({}, { margin_pct: 43.3 }))
    expect(r.watch.some((w) => w.startsWith('16 500 F de ventes sans prix d’achat (6 pièces)'))).toBe(true)
  })
})
