import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Modèle 3D de l'aperçu client (lot 5.4, ADR-004). Modèles PROVISOIRES embarqués dans l'application
 * Android (formes génériques), décrits dans packages/creation_schema/models_3d.json : même liste,
 * même ordre (vérifié par un test). Écriture : permission zones.manage (RLS).
 */
export const MODELS_3D = [
  { key: 'tshirt', name: 'Tee-shirt' },
  { key: 'mug', name: 'Mug' },
  { key: 'gourde', name: 'Gourde' },
  { key: 'tote-bag', name: 'Tote bag' },
  { key: 'coque', name: 'Coque de téléphone' },
] as const
export type Model3dKey = (typeof MODELS_3D)[number]['key']

function fail(error: { code?: string; message: string } | null): asserts error is null {
  if (error) throw new Error(toFrench(error))
}

/** Clé du modèle du produit ; null : aperçu 2D. */
export async function getProductModel3d(productId: string): Promise<Model3dKey | null> {
  const { data, error } = await supabase
    .from('product_3d_models')
    .select('model_key')
    .eq('product_id', productId)
    .maybeSingle()
  fail(error)
  if (!data) return null
  const key = z.object({ model_key: z.string() }).parse(data).model_key
  return MODELS_3D.find((m) => m.key === key)?.key ?? null
}

/** Associe un modèle au produit, ou revient à l'aperçu 2D (null). */
export async function setProductModel3d(productId: string, key: Model3dKey | null) {
  const { error } =
    key === null
      ? await supabase.from('product_3d_models').delete().eq('product_id', productId)
      : await supabase.from('product_3d_models').upsert({ product_id: productId, model_key: key })
  fail(error)
}
