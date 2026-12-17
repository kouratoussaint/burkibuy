import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Guides des tailles (lot 10.4 ; écran Web au lot F2) : un guide général, puis par catégorie ou par article. */
export const guideSchema = z.object({
  id: z.string(),
  scope: z.enum(['default', 'category', 'product']),
  category_id: z.string().nullable(),
  product_id: z.string().nullable(),
  title: z.string(),
  columns: z.array(z.coerce.string()),
  rows: z.array(z.array(z.coerce.string())),
  note: z.string().nullable(),
})
export type SizeGuide = z.infer<typeof guideSchema>
export type GuideDraft = Omit<SizeGuide, 'id'> & { id: string | null }

export const NEW_GUIDE: GuideDraft = {
  id: null,
  scope: 'category',
  category_id: null,
  product_id: null,
  title: 'Guide des tailles',
  columns: ['Taille', 'Poitrine (cm)', 'Longueur (cm)'],
  rows: [
    ['S', '', ''],
    ['M', '', ''],
    ['L', '', ''],
  ],
  note: null,
}

export async function listGuides(): Promise<SizeGuide[]> {
  const { data, error } = await supabase.from('size_guides').select('*').order('scope').order('title')
  if (error) throw new Error(toFrench(error))
  return z.array(guideSchema).parse(data ?? [])
}

/** Contrôles avant l'enregistrement (la base applique les mêmes limites). */
export function guideProblem(g: GuideDraft): string | null {
  if (!g.title.trim()) return 'Donnez un titre au guide.'
  if (g.title.trim().length > 80) return 'Titre : 80 caractères au plus.'
  if (g.columns.length < 1 || g.columns.length > 8) return 'Entre 1 et 8 colonnes.'
  if (g.columns.some((c) => !c.trim())) return 'Chaque colonne a besoin d’un titre.'
  if (g.rows.length > 20) return '20 lignes au plus.'
  if (g.scope === 'category' && !g.category_id) return 'Choisissez la catégorie.'
  if (g.scope === 'product' && !g.product_id) return 'Choisissez l’article.'
  if ((g.note ?? '').length > 300) return 'Note : 300 caractères au plus.'
  return null
}

export async function saveGuide(g: GuideDraft): Promise<void> {
  const problem = guideProblem(g)
  if (problem) throw new Error(problem)
  const row = {
    scope: g.scope,
    category_id: g.scope === 'category' ? g.category_id : null,
    product_id: g.scope === 'product' ? g.product_id : null,
    title: g.title.trim(),
    columns: g.columns.map((c) => c.trim()),
    rows: g.rows.map((r) => g.columns.map((_, i) => (r[i] ?? '').trim())),
    note: g.note?.trim() || null,
  }
  const { error } = g.id
    ? await supabase.from('size_guides').update(row).eq('id', g.id)
    : await supabase.from('size_guides').insert(row)
  if (error) throw new Error(toFrench(error))
}

export async function deleteGuide(id: string): Promise<void> {
  const { error } = await supabase.from('size_guides').delete().eq('id', id)
  if (error) throw new Error(toFrench(error))
}

/** Articles proposables pour un guide propre (nom seulement). */
export async function listProductNames(): Promise<{ id: string; name: string }[]> {
  const { data, error } = await supabase.from('products').select('id, name').neq('status', 'archived').order('name')
  if (error) throw new Error(toFrench(error))
  return (data ?? []) as { id: string; name: string }[]
}
