import { describe, expect, it } from 'vitest'
import { chunkAt, legalChunks, mapPosition } from './legalChunks'
import { parseLegal } from './legalMarkdown'

const TEXT = '## 1. Paiement\nVous payez.\nDeux lignes.\n\n- a\n- b\n\n  - b1\n\n## 2. Livraison\n1. un\n2. deux\n'

describe('Textes juridiques : morceaux suivis par l’aperçu (lot 3)', () => {
  it('découpe sans changer le rendu', () => {
    const chunks = legalChunks(TEXT)
    expect(chunks.map((c) => c.text)).toEqual(['## 1. Paiement', 'Vous payez.\nDeux lignes.', '- a\n- b\n\n  - b1', '## 2. Livraison', '1. un\n2. deux'])
    expect(chunks.every((c) => TEXT.startsWith(c.text, c.start))).toBe(true)
    expect(chunks.flatMap((c) => parseLegal(c.text))).toEqual(parseLegal(TEXT))
  })
  it('morceau du curseur et position correspondante', () => {
    const chunks = legalChunks(TEXT)
    expect(chunkAt(chunks, 0)).toBe(0)
    expect(chunkAt(chunks, TEXT.indexOf('Deux'))).toBe(1)
    expect(chunkAt(chunks, TEXT.length)).toBe(4)
    expect(mapPosition([0, 100, 200], [0, 50, 400], 150)).toBe(225)
    expect(mapPosition([0, 100, 200], [0, 50, 400], 999)).toBe(400)
  })
})
