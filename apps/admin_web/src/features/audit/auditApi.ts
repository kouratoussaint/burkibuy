import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Lot C7 : journal des opérations (lecture seule, permission audit.read). */
const itemSchema = z.object({
  id: z.number(),
  at: z.string(),
  actor_id: z.string().nullable(),
  actor: z.string().nullable(),
  action: z.string(),
  entity: z.string(),
  entity_label: z.string(),
  entity_id: z.string().nullable(),
  changes: z.record(z.string(), z.tuple([z.unknown(), z.unknown()])).nullable(),
  record: z.record(z.string(), z.unknown()).nullable(),
})
export type AuditItem = z.infer<typeof itemSchema>
const pageSchema = z.object({
  items: z.array(itemSchema),
  next_before: z.number().nullable(),
  entities: z.array(z.object({ entity: z.string(), label: z.string() })),
  actors: z.array(z.object({ id: z.string(), name: z.string().nullable() })),
})
export type AuditPage = z.infer<typeof pageSchema>

export interface AuditFilter {
  entity: string
  actor: string
  search: string
  from: string
  to: string
}
export const NO_FILTER: AuditFilter = { entity: '', actor: '', search: '', from: '', to: '' }

export async function auditLog(f: AuditFilter, before: number | null): Promise<AuditPage> {
  const { data, error } = await supabase.rpc('admin_audit_log', {
    p_entity: f.entity || null,
    p_actor: f.actor || null,
    p_search: f.search.trim() || null,
    p_from: f.from || null,
    p_to: f.to || null,
    p_before: before,
    p_limit: 50,
  })
  if (error) throw new Error(toFrench(error))
  return pageSchema.parse(data)
}

export const ACTION_LABELS: Record<string, string> = {
  insert: 'Création',
  update: 'Modification',
  delete: 'Suppression',
  'order.modified': 'Commande modifiée',
}

/** Valeur lisible d'un champ (texte court). */
export function auditValue(v: unknown): string {
  if (v === null || v === undefined) return '—'
  if (typeof v === 'string') return v.length > 80 ? `${v.slice(0, 77)}…` : v
  if (typeof v === 'number' || typeof v === 'boolean') return String(v)
  const s = JSON.stringify(v)
  return s.length > 80 ? `${s.slice(0, 77)}…` : s
}
