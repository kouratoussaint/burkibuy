import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import type { EmailPreview, EmailTemplates } from './adminEmailApi'

/** E-mails aux clients (D96, maquettes EC) : réglages, quota Brevo du jour, modèles. */
const schema = z.object({
  enabled: z.boolean(),
  sender: z.string().nullable(),
  reply_to: z.string().nullable(),
  attach_receipt: z.boolean(),
  button_url: z.string().nullable().optional().default(null),
  button_label: z.string().optional().default('Ouvrir l’application'),
  daily_limit: z.number(),
  usage: z.object({
    limit: z.number(),
    team: z.number(),
    orders: z.number(),
    promotions: z.number(),
    account: z.number(),
  }),
  account_smtp: z.boolean(),
  configured: z.boolean(),
  events: z.array(z.object({ code: z.string(), label: z.string(), group: z.string(), enabled: z.boolean() })),
  pending: z.number(),
  failed_7d: z.number(),
  last_error: z.string().nullable(),
})
export type ClientEmailSettings = z.infer<typeof schema>

export interface ClientEmailDraft {
  enabled: boolean
  replyTo: string
  attachReceipt: boolean
  /** Bouton des e-mails (B73) : lien (vide : celui de l'application) et texte. */
  buttonUrl: string
  buttonLabel: string
  dailyLimit: string
  events: Record<string, boolean>
}

export const toClientDraft = (s: ClientEmailSettings): ClientEmailDraft => ({
  enabled: s.enabled,
  replyTo: s.reply_to ?? '',
  attachReceipt: s.attach_receipt,
  buttonUrl: s.button_url ?? '',
  buttonLabel: s.button_label,
  dailyLimit: String(s.daily_limit),
  events: Object.fromEntries(s.events.map((e) => [e.code, e.enabled])),
})

/** Envoyés aujourd'hui, tous e-mails confondus (compte, commandes, promotions, équipe). */
export const usedToday = (u: ClientEmailSettings['usage']) => u.account + u.orders + u.promotions + u.team

export async function getClientEmail(): Promise<ClientEmailSettings> {
  const { data, error } = await supabase.rpc('client_email_settings')
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}

export async function saveClientEmail(d: ClientEmailDraft): Promise<void> {
  const limit = Number(d.dailyLimit)
  if (!Number.isInteger(limit) || limit < 1) throw new Error('E-mails par jour : un nombre entier positif.')
  const { error } = await supabase.rpc('client_email_save', {
    p_config: {
      enabled: d.enabled,
      reply_to: d.replyTo.trim() || null,
      attach_receipt: d.attachReceipt,
      button_url: d.buttonUrl.trim(),
      button_label: d.buttonLabel.trim(),
      daily_limit: limit,
      events: d.events,
    },
  })
  if (error) throw new Error(toFrench(error))
}

/* ------------------------------------------------------------------------------------------------------------------
 * Modèles (même éditeur que les e-mails à l'administrateur)
 * ---------------------------------------------------------------------------------------------------------------- */
const tagSchema = z.object({ tag: z.string(), family: z.string(), label: z.string() })
const templatesSchema = z.object({
  footer: z.string().nullable(),
  templates: z.array(
    z.object({
      event: z.string(),
      label: z.string(),
      group: z.string(),
      enabled: z.boolean(),
      subject: z.string(),
      body: z.string(),
      show_button: z.boolean(),
      modified: z.boolean(),
      default_subject: z.string(),
      default_body: z.string(),
      tags: z.array(tagSchema),
    }),
  ),
})
const previewSchema = z.object({
  subject: z.string(),
  body: z.string(),
  footer: z.string(),
  articles: z
    .array(z.object({ article: z.string(), variante: z.string().nullable(), quantite: z.number(), prix: z.string() }))
    .nullable(),
  values: z.record(z.string(), z.string()).nullable(),
  link: z.string().nullable(),
  notice: z.string().nullable(),
  unsubscribe: z.boolean(),
})

export async function getClientTemplates(): Promise<EmailTemplates> {
  const { data, error } = await supabase.rpc('client_email_templates_list')
  if (error) throw new Error(toFrench(error))
  return templatesSchema.parse(data)
}

export async function previewClientTemplate(
  event: string,
  subject: string,
  body: string,
  footer?: string,
): Promise<EmailPreview> {
  const { data, error } = await supabase.rpc('client_email_preview', {
    p_event: event,
    p_subject: subject,
    p_body: body,
    p_footer: footer ?? null,
  })
  if (error) throw new Error(toFrench(error))
  return previewSchema.parse(data)
}

const call = async (name: string, args: Record<string, unknown>) => {
  const { error } = await supabase.rpc(name, args)
  if (error) throw new Error(toFrench(error))
}
export const saveClientTemplate = (event: string, subject: string, body: string, showButton: boolean) =>
  call('client_email_template_save', { p_event: event, p_subject: subject, p_body: body, p_show_button: showButton })
export const resetClientTemplate = (event: string) => call('client_email_template_reset', { p_event: event })
export const saveClientFooter = (footer: string) => call('client_email_footer_save', { p_footer: footer })
export const testClientTemplate = (event: string) => call('client_email_template_test', { p_event: event })
export const setClientEvent = (event: string, enabled: boolean) =>
  call('client_email_set_event', { p_event: event, p_enabled: enabled })

/* ------------------------------------------------------------------------------------------------------------------
 * Fiche client : adresse, choix du client, e-mails envoyés
 * ---------------------------------------------------------------------------------------------------------------- */
const customerSchema = z.object({
  email: z.string().nullable(),
  source: z.enum(['compte', 'fiche']).nullable(),
  orders: z.boolean(),
  promotions: z.boolean(),
  can_edit: z.boolean(),
  items: z.array(
    z.object({
      id: z.number(),
      created_at: z.string(),
      sent_at: z.string().nullable(),
      event: z.string(),
      label: z.string().nullable(),
      subject: z.string().nullable(),
      status: z.enum(['pending', 'sent', 'failed', 'skipped']),
      reason: z.string().nullable(),
      order_id: z.string().nullable(),
    }),
  ),
})
export type CustomerEmails = z.infer<typeof customerSchema>

export async function getCustomerEmails(userId: string): Promise<CustomerEmails> {
  const { data, error } = await supabase.rpc('admin_customer_emails', { p_user_id: userId })
  if (error) throw new Error(toFrench(error))
  return customerSchema.parse(data)
}

export const setCustomerEmail = (userId: string, email: string) =>
  call('admin_set_customer_email', { p_user_id: userId, p_email: email.trim() || null })

/** État d'un e-mail envoyé, pour la fiche client. */
export function emailStatus(i: CustomerEmails['items'][number]): { text: string; tone: 'ok' | 'mute' | 'red' } {
  if (i.status === 'sent') return { text: 'Envoyé', tone: 'ok' }
  if (i.status === 'pending') return { text: 'En attente', tone: 'mute' }
  if (i.status === 'skipped') return { text: `Non envoyé : ${(i.reason ?? '').toLowerCase()}`, tone: 'mute' }
  return { text: 'Échec', tone: 'red' }
}
