/**
 * Document de création (contrat JSON v1, packages/creation_schema ; ADR-003).
 * Types limités à ce dont le rendu a besoin.
 */

export type Box = { x: number; y: number; w: number; h: number; rotation?: number }

type Base = { id: string; box: Box; visible?: boolean; locked?: boolean; editable?: boolean; name?: string }

export type TextElement = Base & {
  type: 'text'
  text: string
  font_family: string
  font_weight?: number
  font_size_mm: number
  align?: 'left' | 'center' | 'right'
  color?: string
  line_height?: number
}

export type ShapeElement = Base & {
  type: 'shape'
  shape: 'rectangle' | 'ellipse' | 'triangle'
  fill?: string | null
  stroke?: string | null
  stroke_width_mm?: number
}

export type CropRect = { x: number; y: number; w: number; h: number }

export type ImageElement = Base & { type: 'image'; asset_id: string; crop?: CropRect }

export type DesignElement = TextElement | ShapeElement | ImageElement

export type ZoneDesign = {
  zone_id: string
  zone_code: string
  width_mm: number
  height_mm: number
  safe_margin_mm?: number
  elements: DesignElement[]
}

export type CreationDocument = {
  schema_version: number
  product_id: string
  variant_id: string
  template_version_id?: string | null
  zones: ZoneDesign[]
}
