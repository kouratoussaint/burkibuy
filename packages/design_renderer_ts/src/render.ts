import type { FontCatalog } from './fonts.ts'
import { textPaths } from './text.ts'
import type { DesignElement, ImageElement, ShapeElement, TextElement, ZoneDesign } from './types.ts'

/**
 * Rendu canonique d'une zone (ADR-009) : SVG en millimètres, autonome.
 * - Textes convertis en tracés à partir des mêmes fichiers de polices que l'application :
 *   aucun besoin de police chez l'imprimeur ni dans le navigateur de la revue.
 * - Ordre des calques = ordre des éléments ; éléments masqués omis.
 * - Découpé à la zone : ce qui dépasse n'est pas imprimé (le client en est averti).
 * Règles identiques au rendu Flutter de l'atelier ; tests de parité en CI.
 */

export type ImageSource = { href: string; widthPx: number; heightPx: number }

export type RenderOptions = {
  fonts: FontCatalog
  /** Image d'un import (URL signée, data: URI…) ; absente : emplacement neutre. */
  image?: (assetId: string) => ImageSource | undefined
  /** Fond de la zone (ex. couleur du support pour un aperçu) ; absent : transparent. */
  background?: string
  /** Taille du document : en mm (production, défaut) ou en pixels pour [pxPerMm]. */
  pxPerMm?: number
}

const r = (n: number) => Number(n.toFixed(4))
const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;')

function transform(zone: ZoneDesign, e: DesignElement) {
  const cx = e.box.x * zone.width_mm
  const cy = e.box.y * zone.height_mm
  const w = e.box.w * zone.width_mm
  const h = e.box.h * zone.height_mm
  const rot = e.box.rotation ?? 0
  return { w, h, open: `<g transform="translate(${r(cx)} ${r(cy)})${rot ? ` rotate(${r(rot)})` : ''}">` }
}

function shapeSvg(e: ShapeElement, w: number, h: number): string {
  const fill = e.fill ?? 'none'
  const strokeW = e.stroke_width_mm ?? 0
  const stroke = e.stroke && strokeW > 0 ? ` stroke="${e.stroke}" stroke-width="${r(strokeW)}" stroke-linejoin="miter"` : ''
  const attrs = `fill="${fill}"${stroke}`
  switch (e.shape) {
    case 'rectangle':
      return `<rect x="${r(-w / 2)}" y="${r(-h / 2)}" width="${r(w)}" height="${r(h)}" ${attrs}/>`
    case 'ellipse':
      return `<ellipse cx="0" cy="0" rx="${r(w / 2)}" ry="${r(h / 2)}" ${attrs}/>`
    case 'triangle':
      return `<polygon points="0,${r(-h / 2)} ${r(w / 2)},${r(h / 2)} ${r(-w / 2)},${r(h / 2)}" ${attrs}/>`
  }
}

function imageSvg(e: ImageElement, w: number, h: number, opts: RenderOptions): string {
  const src = opts.image?.(e.asset_id)
  if (!src) return `<rect x="${r(-w / 2)}" y="${r(-h / 2)}" width="${r(w)}" height="${r(h)}" fill="#E5E7EB"/>`
  const c = e.crop ?? { x: 0, y: 0, w: 1, h: 1 }
  // La partie gardée de l'original remplit la boîte (aucune déformation : l'éditeur garde
  // les proportions de la partie gardée).
  const vb = `${r(c.x * src.widthPx)} ${r(c.y * src.heightPx)} ${r(c.w * src.widthPx)} ${r(c.h * src.heightPx)}`
  return (
    `<svg x="${r(-w / 2)}" y="${r(-h / 2)}" width="${r(w)}" height="${r(h)}" viewBox="${vb}" preserveAspectRatio="none">` +
    `<image width="${src.widthPx}" height="${src.heightPx}" href="${esc(src.href)}" preserveAspectRatio="none"/></svg>`
  )
}

function textSvg(e: TextElement, w: number, h: number, opts: RenderOptions): string {
  const font = opts.fonts.font(e.font_family, e.font_weight ?? 400)
  const paths = textPaths(font, e.text, e.font_size_mm, e.line_height ?? 1.2, e.align ?? 'center', w, h)
  return `<g fill="${e.color ?? '#111827'}">${paths}</g>`
}

export function renderZoneSvg(zone: ZoneDesign, opts: RenderOptions): string {
  const W = zone.width_mm
  const H = zone.height_mm
  const size = opts.pxPerMm ? `width="${r(W * opts.pxPerMm)}" height="${r(H * opts.pxPerMm)}"` : `width="${r(W)}mm" height="${r(H)}mm"`
  const clipId = `zone-${zone.zone_id}`
  const body: string[] = []
  for (const e of zone.elements) {
    if (e.visible === false) continue
    const t = transform(zone, e)
    const inner =
      e.type === 'text' ? textSvg(e, t.w, t.h, opts) : e.type === 'shape' ? shapeSvg(e, t.w, t.h) : imageSvg(e, t.w, t.h, opts)
    body.push(`${t.open}${inner}</g>`)
  }
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" ${size} viewBox="0 0 ${r(W)} ${r(H)}">` +
    `<defs><clipPath id="${esc(clipId)}"><rect width="${r(W)}" height="${r(H)}"/></clipPath></defs>` +
    (opts.background ? `<rect width="${r(W)}" height="${r(H)}" fill="${opts.background}"/>` : '') +
    `<g clip-path="url(#${esc(clipId)})">${body.join('')}</g></svg>`
  )
}
