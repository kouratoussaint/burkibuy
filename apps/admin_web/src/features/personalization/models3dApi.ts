import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import type { Credit, ModelLayout } from './glb'

/**
 * Modèle 3D de l'aperçu client (ADR-004). Lot 5.4 : modèles PROVISOIRES embarqués dans l'application
 * Android, décrits dans packages/creation_schema/models_3d.json (même liste, même ordre : test).
 * Lot 5.5 : fichier GLB de l'atelier déposé dans le bucket models-3d (dossier = produit).
 * Écriture : permission zones.manage (RLS).
 */
export const MODELS_3D = [
  { key: 'tshirt', name: 'Tee-shirt' },
  { key: 'mug', name: 'Mug' },
  { key: 'gourde', name: 'Gourde' },
  { key: 'tote-bag', name: 'Tote bag' },
  { key: 'coque', name: 'Coque de téléphone' },
] as const
export type Model3dKey = (typeof MODELS_3D)[number]['key']
export const BUCKET = 'models-3d'

export type ProductModel3d = {
  key: Model3dKey
  /** Fichier déposé ; null : modèle provisoire embarqué. */
  storagePath: string | null
  fileName: string | null
  fileSize: number | null
  layoutFromFile: boolean
  /** Disposition des faces décrite par le fichier déposé. */
  layout: ModelLayout | null
  credit: Credit | null
}

const rowSchema = z.object({
  model_key: z.string(),
  storage_path: z.string().nullable(),
  file_name: z.string().nullable(),
  file_size: z.number().nullable(),
  layout: z.unknown().nullable(),
  credit: z.record(z.string(), z.string()).nullable().optional(),
})

function fail(error: { code?: string; message: string } | null): asserts error is null {
  if (error) throw new Error(toFrench(error))
}

/** Modèle du produit ; null : aperçu 2D. */
export async function getProductModel3d(productId: string): Promise<ProductModel3d | null> {
  const { data, error } = await supabase
    .from('product_3d_models')
    .select('model_key, storage_path, file_name, file_size, layout, credit')
    .eq('product_id', productId)
    .maybeSingle()
  fail(error)
  if (!data) return null
  const row = rowSchema.parse(data)
  const key = MODELS_3D.find((m) => m.key === row.model_key)?.key
  if (!key) return null
  return {
    key,
    storagePath: row.storage_path,
    fileName: row.file_name,
    fileSize: row.file_size,
    layoutFromFile: row.layout !== null,
    layout: (row.layout as ModelLayout | null) ?? null,
    credit: (row.credit as Credit | null | undefined) ?? null,
  }
}

/** Ancien fichier devenu inutile : suppression sans bloquer l'enregistrement. */
async function removeFile(path: string | null | undefined) {
  if (path) await supabase.storage.from(BUCKET).remove([path])
}

/** Modèle provisoire embarqué, ou aperçu 2D (null). Le fichier déposé précédent est supprimé. */
export async function setProductModel3d(productId: string, key: Model3dKey | null, previousPath?: string | null) {
  const { error } =
    key === null
      ? await supabase.from('product_3d_models').delete().eq('product_id', productId)
      : await supabase.from('product_3d_models').upsert({
          product_id: productId,
          model_key: key,
          storage_path: null,
          file_name: null,
          file_size: null,
          layout: null,
          credit: null,
        })
  fail(error)
  await removeFile(previousPath)
}

/**
 * Dépose le fichier de l'atelier puis l'associe au produit. Le fichier a été contrôlé avant
 * (inspectGlb). Si l'association échoue, le fichier déposé est retiré.
 */
export async function uploadProductModel3d(input: {
  productId: string
  key: Model3dKey
  file: File
  layout: ModelLayout | null
  credit?: Credit | null
  previousPath?: string | null
}) {
  const path = `${input.productId}/${crypto.randomUUID()}.glb`
  const upload = await supabase.storage
    .from(BUCKET)
    .upload(path, input.file, { contentType: 'model/gltf-binary', upsert: false })
  if (upload.error) throw new Error(storageMessage(upload.error.message))
  const { error } = await supabase.from('product_3d_models').upsert({
    product_id: input.productId,
    model_key: input.key,
    storage_path: path,
    file_name: input.file.name.slice(0, 120),
    file_size: input.file.size,
    layout: input.layout,
    credit: input.credit ?? null,
  })
  if (error) {
    await removeFile(path)
    fail(error)
  }
  await removeFile(input.previousPath)
}

/** Erreurs du stockage, traduites sans détail technique. */
export function storageMessage(message: string): string {
  const m = message.toLowerCase()
  if (m.includes('row-level security') || m.includes('unauthorized')) return toFrench({ code: '42501', message })
  if (m.includes('size')) return 'Fichier trop lourd : 10 Mo au maximum.'
  if (m.includes('mime')) return 'Type de fichier refusé : un fichier .glb est attendu.'
  return toFrench({ message })
}

/** 834 512 → « 0,8 Mo ». */
export function megabytes(bytes: number): string {
  return `${(bytes / 1048576).toLocaleString('fr-FR', { maximumFractionDigits: 1, minimumFractionDigits: 1 })} Mo`
}
