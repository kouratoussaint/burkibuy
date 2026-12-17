import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Lot C4 : espèces détenues par chaque membre de l'équipe, remises à la boutique, clôture du jour. */
const personSchema = z.object({
  user_id: z.string(),
  name: z.string().nullable(),
  held_fcfa: z.number(),
  day_cash_fcfa: z.number(),
  day_mobile_fcfa: z.number(),
  day_handed_fcfa: z.number(),
  last_handover_at: z.string().nullable(),
})
const handoverSchema = z.object({
  id: z.string(),
  from_user: z.string(),
  from_name: z.string().nullable(),
  amount_fcfa: z.number(),
  received_by_name: z.string().nullable(),
  note: z.string().nullable(),
  created_at: z.string(),
  voided: z.boolean(),
  void_reason: z.string().nullable(),
})
const overviewSchema = z.object({
  can_manage: z.boolean(),
  day: z.string(),
  people: z.array(personSchema),
  handovers: z.array(handoverSchema),
})
export type CashOverview = z.infer<typeof overviewSchema>
export type CashPerson = z.infer<typeof personSchema>

export async function cashOverview(day: string | null): Promise<CashOverview> {
  const { data, error } = await supabase.rpc('cash_overview', { p_day: day })
  if (error) throw new Error(toFrench(error))
  return overviewSchema.parse(data)
}

export async function recordHandover(from: string, amount: number, note: string) {
  const { error } = await supabase.rpc('record_cash_handover', {
    p_from: from,
    p_amount: amount,
    p_note: note.trim() || null,
  })
  if (error) throw new Error(toFrench(error))
}

export async function voidHandover(id: string, reason: string) {
  const { error } = await supabase.rpc('void_cash_handover', { p_id: id, p_reason: reason })
  if (error) throw new Error(toFrench(error))
}

/** Totaux de la clôture du jour. */
export function dayTotals(people: CashPerson[]) {
  return people.reduce(
    (t, p) => ({
      cash: t.cash + p.day_cash_fcfa,
      mobile: t.mobile + p.day_mobile_fcfa,
      handed: t.handed + p.day_handed_fcfa,
      held: t.held + p.held_fcfa,
    }),
    { cash: 0, mobile: 0, handed: 0, held: 0 },
  )
}
