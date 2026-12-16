import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'

/** Console Web v2 (lot 10.8) : mêmes fonctions serveur que la console Android (lots 10.3 à 10.7). */

async function rpc<T>(fn: string, args: Record<string, unknown> | undefined, schema: z.ZodType<T>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args)
  if (error) throw new Error(toFrench(error))
  return schema.parse(data)
}

// --- Accueil : à traiter ----------------------------------------------------------------------------------
const overviewSchema = z.record(z.string(), z.unknown())
export type Overview = Record<string, unknown>
export const fetchOverview = () => rpc('console_overview', undefined, overviewSchema)
export const count = (o: Overview | undefined, key: string) =>
  typeof o?.[key] === 'number' ? (o[key] as number) : null

// --- En-tête de la console : nom, rôles, retours ouverts (console v3) ---------------------------------------------
const headerSchema = z.object({
  name: z.string().nullable(),
  roles: z.array(z.string()),
  returns_open: z.number().nullable().optional(),
})
export type ConsoleHeader = z.infer<typeof headerSchema>
export const fetchConsoleHeader = () => rpc('console_header', undefined, headerSchema)

// --- Captures de paiement --------------------------------------------------------------------------------
const proofSchema = z.object({
  id: z.string(),
  order_id: z.string(),
  number: z.string(),
  method: z.enum(['orange_money', 'moov_money']),
  amount_fcfa: z.number(),
  image_path: z.string().nullable(),
  created_at: z.string(),
  customer: z.string(),
  balance_fcfa: z.number(),
})
export type PendingProof = z.infer<typeof proofSchema>
export const fetchPendingProofs = () => rpc('pending_payment_proofs', undefined, z.array(proofSchema))
export const reviewProof = (id: string, accept: boolean, amount?: number, reason?: string) =>
  rpc(
    'review_payment_proof',
    { p_id: id, p_accept: accept, p_amount_fcfa: amount ?? null, p_reason: reason ?? null },
    z.record(z.string(), z.unknown()),
  )
export async function proofUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from('payment-proofs').createSignedUrl(path, 600)
  if (error) throw new Error(toFrench(error))
  return data.signedUrl
}
export const METHOD_NAMES = { orange_money: 'Orange Money', moov_money: 'Moov Money' } as const

// --- Retours ---------------------------------------------------------------------------------------------
const returnSchema = z.object({
  id: z.string(),
  order_id: z.string(),
  reason: z.enum(['defective', 'not_conforming', 'size']),
  wish: z.enum(['exchange', 'refund']),
  description: z.string().nullable(),
  status: z.enum(['pending', 'accepted', 'rejected', 'closed']),
  staff_note: z.string().nullable(),
  created_at: z.string(),
  orders: z.object({ number: z.string() }).nullable(),
})
export type ReturnRequest = z.infer<typeof returnSchema>
export const RETURN_REASONS = {
  defective: 'Article défectueux',
  not_conforming: 'Non conforme',
  size: 'Taille qui ne convient pas',
} as const
export async function fetchOpenReturns(): Promise<ReturnRequest[]> {
  const { data, error } = await supabase
    .from('return_requests')
    .select('id, order_id, reason, wish, description, status, staff_note, created_at, orders(number)')
    .in('status', ['pending', 'accepted'])
    .order('created_at')
  if (error) throw new Error(toFrench(error))
  return z.array(returnSchema).parse(data)
}
export const decideReturn = (id: string, status: 'accepted' | 'rejected' | 'closed', note?: string) =>
  rpc('decide_return_request', { p_id: id, p_status: status, p_note: note ?? null }, z.unknown())

// --- Bannières de l'accueil ------------------------------------------------------------------------------
const bannerSchema = z.object({
  id: z.string(),
  title: z.string(),
  subtitle: z.string().nullable(),
  image_path: z.string().nullable(),
  background: z.string(),
  link_kind: z.enum(['none', 'category', 'product', 'promo', 'newest']),
  link_value: z.string().nullable(),
  ends_at: z.string().nullable(),
  position: z.number(),
  active: z.boolean(),
})
export type Banner = z.infer<typeof bannerSchema>
export type BannerInput = Omit<Banner, 'id'>
export async function fetchBanners(): Promise<Banner[]> {
  const { data, error } = await supabase.from('home_banners').select().order('position')
  if (error) throw new Error(toFrench(error))
  return z.array(bannerSchema).parse(data)
}
export async function saveBanner(input: BannerInput, id?: string): Promise<void> {
  const q = id ? supabase.from('home_banners').update(input).eq('id', id) : supabase.from('home_banners').insert(input)
  const { error } = await q
  if (error) throw new Error(toFrench(error))
}
export async function deleteBanner(id: string): Promise<void> {
  const { error } = await supabase.from('home_banners').delete().eq('id', id)
  if (error) throw new Error(toFrench(error))
}
export async function uploadBannerImage(file: File): Promise<string> {
  const ext = file.type === 'image/png' ? 'png' : 'jpg'
  const path = `banners/${crypto.randomUUID().replaceAll('-', '')}.${ext}`
  const { error } = await supabase.storage
    .from('catalog-public')
    .upload(path, file, { contentType: ext === 'png' ? 'image/png' : 'image/jpeg', cacheControl: '31536000' })
  if (error) throw new Error(toFrench(error))
  return path
}
export const LINK_LABELS = {
  none: 'Sans lien',
  promo: 'Promotions',
  newest: 'Nouveautés',
  category: 'Une catégorie',
  product: 'Un article',
} as const

export const fcfa = (v: number) => `${v.toLocaleString('fr-FR').replace(/ |\s/g, ' ')} FCFA`
