import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Notes de l'équipe sur un client (C14, D99) : jamais visibles du client. */
const noteSchema = z.object({
  id: z.string(),
  body: z.string(),
  created_at: z.string(),
  updated_at: z.string(),
  author_id: z.string().nullable(),
  author: z.string(),
  role: z.string().nullable(),
  can_edit: z.boolean(),
})
export type CustomerNote = z.infer<typeof noteSchema>

export async function getCustomerNotes(userId: string): Promise<{ items: CustomerNote[]; can_add: boolean }> {
  const { data, error } = await supabase.rpc('admin_customer_notes', { p_user_id: userId })
  if (error) throw new Error(toFrench(error))
  return z.object({ items: z.array(noteSchema), can_add: z.boolean() }).parse(data)
}

export async function saveCustomerNote(userId: string, body: string, id?: string): Promise<void> {
  const { error } = await supabase.rpc('admin_customer_note_save', {
    p_user_id: userId,
    p_body: body,
    p_id: id ?? null,
  })
  if (error) throw new Error(toFrench(error))
}

export async function deleteCustomerNote(id: string): Promise<void> {
  const { error } = await supabase.rpc('admin_customer_note_delete', { p_id: id })
  if (error) throw new Error(toFrench(error))
}
