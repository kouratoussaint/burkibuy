import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Notifications (lot 6.6) : canaux en plus de l'in-app (M10) et modèles de messages,
 * réservés à notifications.manage (RLS et RPC). Mêmes règles que l'admin Android.
 */
export const CHANNELS = { push: 'Notifications push', whatsapp: 'WhatsApp', sms: 'SMS', email: 'E-mail' } as const
export type Channel = keyof typeof CHANNELS
export type Channels = Record<Channel, boolean>

/** Ce que fait chaque canal, ou ce qu'il lui manque pour être envoyé. */
export const CHANNEL_PROVIDERS: Record<Channel, string> = {
  push: 'Sur le téléphone, même application fermée',
  whatsapp: 'Fournisseur WhatsApp Business à choisir',
  sms: 'Fournisseur SMS à choisir',
  email: 'Par Brevo ; contenu réglé dans Paramètres, E-mails',
}

export const templateSchema = z.object({
  code: z.string(),
  category: z.string(),
  audience: z.enum(['client', 'team']),
  title_tpl: z.string(),
  body_tpl: z.string(),
  push_body_tpl: z.string(),
  active: z.boolean(),
  description: z.string(),
})
export type Template = z.infer<typeof templateSchema>

export async function listTemplates(): Promise<Template[]> {
  const { data, error } = await supabase.from('notification_templates').select('*').order('audience').order('code')
  if (error) throw new Error(toFrench(error))
  return z.array(templateSchema).parse(data)
}

export async function updateTemplate(
  code: string,
  input: Pick<Template, 'title_tpl' | 'body_tpl' | 'push_body_tpl' | 'active'>,
) {
  const { error } = await supabase.from('notification_templates').update(input).eq('code', code)
  if (error) throw new Error(toFrench(error))
}

export async function getChannels(): Promise<Channels> {
  const { data, error } = await supabase.rpc('get_notification_channels')
  if (error) throw new Error(toFrench(error))
  const v = (data ?? {}) as Partial<Channels>
  return { push: v.push === true, whatsapp: v.whatsapp === true, sms: v.sms === true, email: v.email === true }
}

export async function setChannels(channels: Channels) {
  const { error } = await supabase.rpc('set_notification_channels', { p_channels: channels })
  if (error) throw new Error(toFrench(error))
}
