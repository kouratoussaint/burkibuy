import { describe, expect, it } from 'vitest'
import { parseRichBlocks, parseRichInline, richTextPlain } from './richText'

describe('Texte enrichi (lot F3), mêmes règles que l’application', () => {
  it('blocs', () => {
    const b = parseRichBlocks('Coton\n180 g\n\n### Entretien\n- Lavage\n2. Deux')
    expect(b.map((x) => x.kind)).toEqual(['paragraph', 'heading', 'bullet', 'numbered'])
    expect(b[0]!.text).toBe('Coton\n180 g')
  })
  it('mise en forme et liens https seulement', () => {
    const r = parseRichInline('**180 g** *unisexe* ++neuf++ [g](https://x.bf) [m](http://x.bf) 2 * 3')
    expect(r.filter((x) => x.bold).map((x) => x.text)).toEqual(['180 g'])
    expect(r.filter((x) => x.italic).map((x) => x.text)).toEqual(['unisexe'])
    expect(r.find((x) => x.link)?.link).toBe('https://x.bf')
    expect(r.find((x) => x.text === 'm')?.link).toBeUndefined()
    expect(r.map((x) => x.text).join('')).toContain('2 * 3')
  })
  it('texte simple', () => {
    expect(richTextPlain('**Gras** et *italique*\n- point')).toBe('Gras et italique\n• point')
  })
})
