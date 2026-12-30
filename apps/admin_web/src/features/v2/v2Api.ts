import { z } from 'zod'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import type { ReturnInfo } from '../../returns/api'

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
  /** Prénom seul, pour « Bonjour Moussa » (lot C1). */
  first_name: z.string().nullable().optional(),
  roles: z.array(z.string()),
  returns_open: z.number().nullable().optional(),
  payouts_pending: z.number().nullable().optional(),
  reports_open: z.number().nullable().optional(),
  badges_pending: z.number().nullable().optional(),
  brands_pending: z.number().nullable().optional(),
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
  /** Capture commune à plusieurs boutiques : l'équipe choisit les parties payées (29/12/2026). */
  group_wide: z.boolean().optional(),
  parts: z
    .array(
      z.object({
        id: z.string(),
        number: z.string(),
        shop: z.string(),
        due_fcfa: z.number(),
        awaiting_payment: z.boolean(),
        cod_enabled: z.boolean().default(false),
        intended: z.boolean(),
      }),
    )
    .nullish(),
})
export type ProofPart = NonNullable<z.infer<typeof proofSchema>['parts']>[number]
export type PendingProof = z.infer<typeof proofSchema>
export const fetchPendingProofs = () => rpc('pending_payment_proofs', undefined, z.array(proofSchema))
export const reviewProof = (id: string, accept: boolean, amount?: number, reason?: string, parts?: string[]) =>
  rpc(
    'review_payment_proof',
    { p_id: id, p_accept: accept, p_amount_fcfa: amount ?? null, p_reason: reason ?? null, ...(parts ? { p_parts: parts } : {}) },
    z.record(z.string(), z.unknown()),
  )
export async function proofUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from('payment-proofs').createSignedUrl(path, 600)
  if (error) throw new Error(toFrench(error))
  return data.signedUrl
}

/** Toutes les captures (validées, refusées, à vérifier), reliées aux commandes et aux clients (correction 19/12). */
export const PROOF_STATUSES = ['pending', 'validated', 'rejected'] as const
export type ProofStatus = (typeof PROOF_STATUSES)[number]
const proofRowSchema = proofSchema.extend({
  status: z.enum(PROOF_STATUSES),
  reject_reason: z.string().nullable().optional().default(null),
  reviewed_at: z.string().nullable().optional().default(null),
  reviewed_by: z.string().nullable().optional().default(null),
  receipt_number: z.string().nullable().optional().default(null),
  validated_fcfa: z.number().nullable().optional().default(null),
  customer_id: z.string().nullable().optional().default(null),
})
export type ProofRow = z.infer<typeof proofRowSchema>
const proofListSchema = z.object({
  counts: z.object({ all: z.number(), pending: z.number(), validated: z.number(), rejected: z.number() }),
  items: z.array(proofRowSchema),
})
export type ProofList = z.infer<typeof proofListSchema>
export const fetchProofList = (status: ProofStatus | null) =>
  rpc('admin_payment_proofs', { p_status: status, p_limit: 200, p_offset: 0 }, proofListSchema)

export const METHOD_NAMES = { orange_money: 'Orange Money', moov_money: 'Moov Money' } as const

// --- Retours ---------------------------------------------------------------------------------------------
export type ReturnBucket = 'to_decide' | 'at_shops' | 'to_finish' | 'done'
const returnListSchema = z.object({
  seller_hours: z.number(),
  counts: z.object({ to_decide: z.number(), at_shops: z.number(), to_finish: z.number(), done: z.number() }),
  items: z.array(z.custom<ReturnInfo>((v) => typeof v === 'object' && v !== null && 'stage' in v)),
})
export type ReturnList = z.infer<typeof returnListSchema>
/** File des retours de l'équipe (`admin_returns`, B11). */
export const fetchReturns = (filter: ReturnBucket | 'all') =>
  rpc('admin_returns', { p_filter: filter, p_limit: 200, p_offset: 0 }, returnListSchema)
export const decideReturn = (id: string, status: 'accepted' | 'rejected', note?: string) =>
  rpc('decide_return_request', { p_id: id, p_status: status, p_note: note?.trim() || null }, z.unknown())
export const finishReturn = (id: string, step: 'received' | 'refunded' | 'exchanged', note?: string, restock = false) =>
  rpc('return_step', { p_id: id, p_step: step, p_note: note?.trim() || null, p_restock: restock }, z.unknown())

// --- Bannières de l'accueil ------------------------------------------------------------------------------
const bannerSchema = z.object({
  id: z.string(),
  title: z.string(),
  subtitle: z.string().nullable(),
  image_path: z.string().nullable(),
  background: z.string(),
  link_kind: z.enum(['none', 'category', 'product', 'promo', 'newest', 'shop', 'shops']),
  link_value: z.string().nullable(),
  starts_at: z.string().nullable().default(null),
  ends_at: z.string().nullable(),
  /** Modèle (lot 4) ; [design_view] : le même, avec les noms, prix et photos. */
  design: z.record(z.string(), z.unknown()).nullable().default(null),
  design_view: z.record(z.string(), z.unknown()).nullable().default(null),
  position: z.number(),
  active: z.boolean(),
})
export type Banner = z.infer<typeof bannerSchema>
export type BannerInput = Omit<Banner, 'id' | 'design_view'>
export async function fetchBanners(): Promise<Banner[]> {
  const { data, error } = await supabase.from('home_banners').select('*, design_view').order('position')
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
  shop: 'Une boutique',
  shops: 'Les boutiques',
} as const

export const fcfa = (v: number) => `${v.toLocaleString('fr-FR').replace(/ |\s/g, ' ')} FCFA`

/** Recherches tendance de l'accueil (lot S1, M3) : mots des 7 derniers jours et mots masqués par l'équipe. */
const searchTrendsSchema = z.object({
  terms: z.array(z.object({ term: z.string(), hits: z.number(), shown: z.boolean() })),
  hidden: z.array(z.object({ term: z.string(), hidden_at: z.string(), hidden_by: z.string().nullable() })),
})
export type SearchTrends = z.infer<typeof searchTrendsSchema>
export const fetchSearchTrends = () => rpc('admin_search_trends', undefined, searchTrendsSchema)
export const setSearchTermHidden = (term: string, hidden: boolean) =>
  rpc('admin_set_search_term_hidden', { p_term: term, p_hidden: hidden }, z.unknown())
