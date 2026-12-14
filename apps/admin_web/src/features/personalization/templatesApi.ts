import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Modèles prédéfinis et collections (lot 4.6, Lot 07 §5, décision D12).
 * Écriture : templates.manage ; publication d'une version : templates.publish (RPC).
 * La conception du dessin (textes, formes, éléments figés) se fait dans l'atelier Android.
 */

const status = z.enum(['draft', 'published', 'archived'])
export type TemplateStatus = z.infer<typeof status>

export const collectionSchema = z.object({
  id: z.uuid(),
  name: z.string(),
  description: z.string().nullable(),
  position: z.number(),
  status,
})
export type Collection = z.infer<typeof collectionSchema>

export const templateSchema = z.object({
  id: z.uuid(),
  collection_id: z.uuid().nullable(),
  product_id: z.uuid(),
  code: z.string(),
  name: z.string(),
  description: z.string().nullable(),
  customizable: z.boolean(),
  status,
  position: z.number(),
  has_draft: z.boolean(),
  products: z.object({ name: z.string() }).nullable(),
  current: z.object({ version_no: z.number() }).nullable(),
})
export type Template = z.infer<typeof templateSchema>

function fail(error: { code?: string; message: string } | null): asserts error is null {
  if (error) throw new Error(toFrench(error))
}

export async function listCollections(): Promise<Collection[]> {
  const { data, error } = await supabase
    .from('template_collections')
    .select('id, name, description, position, status')
    .order('position')
    .order('name')
  fail(error)
  return z.array(collectionSchema).parse(data ?? [])
}

export type CollectionInput = { id?: string; name: string; description: string | null; status: TemplateStatus; position: number }

export async function saveCollection({ id, ...row }: CollectionInput): Promise<void> {
  const { error } = id
    ? await supabase.from('template_collections').update(row).eq('id', id)
    : await supabase.from('template_collections').insert(row)
  fail(error)
}

export async function deleteCollection(id: string): Promise<void> {
  const { error } = await supabase.from('template_collections').delete().eq('id', id)
  fail(error)
}

export async function listTemplates(): Promise<Template[]> {
  const { data, error } = await supabase
    .from('templates')
    .select(
      'id, collection_id, product_id, code, name, description, customizable, status, position, draft_document, products(name), current:template_versions!templates_current_version_fk(version_no)',
    )
    .order('position')
    .order('name')
  fail(error)
  // Le document n'est pas utile à la liste : on n'en garde que la présence.
  const rows = (data ?? []).map(({ draft_document, ...row }: { draft_document: unknown } & Record<string, unknown>) => ({
    ...row,
    has_draft: draft_document !== null,
  }))
  return z.array(templateSchema).parse(rows)
}

export type TemplateInput = {
  id?: string
  product_id: string
  code: string
  name: string
  collection_id: string | null
  description: string | null
  customizable: boolean
}

export async function saveTemplate({ id, product_id, code, ...rest }: TemplateInput): Promise<void> {
  const { error } = id
    ? await supabase.from('templates').update(rest).eq('id', id)
    : await supabase.from('templates').insert({ product_id, code, ...rest })
  fail(error)
}

/** Publie le brouillon : nouvelle version immuable ; renvoie son numéro. */
export async function publishTemplate(id: string): Promise<number> {
  const { data, error } = await supabase.rpc('publish_template', { p_template_id: id })
  fail(error)
  return z.object({ version_no: z.number() }).parse(data).version_no
}

export async function setTemplateStatus(id: string, s: TemplateStatus): Promise<void> {
  const { error } = await supabase.from('templates').update({ status: s }).eq('id', id)
  fail(error)
}

/** Seuls les modèles jamais publiés se suppriment ; faux si la base a refusé. */
export async function deleteTemplate(id: string): Promise<boolean> {
  const { data, error } = await supabase.from('templates').delete().eq('id', id).select('id')
  fail(error)
  return (data ?? []).length > 0
}

/** D12 : libellé des boutons proposés au client. */
export function orderButtons(customizable: boolean): string {
  return customizable ? '« Commander » + « Personnaliser »' : '« Commander » seul'
}
