import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Données de test (15/12/2026) : résumé et effacement choisi des articles de démonstration (is_test) et de ce qui en
 * dépend. Réservé à settings.manage ; les données réelles ne sont jamais touchées (contrôles côté serveur).
 */
export const summarySchema = z.object({
  products: z.number(),
  photos: z.number(),
  categories: z.number(),
  orders: z.number(),
  reviews: z.number(),
})
export type TestDataSummary = z.infer<typeof summarySchema>

export const purgeSchema = z.object({
  orders: z.number(),
  reviews: z.number(),
  products: z.number(),
  /** Articles de test vendus avec un vrai article : gardés, retirés de la vente (B93). */
  kept_products: z.number().default(0),
  categories: z.number(),
  kept_categories: z.number(),
  media_paths: z.array(z.string()),
})
export type PurgeResult = z.infer<typeof purgeSchema> & { photosLeft: number }

export interface PurgeChoice {
  orders: boolean
  reviews: boolean
  products: boolean
  categories: boolean
}

export async function getSummary(): Promise<TestDataSummary> {
  const { data, error } = await supabase.rpc('admin_test_data_summary')
  if (error) throw new Error(toFrench(error))
  return summarySchema.parse(data)
}

export async function purge(choice: PurgeChoice): Promise<PurgeResult> {
  const { data, error } = await supabase.rpc('admin_purge_test_data', {
    p_orders: choice.orders,
    p_reviews: choice.reviews,
    p_products: choice.products,
    p_categories: choice.categories,
  })
  if (error) throw new Error(toFrench(error))
  const result = purgeSchema.parse(data)
  // Photos des articles effacés : retirées du stockage par lots (les lignes sont déjà effacées en base).
  let photosLeft = 0
  for (let i = 0; i < result.media_paths.length; i += 100) {
    const chunk = result.media_paths.slice(i, i + 100)
    const { error: storageError } = await supabase.storage.from('catalog-public').remove(chunk)
    if (storageError) photosLeft += chunk.length
  }
  return { ...result, photosLeft }
}
