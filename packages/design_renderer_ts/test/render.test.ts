import { join } from 'node:path'
import { describe, expect, it } from 'vitest'
import { closestWeight, loadFontCatalog, measureText, renderZoneSvg, type ZoneDesign } from '../src/index.ts'

const ROOT = join(import.meta.dirname, '../../..')
const fonts = loadFontCatalog(join(ROOT, 'packages/creation_schema/fonts.json'), join(ROOT, 'apps/mobile/assets/fonts'))

const zone: ZoneDesign = {
  zone_id: '40000000-0000-4000-8000-000000000001',
  zone_code: 'poitrine',
  width_mm: 280,
  height_mm: 360,
  safe_margin_mm: 10,
  elements: [
    { id: 's', type: 'shape', shape: 'rectangle', fill: '#EF4444', box: { x: 0.5, y: 0.5, w: 0.5, h: 0.25, rotation: 30 } },
    { id: 'h', type: 'shape', shape: 'ellipse', fill: '#000000', visible: false, box: { x: 0.5, y: 0.5, w: 0.1, h: 0.1 } },
    { id: 't', type: 'text', text: 'BF', font_family: 'Anton', font_size_mm: 40, box: { x: 0.5, y: 0.2, w: 0.5, h: 0.2 } },
    {
      id: 'i',
      type: 'image',
      asset_id: 'a1',
      crop: { x: 0.25, y: 0, w: 0.5, h: 1 },
      box: { x: 0.5, y: 0.8, w: 0.3, h: 0.2 },
    },
  ],
}

describe('Rendu canonique (ADR-009)', () => {
  const svg = renderZoneSvg(zone, { fonts, image: () => ({ href: 'https://exemple.bf/a1.png', widthPx: 4000, heightPx: 2000 }) })

  it('document en millimètres, découpé à la zone', () => {
    expect(svg).toContain('width="280mm" height="360mm" viewBox="0 0 280 360"')
    expect(svg).toContain('clip-path="url(#zone-40000000-0000-4000-8000-000000000001)"')
  })

  it('textes en tracés (aucune police requise), éléments masqués omis, rotation conservée', () => {
    expect(svg).not.toContain('<text')
    expect(svg).toContain('<path transform=')
    expect(svg).not.toContain('fill="#000000"')
    expect(svg).toContain('translate(140 180) rotate(30)')
  })

  it('image : la partie recadrée de l\'original remplit la boîte', () => {
    expect(svg).toContain('viewBox="1000 0 2000 2000"')
    expect(svg).toContain('href="https://exemple.bf/a1.png"')
  })

  it('image indisponible : emplacement neutre', () => {
    expect(renderZoneSvg(zone, { fonts })).toContain('fill="#E5E7EB"')
  })

  it('graisses : la plus proche disponible, repli sur Poppins pour une police inconnue', () => {
    expect(closestWeight([400, 700, 800], 600)).toBe(700)
    expect(fonts.font('Police retirée', 400).familyName).toBe('Poppins')
  })

  it('mesure : interligne × taille par ligne, marge intérieure de 8 % de chaque côté', () => {
    const one = measureText(fonts.font('Poppins', 700), 'BF', 10, 1.2)
    const two = measureText(fonts.font('Poppins', 700), 'BF\nBF', 10, 1.2)
    expect(one.height).toBeCloseTo(12 + 1.6, 6)
    expect(two.height).toBeCloseTo(24 + 1.6, 6)
    expect(two.width).toBeCloseTo(one.width, 6)
  })
})
