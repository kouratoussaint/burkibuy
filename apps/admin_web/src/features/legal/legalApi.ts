import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { LEGAL_DOCS, type LegalDoc } from './legalDocs'
import { parseLegal } from './legalMarkdown'

/** Textes juridiques modifiables (P2-D, D104). Lecture publique du texte publié ; console : « Paramètres ». */
export const LEGAL_IDS = ['cgu', 'confidentialite', 'suppression-compte', 'vendeurs'] as const
export type LegalId = (typeof LEGAL_IDS)[number]

const publishedSchema = z.object({ id: z.string(), title: z.string(), version: z.string(), body: z.string() })

/** Texte publié pour les pages publiques ; repli sur la copie intégrée à la console si la base ne répond pas. */
export async function getPublishedLegal(id: LegalId): Promise<LegalDoc> {
  const { data, error } = await supabase
    .from('legal_documents')
    .select('id, title, version, body')
    .eq('id', id)
    .maybeSingle()
  if (error || !data) return LEGAL_DOCS[id]!
  const d = publishedSchema.parse(data)
  return { id: d.id, title: d.title, version: d.version, blocks: parseLegal(d.body) }
}

const listItemSchema = z.object({
  id: z.enum(LEGAL_IDS),
  title: z.string(),
  version: z.string(),
  requires_acceptance: z.boolean(),
  published_at: z.string(),
  published_by: z.string().nullable(),
  draft_at: z.string().nullable(),
  draft_by: z.string().nullable(),
  versions: z.number(),
})
export type LegalListItem = z.infer<typeof listItemSchema>

export async function listLegal(): Promise<LegalListItem[]> {
  const { data, error } = await supabase.rpc('admin_legal_list')
  if (error) throw new Error(toFrench(error))
  return z.array(listItemSchema).parse(data)
}

const versionSchema = z.object({
  id: z.string(),
  version: z.string(),
  title: z.string(),
  minor: z.boolean(),
  note: z.string().nullable(),
  published_at: z.string(),
  published_by: z.string().nullable(),
})
export type LegalVersion = z.infer<typeof versionSchema>
const detailSchema = z.object({
  id: z.enum(LEGAL_IDS),
  title: z.string(),
  body: z.string(),
  version: z.string(),
  requires_acceptance: z.boolean(),
  published_at: z.string(),
  published_by: z.string().nullable(),
  draft: z
    .object({ title: z.string(), body: z.string(), updated_at: z.string(), updated_by: z.string().nullable() })
    .nullable(),
  versions: z.array(versionSchema),
})
export type LegalDetail = z.infer<typeof detailSchema>

export async function getLegal(id: LegalId): Promise<LegalDetail> {
  const { data, error } = await supabase.rpc('admin_legal_get', { p_id: id })
  if (error) throw new Error(toFrench(error))
  return detailSchema.parse(data)
}

export async function getLegalVersion(versionId: string): Promise<{ title: string; body: string; version: string }> {
  const { data, error } = await supabase.rpc('admin_legal_version', { p_version_id: versionId })
  if (error) throw new Error(toFrench(error))
  return z.object({ title: z.string(), body: z.string(), version: z.string() }).parse(data)
}

export async function saveLegalDraft(id: LegalId, title: string, body: string): Promise<string> {
  const { data, error } = await supabase.rpc('admin_legal_save_draft', { p_id: id, p_title: title, p_body: body })
  if (error) throw new Error(toFrench(error))
  return z.string().parse(data)
}

export async function discardLegalDraft(id: LegalId): Promise<void> {
  const { error } = await supabase.rpc('admin_legal_discard_draft', { p_id: id })
  if (error) throw new Error(toFrench(error))
}

export async function publishLegal(
  id: LegalId,
  minor: boolean,
  note: string,
): Promise<{ version: string; acceptance: boolean }> {
  const { data, error } = await supabase.rpc('admin_legal_publish', {
    p_id: id,
    p_minor: minor,
    p_note: note.trim() || null,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ version: z.string(), acceptance: z.boolean() }).parse(data)
}
