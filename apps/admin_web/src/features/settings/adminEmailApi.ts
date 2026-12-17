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
