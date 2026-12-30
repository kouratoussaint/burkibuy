import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Avis clients (lot 7.3) : modération réservée à catalog.manage (RPC). Mêmes règles que l'admin Android :
 * un avis masqué garde son motif, communiqué au client.
 */
/** Photo d'un avis (R2) : bucket privé `review-photos`, lue par lien signé. */
export const reviewPhotoSchema = z.object({
  id: z.string(),
  path: z.string(),
  status: z.enum(['visible', 'hidden']),
  hidden_reason: z.string().nullable(),
})
export type ReviewPhoto = z.infer<typeof reviewPhotoSchema>

export const reviewSchema = z.object({
  id: z.string(),
  rating: z.number().int().min(1).max(5),
  comment: z.string().nullable(),
  status: z.enum(['visible', 'hidden']),
  hidden_reason: z.string().nullable(),
  created_at: z.string(),
  product_id: z.string(),
  anonymous: z.boolean().default(false),
  product_name: z.string(),
  thumb: z.string().nullable().optional(),
  /** Boutique de l'article (lot 2). */
  shop: z.object({ id: z.string(), name: z.string() }).nullable().optional(),
  author: z.string(),
  order_number: z.string(),
  // P2-A (C11) : réponse publique de la boutique.
  reply: z.string().nullable().optional(),
  replied_at: z.string().nullable().optional(),
  /** Qui a répondu : le nom de la boutique, ou BurkiBuy. */
  reply_by: z.string().nullable().optional(),
  // R2 : photos de l'avis, masquées comprises ; client et commande pour les aperçus (D106).
  photos: z.array(reviewPhotoSchema).optional().default([]),
  customer: z.object({ id: z.string() }).partial().nullable().optional(),
  order: z.object({ id: z.string() }).partial().nullable().optional(),
})
export type Review = z.infer<typeof reviewSchema>
/** Filtres : en ligne, masqués, sans réponse, avec réponse (P2-A), avec photos (R2). */
export type ReviewStatus = Review['status'] | 'unanswered' | 'answered' | 'photos'

export async function listReviews(status: ReviewStatus | null, shopId: string | null = null): Promise<Review[]> {
  const { data, error } = await supabase.rpc('admin_list_reviews', { p_status: status, p_limit: 200, p_shop_id: shopId })
  if (error) throw new Error(toFrench(error))
  return z.array(reviewSchema).parse(data)
}

const reviewStatsSchema = z.object({
  total: z.number(),
  average: z.number().nullable(),
  hidden: z.number(),
  low: z.number(),
  with_photos: z.number(),
  unanswered: z.number(),
  by_rating: z.record(z.string(), z.number()),
})
/** Moyenne, répartition et ce qui attend (lot 3, maquette L3-7). */
export async function getReviewStats() {
  const { data, error } = await supabase.rpc('admin_review_stats')
  if (error) throw new Error(toFrench(error))
  return reviewStatsSchema.parse(data)
}

export async function setReviewVisibility(id: string, visible: boolean, reason?: string): Promise<void> {
  const { error } = await supabase.rpc('set_review_visibility', {
    p_id: id,
    p_visible: visible,
    p_reason: reason ?? null,
  })
  if (error) throw new Error(toFrench(error))
}

/** Réponse de la boutique (vide : réponse supprimée). Le client est prévenu à la première réponse. */
export async function replyToReview(id: string, reply: string): Promise<void> {
  const { error } = await supabase.rpc('admin_review_reply', { p_review_id: id, p_reply: reply.trim() || null })
  if (error) throw new Error(toFrench(error))
}

/** Liens signés (1 h) des photos d'avis, par chemin. */
export async function reviewPhotoUrls(paths: string[]): Promise<Record<string, string>> {
  if (paths.length === 0) return {}
  const { data, error } = await supabase.storage.from('review-photos').createSignedUrls(paths, 3600)
  if (error) throw new Error(toFrench(error))
  const out: Record<string, string> = {}
  for (const d of data ?? []) if (d.path && d.signedUrl) out[d.path] = d.signedUrl
  return out
}

/** Masque (motif obligatoire, communiqué au client) ou remet une seule photo (R2, Q3). */
export async function setPhotoVisibility(id: string, visible: boolean, reason?: string): Promise<void> {
  const { error } = await supabase.rpc('set_review_photo_visibility', {
    p_photo_id: id,
    p_visible: visible,
    p_reason: reason ?? null,
  })
  if (error) throw new Error(toFrench(error))
}

export const stars = (n: number) => '★'.repeat(n) + '☆'.repeat(5 - n)
