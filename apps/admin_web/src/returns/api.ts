import { supabase } from '../lib/supabase'
import { rpc, SiteError } from '../site/api'
import { dateTime, money, type Tone } from '../site/format'

/** Retours (B11, B45, B57), partagés par le site, « Ma boutique » et la console. La base décide de l'étape et des droits. */

export type Stage = 'shop' | 'team' | 'refused' | 'to_receive' | 'to_refund' | 'to_exchange' | 'rejected' | 'closed'
export interface ReturnMessage {
  author: 'client' | 'shop' | 'team'
  body: string | null
  photo: string | null
  at: string
}
export interface ReturnInfo {
  id: string
  order_id: string
  order_item_id: string
  order_number: string
  stage: Stage
  reason: 'defective' | 'not_conforming' | 'size'
  wish: 'exchange' | 'refund'
  created_at: string
  due_at: string | null
  why: 'no_answer' | 'contest' | 'problem' | null
  contest_until: string | null
  decided_at: string | null
  decided_by: 'shop' | 'team' | null
  note: string | null
  received_at: string | null
  closed_at: string | null
  refund_fcfa: number
  refund_by: 'shop' | 'team'
  refund_ref: string | null
  delivered_at: string | null
  client_pays: boolean
  shop: { id: string; name: string; city: string | null; is_platform: boolean }
  item: { name: string; quantity: number; total_fcfa: number; thumb: string | null; options: string | null }
  customer: string | null
  customer_id: string | null
  phone: string | null
  thread: ReturnMessage[]
}
export type ReturnStep = 'received' | 'refunded' | 'exchanged' | 'problem'

export const REASONS: Record<string, string> = {
  defective: 'Article défectueux',
  not_conforming: 'Article non conforme (modèle, couleur, taille)',
  size: 'La taille ne convient pas',
}
export const WISHES: Record<string, string> = { exchange: 'Un échange', refund: 'Un remboursement' }

export const returnStep = (id: string, step: ReturnStep, more: { note?: string; restock?: boolean } = {}) =>
  rpc<ReturnInfo>('return_step', { p_id: id, p_step: step, p_note: more.note?.trim() || null, p_restock: more.restock ?? false })
export const getMyReturns = (orderId?: string) => rpc<ReturnInfo[]>('my_returns', { p_order_id: orderId ?? null })

/** Envoie la photo d'un retour dans le dossier de la commande et rend son chemin. */
export async function sendReturnPhoto(orderId: string, file: File): Promise<string> {
  const path = `${orderId}/${crypto.randomUUID().replaceAll('-', '')}.${file.type === 'image/png' ? 'png' : 'jpg'}`
  const { error } = await supabase.storage.from('return-photos').upload(path, file, { contentType: file.type })
  if (error) throw new SiteError('Envoi de la photo impossible (JPEG ou PNG, 10 Mo au plus).')
  return path
}
export async function askReturn(orderId: string, itemId: string, reason: string, wish: string, text: string, file: File | null): Promise<void> {
  const path = file ? await sendReturnPhoto(orderId, file) : null
  await rpc('create_return_request', { p_order_item_id: itemId, p_reason: reason, p_wish: wish, p_description: text.trim() || null, p_photo_path: path })
}
export async function contestReturn(r: ReturnInfo, text: string, file: File | null): Promise<ReturnInfo> {
  const path = file ? await sendReturnPhoto(r.order_id, file) : null
  return rpc<ReturnInfo>('contest_return', { p_id: r.id, p_note: text.trim(), p_photo_path: path })
}
export async function returnPhotoUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from('return-photos').createSignedUrl(path, 3600)
  if (error) throw new SiteError('Photo indisponible.')
  return data.signedUrl
}

