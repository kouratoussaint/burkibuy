import type * as fontkit from 'fontkit'

/**
 * Mise en page du texte, identique au rendu Flutter de l'atelier
 * (apps/mobile/.../element_painting.dart) :
 * - une ligne par retour à la ligne, sans coupure automatique ;
 * - hauteur de ligne = interligne × taille ; ascendante et descendante réparties en
 *   proportion des métriques de la police (comportement par défaut de Flutter) ;
 * - largeur = ligne la plus longue ; chaque ligne alignée dans cette largeur.
 * Toutes les longueurs sont en millimètres.
 */

/** Marge intérieure d'un texte dans sa boîte, en fraction de la taille (comme Flutter). */
export const TEXT_PADDING_RATIO = 0.08

export type LaidOutLine = { glyphs: fontkit.Glyph[]; positions: fontkit.GlyphPosition[]; widthUnits: number }

export type TextLayout = {
  font: fontkit.Font
  fontSize: number
  lines: LaidOutLine[]
  /** Largeur et hauteur du bloc (mm). */
  width: number
  height: number
  lineHeight: number
  /** Position de la ligne de base dans une ligne, depuis son haut (mm). */
  baseline: number
}

/** Ascendante / descendante utilisées par Skia : métriques typographiques si la police le demande. */
export function verticalMetrics(font: fontkit.Font): { ascent: number; descent: number } {
  const os2 = (font as unknown as { 'OS/2'?: { fsSelection?: { useTypoMetrics?: boolean }; typoAscender: number; typoDescender: number } })['OS/2']
  if (os2?.fsSelection?.useTypoMetrics) return { ascent: os2.typoAscender, descent: Math.abs(os2.typoDescender) }
  return { ascent: font.ascent, descent: Math.abs(font.descent) }
}

export function layoutText(font: fontkit.Font, text: string, fontSize: number, lineHeightFactor: number): TextLayout {
  const scale = fontSize / font.unitsPerEm
  const lines = text.split('\n').map((line) => {
    const run = font.layout(line)
    return { glyphs: run.glyphs, positions: run.positions, widthUnits: run.advanceWidth }
  })
  const { ascent, descent } = verticalMetrics(font)
  const lineHeight = lineHeightFactor * fontSize
  return {
    font,
    fontSize,
    lines,
    width: Math.max(0, ...lines.map((l) => l.widthUnits * scale)),
    height: lines.length * lineHeight,
    lineHeight,
    baseline: (lineHeight * ascent) / (ascent + descent),
  }
}

/** Taille naturelle d'un texte (mm), marge intérieure comprise (comme `measureTextMm`). */
export function measureText(font: fontkit.Font, text: string, fontSize: number, lineHeightFactor: number) {
  const l = layoutText(font, text, fontSize, lineHeightFactor)
  const pad = fontSize * TEXT_PADDING_RATIO * 2
  return { width: l.width + pad, height: l.height + pad }
}

const r = (n: number) => Number(n.toFixed(4))

/**
 * Tracé SVG du texte dans une boîte centrée sur l'origine (largeur [boxW], hauteur [boxH], mm).
 * Taille maximale [fontSize] réduite pour tenir dans la boîte (ADR-003).
 */
export function textPaths(
  font: fontkit.Font,
  text: string,
  fontSize: number,
  lineHeightFactor: number,
  align: 'left' | 'center' | 'right',
  boxW: number,
  boxH: number,
): string {
  let layout = layoutText(font, text, fontSize, lineHeightFactor)
  // Comme Flutter : la marge vient de la taille demandée, même après réduction.
  const pad = fontSize * TEXT_PADDING_RATIO * 2
  const ratio = Math.min((boxW - pad) / layout.width, (boxH - pad) / layout.height)
  if (ratio < 1 && ratio > 0) layout = layoutText(font, text, fontSize * ratio, lineHeightFactor)

  const left = -boxW / 2
  const blockX =
    align === 'left' ? left + pad / 2 : align === 'center' ? -layout.width / 2 : boxW / 2 - pad / 2 - layout.width
  const top = -layout.height / 2
  const scale = layout.fontSize / font.unitsPerEm

  const out: string[] = []
  layout.lines.forEach((line, i) => {
    const lineW = line.widthUnits * scale
    const lineX = blockX + (align === 'left' ? 0 : align === 'center' ? (layout.width - lineW) / 2 : layout.width - lineW)
    const baselineY = top + i * layout.lineHeight + layout.baseline
    let penUnits = 0
    line.glyphs.forEach((glyph, g) => {
      const pos = line.positions[g]!
      const d = glyph.path.toSVG()
      if (d) {
        const gx = lineX + (penUnits + pos.xOffset) * scale
        const gy = baselineY - pos.yOffset * scale
        out.push(`<path transform="translate(${r(gx)} ${r(gy)}) scale(${r(scale)} ${r(-scale)})" d="${d}"/>`)
      }
      penUnits += pos.xAdvance
    })
  })
  return out.join('')
}
