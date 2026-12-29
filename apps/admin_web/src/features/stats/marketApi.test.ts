import { describe, expect, it } from 'vitest'
import { duration, share, watchLine } from './marketApi'

describe('Place de marché (lot C4)', () => {
  it('part en % entière, rien sans base', () => {
    expect(share(58, 100)).toBe(58)
    expect(share(1, 3)).toBe(33)
    expect(share(3, 0)).toBeNull()
  })
  it('délai lisible', () => {
    expect(duration(25)).toBe('25 min')
    expect(duration(100)).toBe('1 h 40')
    expect(duration(120)).toBe('2 h')
    expect(duration(60 * 50)).toBe('2 j 2 h')
  })
  it('à surveiller : raison principale et détail', () => {
    expect(watchLine({ id: 'a', name: 'A', released: 8, cancelled: 3, late: 2, reports: 0 })).toEqual({
      main: 'cancelled',
      text: '3 annulées sur 8 · 2 retards',
    })
    expect(watchLine({ id: 'b', name: 'B', released: 4, cancelled: 0, late: 4, reports: 1 })).toEqual({
      main: 'late',
      text: '4 retards · 1 signalement ouvert',
    })
    expect(watchLine({ id: 'c', name: 'C', released: 0, cancelled: 0, late: 0, reports: 2 }).main).toBe('reports')
  })
})
