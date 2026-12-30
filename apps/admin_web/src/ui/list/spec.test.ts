import { describe, expect, it } from 'vitest'
import { dayGroup, facet, groupRows, printHtml } from './spec'

const rows = [
  { n: 'A', shop: 's2', p: 3 },
  { n: 'B', shop: 's1', p: 1 },
  { n: 'C', shop: 's2', p: 2 },
]
const by = (r: (typeof rows)[number]) => ({ id: r.shop, label: r.shop })

describe('listes (lot 2)', () => {
  it('regroupe sans changer l’ordre des lignes', () => {
    expect(groupRows(rows, by).map((g) => [g.id, g.rows.map((r) => r.n).join('')])).toEqual([
      ['s2', 'AC'],
      ['s1', 'B'],
    ])
    expect(groupRows(rows, null)[0]!.rows).toHaveLength(3)
    expect(groupRows([], null)).toEqual([])
  })
  it('compte les valeurs d’un filtre', () => expect(facet(rows, by).map((f) => f.count)).toEqual([1, 2]))
  it('jour en toutes lettres', () => expect(dayGroup('2026-12-30T12:00:00').label).toBe('Mercredi 30/12/2026'))
  it('page à imprimer : le texte des clients n’est jamais lu comme du code', () => {
    const html = printHtml({ title: 'Avis', filename: 'x', rows: [{ t: '<img onerror=1>' }], columns: [{ header: 'Avis', value: (r) => r.t }] })
    expect(html).toContain('&lt;img onerror=1&gt;')
    expect(html).not.toContain('<img')
  })
})
