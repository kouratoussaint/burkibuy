import { describe, expect, it } from 'vitest'
import { dayToInstant, instantToDay, parseFcfa } from './api'

describe('Prix des articles (lot 7.1)', () => {
  it('saisie en FCFA', () => {
    expect(parseFcfa('5 000')).toBe(5000)
    expect(parseFcfa('5 000')).toBe(5000)
    expect(parseFcfa('')).toBeNull()
    expect(parseFcfa('abc')).toBeNaN()
  })

  it('dates de promotion : la fin inclut le jour choisi', () => {
    const start = dayToInstant('2026-12-20', false)!
    const end = dayToInstant('2026-12-31', true)!
    expect(new Date(end).getTime() - new Date(dayToInstant('2026-12-31', false)!).getTime()).toBe(24 * 3600 * 1000)
    expect(instantToDay(start, false)).toBe('2026-12-20')
    expect(instantToDay(end, true)).toBe('2026-12-31')
    expect(dayToInstant('', true)).toBeNull()
    expect(instantToDay(null, false)).toBe('')
  })
})
