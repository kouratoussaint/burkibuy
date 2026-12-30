import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/**
 * Clients (lot 8.4). Indicateurs : commandes (annulées comprises) ; montant commandé = commandes non annulées ;
 * montant encaissé = encaissements non annulés ; reste à payer = commandé non encore encaissé.
 */
const statsShape = {
  orders_count: z.number(),
  cancelled_count: z.number(),
  ordered_fcfa: z.number(),
  paid_fcfa: z.number(),
  balance_fcfa: z.number(),
  last_order_at: z.string().nullable(),
}

const rowSchema = z.object({
  id: z.string(),
  name: z.string().nullable(),
  email: z.string().nullable(),
  whatsapp: z.string().nullable(),
  status: z.enum(['active', 'suspended']),
  created_at: z.string(),
  ...statsShape,
})
export type CustomerRow = z.infer<typeof rowSchema>

const listSchema = z.object({ total: z.number(), items: z.array(rowSchema) })
export type CustomerList = z.infer<typeof listSchema>

const detailSchema = z.object({
  /** P2-A : nombre de notes de l'équipe sur ce client. */
  notes_count: z.number().optional(),
  // Fenêtre du client (lot 3).
  rating_avg: z.number().nullable().optional(),
  insights: z.object({ preferred_payment: z.string().nullable() }).optional(),
  titles: z.record(z.string(), z.string()).optional(),
  id: z.string(),
  name: z.string().nullable(),
  email: z.string().nullable(),
  whatsapp: z.string().nullable(),
  /** Facultatif, vu par l'équipe seulement (lot 5). */
  gender: z.enum(['female', 'male']).nullable().optional(),
  status: z.enum(['active', 'suspended']),
  created_at: z.string(),
  profile_completed: z.boolean(),
  is_staff: z.boolean(),
  reviews_count: z.number(),
  reviews: z
    .array(z.object({ rating: z.number(), comment: z.string().nullable(), created_at: z.string(), status: z.string(), product_name: z.string() }))
    .optional(),
  can_manage: z.boolean(),
  stats: z.object(statsShape),
  addresses: z.array(
    z.object({
      id: z.string(),
      label: z.string().nullable().optional(),
      city: z.string(),
      district: z.string().nullable().optional(),
      sector: z.string().nullable().optional(),
      landmark: z.string().nullable().optional(),
      phone: z.string().nullable().optional(),
      is_default: z.boolean(),
    }),
  ),
  orders: z.array(
    z.object({
      id: z.string(),
      number: z.string(),
      status: z.string(),
      total_fcfa: z.number(),
      due_fcfa: z.number().optional(),
      paid_fcfa: z.number(),
      articles: z.number(),
      created_at: z.string(),
    }),
  ),
})
export type CustomerDetail = z.infer<typeof detailSchema>

export const SORT_LABELS = {
  recent: 'Dernière commande',
  new: 'Inscription récente',
  orders: 'Nombre de commandes',
  amount: 'Montant commandé',
  name: 'Nom',
} as const
export type CustomerSort = keyof typeof SORT_LABELS

export const PAGE_SIZE = 50

export type CustomerFilter = 'all' | 'buyers' | 'owing' | 'suspended'

export async function listCustomers(search: string, sort: CustomerSort, page: number, filter: CustomerFilter = 'all'): Promise<CustomerList> {
  const { data, error } = await supabase.rpc('admin_list_customers', {
    p_search: search.trim() || null,
    p_sort: sort,
    p_limit: PAGE_SIZE,
    p_offset: page * PAGE_SIZE,
    p_filter: filter,
  })
  if (error) throw new Error(toFrench(error))
  return listSchema.parse(data)
}

export async function getCustomer(id: string): Promise<CustomerDetail> {
  const { data, error } = await supabase.rpc('admin_get_customer', { p_user_id: id })
  if (error) throw new Error(toFrench(error))
  return detailSchema.parse(data)
}

export async function setCustomerStatus(id: string, suspended: boolean): Promise<void> {
  const { error } = await supabase.rpc('set_profile_status', {
    p_user_id: id,
    p_status: suspended ? 'suspended' : 'active',
  })
  if (error) throw new Error(toFrench(error))
}

export const day = (iso: string) => new Date(iso).toLocaleDateString('fr-FR')
