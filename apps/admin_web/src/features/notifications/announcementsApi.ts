import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Lot C5 : annonces aux clients (catégorie Promotions), avec limite par semaine. */
export type Audience = 'all' | 'loyal' | 'favorites'
export const AUDIENCE_LABELS: Record<Audience, string> = {
  all: 'Tous les clients',
  loyal: 'Clients fidèles',
  favorites: 'Clients qui ont mis un article en favori',
}

const previewSchema = z.object({ recipients: z.number(), weekly_max: z.number(), sent_this_week: z.number() })
export type AnnouncementPreview = z.infer<typeof previewSchema>
const itemSchema = z.object({
  id: z.string(),
  title: z.string(),
  message: z.string(),
  audience: z.enum(['all', 'loyal', 'favorites']),
  product: z.string().nullable(),
  recipients: z.number(),
  sent_by: z.string().nullable(),
  sent_at: z.string(),
})
export type Announcement = z.infer<typeof itemSchema>

export async function previewAnnouncement(audience: Audience, productId: string | null) {
  const { data, error } = await supabase.rpc('announcement_preview', { p_audience: audience, p_product_id: productId })
  if (error) throw new Error(toFrench(error))
  return previewSchema.parse(data)
}

export async function sendAnnouncement(title: string, message: string, audience: Audience, productId: string | null) {
  const { data, error } = await supabase.rpc('send_announcement', {
    p_title: title.trim(),
    p_message: message.trim(),
    p_audience: audience,
    p_product_id: productId,
  })
  if (error) throw new Error(toFrench(error))
  return z.object({ recipients: z.number() }).parse(data)
}

export async function listAnnouncements(): Promise<Announcement[]> {
  const { data, error } = await supabase.rpc('list_announcements')
  if (error) throw new Error(toFrench(error))
  return z.array(itemSchema).parse(data ?? [])
}
