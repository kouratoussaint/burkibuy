import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Zones de personnalisation (lot 4.2). Écriture : permission zones.manage (RLS). */

export const FACE_LABELS = {
  front: 'Face avant',
  back: 'Dos',
  left: 'Côté / manche gauche',
  right: 'Côté / manche droite',
  other: 'Autre',
} as const
export type Face = keyof typeof FACE_LABELS

export const ELEMENT_LABELS = { text: 'Texte', image: 'Image', shape: 'Forme' } as const
export type ElementKind = keyof typeof ELEMENT_LABELS

export const ZONE_STATUS_LABELS = { draft: 'Brouillon', active: 'Active', archived: 'Archivée' } as const
export type ZoneStatus = keyof typeof ZONE_STATUS_LABELS

const num = z.union([z.number(), z.string()]).transform(Number)

export const zoneSchema = z.object({
  id: z.uuid(),
  product_id: z.uuid(),
  variant_id: z.uuid().nullable(),
  code: z.string(),
  name: z.string(),
  face: z.enum(['front', 'back', 'left', 'right', 'other']),
  width_mm: num,
  height_mm: num,
  safe_margin_mm: num,
  allowed_element_types: z.array(z.enum(['text', 'image', 'shape'])),
  notes: z.string().nullable(),
  position: z.number(),
  version: z.number(),
  status: z.enum(['draft', 'active', 'archived']),
  preview_box: z.object({ x: num, y: num, w: num, h: num }).nullable().optional(),
  zone_techniques: z.array(z.object({ technique_code: z.string() })),
})
export type Zone = z.infer<typeof zoneSchema>

export type ZoneInput = {
  id?: string
  product_id: string
  variant_id: string | null
  code: string
  name: string
  face: Face
  width_mm: number
  height_mm: number
  safe_margin_mm: number
  allowed_element_types: ElementKind[]
  notes: string | null
  position: number
  status: ZoneStatus
  preview_box: { x: number; y: number; w: number; h: number } | null
}

export const techniqueSchema = z.object({ code: z.string(), name: z.string(), active: z.boolean() })
export type Technique = z.infer<typeof techniqueSchema>

function fail(error: { code?: string; message: string } | null): asserts error is null {
  if (error) throw new Error(toFrench(error))
}

export async function listTechniques(): Promise<Technique[]> {
  const { data, error } = await supabase.from('techniques').select('code, name, active').order('position')
  fail(error)
  return z.array(techniqueSchema).parse(data ?? [])
}

export async function listZones(productId: string): Promise<Zone[]> {
  const { data, error } = await supabase
    .from('personalization_zones')
    .select(
      'id, product_id, variant_id, code, name, face, width_mm, height_mm, safe_margin_mm, allowed_element_types, notes, position, version, status, preview_box, zone_techniques(technique_code)',
    )
    .eq('product_id', productId)
    .order('position')
    .order('name')
  fail(error)
  return z.array(zoneSchema).parse(data ?? [])
}

/** Enregistre la zone puis ses techniques ; renvoie l'identifiant. */
export async function saveZone(input: ZoneInput, techniques: string[]): Promise<string> {
  const { id, ...row } = input
  const result = id
    ? await supabase.from('personalization_zones').update(row).eq('id', id).select('id').single()
    : await supabase.from('personalization_zones').insert(row).select('id').single()
  fail(result.error)
  const zoneId = z.object({ id: z.uuid() }).parse(result.data).id
  const { error } = await supabase.rpc('set_zone_techniques', { p_zone_id: zoneId, p_codes: techniques })
  fail(error)
  return zoneId
}

export async function setZoneStatus(id: string, status: ZoneStatus) {
  const { error } = await supabase.from('personalization_zones').update({ status }).eq('id', id)
  fail(error)
}

/** Seuls les brouillons se suppriment ; faux si la base a refusé. */
export async function deleteDraftZone(id: string): Promise<boolean> {
  const { data, error } = await supabase.from('personalization_zones').delete().eq('id', id).select('id')
  fail(error)
  return (data ?? []).length > 0
}

/** 280 → « 28 cm » ; 255 → « 25,5 cm ». */
export function cm(mm: number): string {
  return `${(mm / 10).toLocaleString('fr-FR', { maximumFractionDigits: 1 })} cm`
}
