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
  /** L'opération en clair (lot 3) : sens, titre, détail et champs lisibles, écrits par le serveur. */
  line: z.object({
    tone: z.enum(['create', 'update', 'delete', 'money', 'access']),
    title: z.string(),
    detail: z.string(),
    rows: z.array(z.object({ label: z.string(), before: z.string().optional(), after: z.string().nullable() })),
  }),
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
