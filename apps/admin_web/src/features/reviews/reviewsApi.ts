import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Avis clients (lot 7.3) : modération réservée à catalog.manage (RPC). Mêmes règles que l'admin Android :
 * un avis masqué garde son motif, communiqué au client.
 */
export const reviewSchema = z.object({
  id: z.string(),
  rating: z.number().int().min(1).max(5),
  comment: z.string().nullable(),
  status: z.enum(['visible', 'hidden']),
  hidden_reason: z.string().nullable(),
  created_at: z.string(),
  product_id: z.string(),
  product_name: z.string(),
  author: z.string(),
  order_number: z.string(),
  // P2-A (C11) : réponse publique de la boutique.
  reply: z.string().nullable().optional(),
  replied_at: z.string().nullable().optional(),
})
export type Review = z.infer<typeof reviewSchema>
/** Filtres : en ligne, masqués, sans réponse, avec réponse (P2-A). */
export type ReviewStatus = Review['status'] | 'unanswered' | 'answered'

export async function listReviews(status: ReviewStatus | null): Promise<Review[]> {
  const { data, error } = await supabase.rpc('admin_list_reviews', { p_status: status, p_limit: 200 })
  if (error) throw new Error(toFrench(error))
  return z.array(reviewSchema).parse(data)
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

export const stars = (n: number) => '★'.repeat(n) + '☆'.repeat(5 - n)