/** Ce que voit le client. */
export function clientStage(r: ReturnInfo): { label: string; tone: Tone } {
  switch (r.stage) {
    case 'shop':
      return { label: 'En attente du vendeur', tone: 'wait' }
    case 'team':
      return { label: r.shop.is_platform ? 'En attente de réponse' : 'BurkiBuy décide', tone: 'wait' }
    case 'to_receive':
      return { label: 'Accepté', tone: 'ok' }
    case 'to_refund':
      return { label: 'Remboursement en cours', tone: 'move' }
    case 'to_exchange':
      return { label: 'Échange en cours', tone: 'move' }
    case 'closed':
      return { label: 'Terminé', tone: 'ok' }
    default:
      return { label: 'Refusé', tone: 'bad' }
  }
}
/** Ce que voit le vendeur. */
export function shopStage(r: ReturnInfo, now = new Date()): { label: string; tone: Tone } {
  switch (r.stage) {
    case 'shop': {
      const left = timeLeft(r.due_at, now)
      return { label: left ? `Reste ${left}` : 'Délai passé', tone: r.due_at && new Date(r.due_at).getTime() - now.getTime() > 12 * 3_600_000 ? 'wait' : 'bad' }
    }
    case 'team':
      return { label: 'BurkiBuy décide', tone: 'wait' }
    case 'refused':
      return { label: 'Refusé, contestable', tone: 'off' }
    case 'rejected':
      return { label: 'Refusé', tone: 'off' }
    case 'to_receive':
      return { label: 'Article à recevoir', tone: 'move' }
    case 'to_refund':
      return r.refund_by === 'shop' ? { label: 'À rembourser', tone: 'wait' } : { label: 'BurkiBuy rembourse', tone: 'move' }
    case 'to_exchange':
      return { label: 'À échanger', tone: 'wait' }
    default:
      return { label: 'Terminé', tone: 'ok' }
  }
}
/** Ce que voit l'équipe de BurkiBuy. */
export function teamStage(r: ReturnInfo, hours = 48): { label: string; tone: Tone } {
  switch (r.stage) {
    case 'team':
      return r.why === 'contest'
        ? { label: 'Le client conteste', tone: 'bad' }
        : r.why === 'problem'
          ? { label: 'Problème signalé', tone: 'bad' }
          : r.why === 'no_answer'
            ? { label: `Sans réponse en ${hours} h`, tone: 'wait' }
            : { label: 'Votre réponse attendue', tone: 'wait' }
    case 'shop':
      return { label: 'Vendeur à répondre', tone: 'off' }
    case 'refused':
      return { label: 'Refusé, contestable', tone: 'off' }
    case 'rejected':
      return { label: 'Refusé', tone: 'off' }
    case 'to_receive':
      return { label: 'Article à recevoir', tone: 'move' }
    case 'to_refund':
      return r.refund_by === 'team' ? { label: 'À rembourser', tone: 'wait' } : { label: 'Le vendeur rembourse', tone: 'move' }
    case 'to_exchange':
      return { label: 'Échange à faire', tone: 'move' }
    default:
      return { label: 'Terminé', tone: 'ok' }
  }
}
/** « 5 h 20 », « 41 h » ; vide quand le délai est passé. */
export function timeLeft(iso: string | null, now = new Date()): string {
  const min = iso ? Math.floor((new Date(iso).getTime() - now.getTime()) / 60_000) : 0
  if (min <= 0) return ''
  if (min < 60) return `${min} min`
  const h = Math.floor(min / 60)
  return h < 10 && min % 60 ? `${h} h ${String(min % 60).padStart(2, '0')}` : `${h} h`
}

export interface Step {
  title: string
  text?: string
  state: 'done' | 'now' | 'next'
}
/** Suivi du retour, du côté du client ou du vendeur. */
export function returnSteps(r: ReturnInfo, side: 'client' | 'shop'): Step[] {
  const refund = r.wish === 'refund'
  const at = r.stage === 'closed' ? 4 : r.stage === 'to_refund' || r.stage === 'to_exchange' ? 3 : 2
  const who = r.decided_by === 'team' || r.shop.is_platform ? 'BurkiBuy' : side === 'shop' ? 'vous' : r.shop.name
  const list: Omit<Step, 'state'>[] = [
    { title: side === 'client' ? 'Demande envoyée' : 'Demande reçue', text: dateTime(r.created_at) },
    { title: `Acceptée par ${who}`, text: r.decided_at ? dateTime(r.decided_at) : undefined },
    {
      title: side === 'client' ? 'Rendre l’article' : 'Recevoir l’article',
      text: r.received_at ? dateTime(r.received_at) : side === 'client' ? (r.client_pays ? 'Au point indiqué. Le transport est à votre charge.' : 'Au point indiqué.') : 'Vérifiez son état avant de valider',
    },
    refund
      ? {
          title: side === 'shop' && r.refund_by === 'shop' ? `Rendre ${money(r.refund_fcfa)} au client` : `Remboursement de ${money(r.refund_fcfa)}`,
          text: r.closed_at
            ? dateTime(r.closed_at)
            : r.refund_by === 'team'
              ? 'Par BurkiBuy, par mobile money'
              : side === 'shop'
                ? 'Vous avez encaissé cette vente en espèces'
                : `Par ${r.shop.name}, en espèces`,
        }
      : { title: 'Échange', text: r.closed_at ? dateTime(r.closed_at) : side === 'client' ? 'Votre nouvel article vous est remis' : 'Remettez le nouvel article au client' },
  ]
  return list.map((s, i) => ({ ...s, state: i < at ? 'done' : i === at ? 'now' : 'next' }))
}
