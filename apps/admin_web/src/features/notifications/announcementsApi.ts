import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Lot C5 : annonces aux clients (catégorie Promotions), avec limite par semaine. */
export type Audience = 'all' | 'loyal' | 'favorites' | 'sellers'
export const AUDIENCE_LABELS: Record<Audience, string> = {
  all: 'Tous les clients',
  loyal: 'Clients fidèles',
  favorites: 'Clients qui ont mis un article en favori',
  sellers: 'Vendeurs',
}

/** Page ouverte par l'annonce. */
export type Target = 'home' | 'promo' | 'new' | 'shops' | 'product'
export const TARGET_LABELS: Record<Target, string> = {
  home: 'L’accueil',
  promo: 'La page Promo',
  new: 'Les nouveautés',
  shops: 'Les boutiques',
  product: 'Un article',
}

const previewSchema = z.object({ recipients: z.number(), weekly_max: z.number(), sent_this_week: z.number() })
export type AnnouncementPreview = z.infer<typeof previewSchema>
const itemSchema = z.object({
  id: z.string(),
  title: z.string(),
  message: z.string(),
  audience: z.enum(['all', 'loyal', 'favorites', 'sellers']),
  product: z.string().nullable(),
  recipients: z.number(),
  sent_by: z.string().nullable(),
  /** Date d'envoi, ou date prévue si elle est programmée. */
  sent_at: z.string(),
  target: z.enum(['home', 'promo', 'new', 'shops', 'product']).default('home'),
  scheduled: z.boolean().default(false),
  received: z.number().default(0),
  read: z.number().default(0),
})
export type Announcement = z.infer<typeof itemSchema>

export async function previewAnnouncement(audience: Audience, productId: string | null) {
  const { data, error } = await supabase.rpc('announcement_preview', { p_audience: audience, p_product_id: productId })
  if (error) throw new Error(toFrench(error))
  return previewSchema.parse(data)
}

export async function sendAnnouncement(a: { title: string; message: string; audience: Audience; productId: string | null; target: Target; at: string | null }) {
  const { data, error } = await supabase.rpc('send_announcement', {
    p_title: a.title.trim(),
    p_message: a.message.trim(),
    p_audience: a.audience,
    p_product_id: a.productId,
    p_target: a.target,
    p_at: a.at,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ recipients: z.number() }).parse(data)
}

export async function cancelAnnouncement(id: string): Promise<void> {
  const { error } = await supabase.rpc('cancel_announcement', { p_id: id })
  if (error) throw new Error(toFrench(error))
}

export async function listAnnouncements(): Promise<Announcement[]> {
  const { data, error } = await supabase.rpc('list_announcements')
  if (error) throw new Error(toFrench(error))
  return z.array(itemSchema).parse(data ?? [])
}
