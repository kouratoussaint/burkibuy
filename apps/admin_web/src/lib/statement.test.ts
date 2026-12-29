import { describe, expect, it } from 'vitest'
import type { Statement } from '../features/shops/shopsApi'
import { monthLabel, monthMovement, statementFilename, statementLines } from './statement'

const base: Statement = {
  month: '2026-11-01',
  to: '2026-11-30',
  issued_on: '2026-12-01',
  complete: true,
  shop: { name: 'Awa Mode', city: 'Ouagadougou', district: 'Gounghin', owner: 'Ouédraogo Awa', phone: '+22670123456' },
  totals: {
    orders: 11,
    sales_fcfa: 86500,
    delivery_fcfa: 6000,
    commission_fcfa: 4325,
    cash_fcfa: 18000,
    returns_fcfa: 0,
    payouts_fcfa: 60000,
    settlements_fcfa: 0,
    corrections_fcfa: 0,
  },
  balance_fcfa: 12675,
  available_fcfa: 12675,
  debt_fcfa: 0,
  orders: [],
  payouts: [],
}

describe('Relevé mensuel (lot C3)', () => {
  it('le solde du début du mois plus les mouvements donne le solde de fin de mois', () => {
    expect(monthMovement(base)).toBe(86500 + 6000 - 4325 - 18000 - 60000)
    const lines = statementLines(base)
    expect(lines[0]).toEqual({ label: 'Solde au 01/11/2026', amount: 2500 })
    expect(lines.reduce((a, l) => (l.total ? a : a + l.amount), 0)).toBe(12675)
    expect(lines.at(-1)).toEqual({ label: 'Argent du vendeur au 30/11/2026', amount: 12675, total: true })
    expect(lines.map((l) => l.label)).not.toContain('Retours remboursés')
  })

  it('une somme due finit le relevé ; retours et règlements apparaissent quand il y en a', () => {
    const lines = statementLines({ ...base, balance_fcfa: -4000, totals: { ...base.totals, returns_fcfa: -5000, settlements_fcfa: 3000 } })
    expect(lines.at(-1)).toEqual({ label: 'Somme due à BurkiBuy au 30/11/2026', amount: 4000, total: true })
    expect(lines.map((l) => l.label)).toEqual(expect.arrayContaining(['Retours remboursés', 'Sommes dues réglées à BurkiBuy']))
  })

  it('libellés et nom du fichier', () => {
    expect(monthLabel('2026-02-01')).toBe('février 2026')
    expect(statementFilename(base)).toBe('burkibuy-releve-awa-mode-2026-11')
  })
})
