import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** E-mails à l'administrateur (Brevo) : adresses, expéditeur, actions cochées, état des envois. */
const schema = z.object({
  recipients: z.array(z.string()),
  sender: z.string().nullable(),
  configured: z.boolean(),
  events: z.array(z.object({ code: z.string(), label: z.string(), group: z.string(), enabled: z.boolean() })),
  sent_7d: z.number(),
  pending: z.number(),
  failed_7d: z.number(),
  last_sent_at: z.string().nullable(),
  last_error: z.string().nullable(),
})
export type AdminEmailSettings = z.infer<typeof schema>

export interface AdminEmailDraft {
  recipients: string
  sender: string
  events: Record<string, boolean>
}

export async function getAdminEmail(): Promise<AdminEmailSettings> {
  const { data, error } = await supabase.rpc('admin_email_settings')
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}

export const toDraft = (s: AdminEmailSettings): AdminEmailDraft => ({
  recipients: s.recipients.join('\n'),
  sender: s.sender ?? '',
  events: Object.fromEntries(s.events.map((e) => [e.code, e.enabled])),
})

/** Adresses saisies une par ligne (ou séparées par des virgules). */
export const parseRecipients = (raw: string) =>
  raw
    .split(/[\n,;]/)
    .map((s) => s.trim())
    .filter(Boolean)

export async function saveAdminEmail(d: AdminEmailDraft): Promise<void> {
  const { error } = await supabase.rpc('admin_email_save', {
    p_config: { recipients: parseRecipients(d.recipients), sender: d.sender.trim() || null, events: d.events },
  })
  if (error) throw new Error(toFrench(error))
}

export async function sendTestEmail(): Promise<void> {
  const { error } = await supabase.rpc('admin_email_test')
  if (error) throw new Error(toFrench(error))
}

/* ------------------------------------------------------------------------------------------------------------------
 * Modèles d'e-mails (ME2) : objet et texte modifiables avec balises, pied de page commun, aperçu, test.
 * ---------------------------------------------------------------------------------------------------------------- */
const tagSchema = z.object({ tag: z.string(), family: z.string(), label: z.string() })
export type EmailTag = z.infer<typeof tagSchema>

const templateSchema = z.object({
  event: z.string(),
  label: z.string(),
  group: z.string(),
  /** E-mails aux clients : envoi activé pour ce modèle. */
  enabled: z.boolean().optional(),
  subject: z.string(),
  body: z.string(),
  show_button: z.boolean(),
  modified: z.boolean(),
  default_subject: z.string(),
  default_body: z.string(),
  tags: z.array(tagSchema),
})
export type EmailTemplate = z.infer<typeof templateSchema>

const templatesSchema = z.object({ footer: z.string().nullable(), templates: z.array(templateSchema) })
export type EmailTemplates = z.infer<typeof templatesSchema>

const previewSchema = z.object({
  subject: z.string(),
  body: z.string(),
  footer: z.string(),
  articles: z
    .array(z.object({ article: z.string(), variante: z.string().nullable(), quantite: z.number(), prix: z.string() }))
    .nullable(),
  values: z.record(z.string(), z.string()).nullable(),
  /** E-mails aux clients : lien du bouton, mention automatique, lien de désabonnement (promotions). */
  link: z.string().nullable().optional(),
  button: z.string().nullable().optional(),
  notice: z.string().nullable().optional(),
  unsubscribe: z.boolean().optional(),
})
export type EmailPreview = z.infer<typeof previewSchema>

/** Familles de balises, dans l'ordre du menu « Insérer une information ». */
export const TAG_FAMILIES: Record<string, string> = {
  client: 'Client',
  commande: 'Commande',
  paiement: 'Paiement',
  fidelite: 'Fidélité',
  article: 'Article',
  annonce: 'Annonce',
  reponse: 'Réponse',
  avis: 'Avis',
  retour: 'Retour',
  stock: 'Stock',
  caisse: 'Caisse',
  promo: 'Code promo',
  boutique: 'Boutique',
  action: 'Action',
}

export async function getTemplates(): Promise<EmailTemplates> {
  const { data, error } = await supabase.rpc('admin_email_templates_list')
  if (error) throw new Error(toFrench(error))
  return templatesSchema.parse(data)
}

export async function previewTemplate(
  event: string,
  subject: string,
  body: string,
  footer?: string,
): Promise<EmailPreview> {
  const { data, error } = await supabase.rpc('admin_email_preview', {
    p_event: event,
    p_subject: subject,
    p_body: body,
    p_footer: footer ?? null,
  })
  if (error) throw new Error(toFrench(error))
  return previewSchema.parse(data)
}

export async function saveTemplate(event: string, subject: string, body: string, showButton: boolean): Promise<void> {
  const { error } = await supabase.rpc('admin_email_template_save', {
    p_event: event,
    p_subject: subject,
    p_body: body,
    p_show_button: showButton,
  })
  if (error) throw new Error(toFrench(error))
}

export async function resetTemplate(event: string): Promise<void> {
  const { error } = await supabase.rpc('admin_email_template_reset', { p_event: event })
  if (error) throw new Error(toFrench(error))
}

export async function saveFooter(footer: string): Promise<void> {
  const { error } = await supabase.rpc('admin_email_footer_save', { p_footer: footer })
  if (error) throw new Error(toFrench(error))
}

export async function testTemplate(event: string): Promise<void> {
  const { error } = await supabase.rpc('admin_email_template_test', { p_event: event })
  if (error) throw new Error(toFrench(error))
}
