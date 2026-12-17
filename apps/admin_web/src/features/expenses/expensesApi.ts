import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Dépenses (P2-B, C9, D101) : permission « Dépenses ». Une dépense annulée reste listée, hors des totaux. */
export const EXPENSE_METHODS = {
  cash: 'Espèces',
  orange_money: 'Orange Money',
  moov_money: 'Moov Money',
  transfer: 'Virement',
} as const
export type ExpenseMethod = keyof typeof EXPENSE_METHODS

const categorySchema = z.object({ id: z.string(), name: z.string(), active: z.boolean(), used: z.boolean() })
export type ExpenseCategory = z.infer<typeof categorySchema>

export async function listExpenseCategories(): Promise<ExpenseCategory[]> {
  const { data, error } = await supabase.rpc('expense_categories_list')
  if (error) throw new Error(toFrench(error))
  return z.array(categorySchema).parse(data)
}

export async function saveExpenseCategories(
  items: { id?: string | null; name: string; active: boolean }[],
): Promise<ExpenseCategory[]> {
  const { data, error } = await supabase.rpc('expense_categories_save', { p_items: items })
  if (error) throw new Error(toFrench(error))
  return z.array(categorySchema).parse(data)
}

const expenseSchema = z.object({
  id: z.string(),
  spent_on: z.string(),
  amount_fcfa: z.number(),
  category_id: z.string(),
  category: z.string(),
  method: z.enum(['cash', 'orange_money', 'moov_money', 'transfer']),
  note: z.string().nullable(),
  proof_path: z.string().nullable(),
  created_by_name: z.string().nullable(),
  cancelled_at: z.string().nullable(),
  cancel_reason: z.string().nullable(),
  cancelled_by_name: z.string().nullable(),
})
export type Expense = z.infer<typeof expenseSchema>
const listSchema = z.object({
  total_fcfa: z.number(),
  count: z.number(),
  cancelled: z.number(),
  by_category: z.array(z.object({ name: z.string(), amount_fcfa: z.number() })),
  items: z.array(expenseSchema),
})
export type ExpenseList = z.infer<typeof listSchema>

export async function listExpenses(f: {
  from: string
  to: string
  categoryId?: string | null
  method?: ExpenseMethod | null
}): Promise<ExpenseList> {
  const { data, error } = await supabase.rpc('expenses_list', {
    p_from: f.from,
    p_to: f.to,
    p_category_id: f.categoryId ?? null,
    p_method: f.method ?? null,
  })
  if (error) throw new Error(toFrench(error))
  return listSchema.parse(data)
}

export interface ExpenseInput {
  id?: string | null
  spentOn: string
  amount: number
  categoryId: string
  method: ExpenseMethod
  note?: string
  proofPath?: string | null
}
export async function saveExpense(e: ExpenseInput): Promise<string> {
  const { data, error } = await supabase.rpc('expense_save', {
    p_id: e.id ?? null,
    p_spent_on: e.spentOn,
    p_amount: e.amount,
    p_category_id: e.categoryId,
    p_method: e.method,
    p_note: e.note || null,
    p_proof_path: e.proofPath ?? null,
  })
  if (error) throw new Error(toFrench(error))
  return z.string().parse(data)
}

export async function cancelExpense(id: string, reason: string): Promise<void> {
  const { error } = await supabase.rpc('expense_cancel', { p_id: id, p_reason: reason })
  if (error) throw new Error(toFrench(error))
}
