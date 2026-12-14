import { mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { Resvg } from '@resvg/resvg-js'
import pixelmatch from 'pixelmatch'
import { PNG } from 'pngjs'
import { describe, expect, it } from 'vitest'
import { loadFontCatalog, renderZoneSvg, type CreationDocument } from '../src/index.ts'

/**
 * Parité avec le rendu Flutter de l'atelier (ADR-009). Chaque création de référence est
 * rendue ici, rasterisée par resvg à 3 px/mm, puis comparée à l'image produite par Flutter
 * (apps/mobile/test/parity). Écarts tolérés : lissage des bords et du texte seulement.
 */
const ROOT = join(import.meta.dirname, '../../..')
const FIXTURES = join(ROOT, 'packages/creation_schema/fixtures/parite')
const PX_PER_MM = 3
/** Part maximale de pixels sensiblement différents dans la zone. */
export const MAX_MISMATCH = 0.01

const fonts = loadFontCatalog(join(ROOT, 'packages/creation_schema/fonts.json'), join(ROOT, 'apps/mobile/assets/fonts'))

function imageOf(assetId: string) {
  const bytes = readFileSync(join(FIXTURES, 'images', `${assetId}.png`))
  const png = PNG.sync.read(bytes)
  return { href: `data:image/png;base64,${bytes.toString('base64')}`, widthPx: png.width, heightPx: png.height }
}

/** Rectangle englobant de l'encre (pixels nettement plus sombres que le fond blanc). */
function inkBox(png: PNG): [number, number, number, number] {
  let [x0, y0, x1, y1] = [png.width, png.height, -1, -1]
  for (let y = 0; y < png.height; y++) {
    for (let x = 0; x < png.width; x++) {
      const i = (y * png.width + x) * 4
      const lum = 0.299 * png.data[i]! + 0.587 * png.data[i + 1]! + 0.114 * png.data[i + 2]!
      if (lum < 200) {
        x0 = Math.min(x0, x)
        y0 = Math.min(y0, y)
        x1 = Math.max(x1, x)
        y1 = Math.max(y1, y)
      }
    }
  }
  return [x0, y0, x1, y1]
}

const names = readdirSync(FIXTURES)
  .filter((f) => f.endsWith('.json'))
  .map((f) => f.replace('.json', ''))
  .sort()

describe('Parité du rendu TypeScript avec Flutter', () => {
  it('créations de référence présentes', () => expect(names.length).toBeGreaterThanOrEqual(6))

  for (const name of names) {
    it(name, () => {
      const doc = JSON.parse(readFileSync(join(FIXTURES, `${name}.json`), 'utf8')) as CreationDocument
      const zone = doc.zones[0]!
      const svg = renderZoneSvg(zone, { fonts, image: imageOf, background: '#FFFFFF', pxPerMm: PX_PER_MM })
      const actual = PNG.sync.read(new Resvg(svg, { font: { loadSystemFonts: false } }).render().asPng())
      const expected = PNG.sync.read(readFileSync(join(FIXTURES, 'flutter', `${name}.png`)))
      expect([actual.width, actual.height]).toEqual([expected.width, expected.height])
      const diff = new PNG({ width: expected.width, height: expected.height })
      const different = pixelmatch(expected.data, actual.data, diff.data, expected.width, expected.height, { threshold: 0.2 })
      const ratio = different / (expected.width * expected.height)
      if (ratio > MAX_MISMATCH / 4) {
        // Images d'écart pour l'analyse (non versionnées).
        const out = join(import.meta.dirname, 'out')
        mkdirSync(out, { recursive: true })
        writeFileSync(join(out, `${name}.ts.png`), PNG.sync.write(actual))
        writeFileSync(join(out, `${name}.diff.png`), PNG.sync.write(diff))
      }
      expect(ratio, `${name} : ${(ratio * 100).toFixed(3)} % de pixels différents`).toBeLessThanOrEqual(MAX_MISMATCH)
      // Géométrie : l'encre occupe la même place, à 1 mm près.
      const a = inkBox(expected)
      const b = inkBox(actual)
      for (let i = 0; i < 4; i++) expect(Math.abs(a[i]! - b[i]!), `${name} : bord ${i}`).toBeLessThanOrEqual(PX_PER_MM)
    })
  }
})
