import type { OrderSummary } from './api'
import { money as plainMoney } from '../ui/format'

export { dateOnly, dateTime } from '../ui/format'

/** « 9 000 F » qui ne se coupe jamais en fin de ligne. */
export const money = (fcfa: number | null | undefined) => plainMoney(fcfa).replaceAll(' ', '\u00a0')

const HOUR = 3_600_000

/** Jour d'arrivée pour un délai en heures : « aujourd’hui », « demain » ou « dans 3 jours ». */
export function arrivalDay(leadHours: number, now = new Date()): string {
  const at = new Date(now.getTime() + leadHours * HOUR)
  const day = (d: Date) => Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate())
  // Le Burkina Faso est à l'heure UTC toute l'année.
  const days = Math.round((day(at) - day(now)) / (24 * HOUR))
  return days <= 0 ? 'aujourd’hui' : days === 1 ? 'demain' : `dans ${days} jours`
}

/** « Aujourd’hui avant 23:30 », « Demain » ; quart d'heure supérieur. */
export function arrivalLabel(leadHours: number, now = new Date()): string {
  const d = arrivalDay(leadHours, now)
  const cap = d.charAt(0).toUpperCase() + d.slice(1)
  if (d !== 'aujourd’hui') return cap
  const at = new Date(Math.ceil((now.getTime() + leadHours * HOUR) / (HOUR / 4)) * (HOUR / 4))
  if (at.getUTCDate() !== now.getUTCDate()) return cap
  return `${cap} avant ${String(at.getUTCHours()).padStart(2, '0')}:${String(at.getUTCMinutes()).padStart(2, '0')}`
}

/** Même texte pour une date d'arrivée donnée par le serveur. */
export const arrivalAt = (iso: string, now = new Date()) => arrivalLabel((new Date(iso).getTime() - now.getTime()) / HOUR, now)

/** Délai en heures d'une boutique vers une ville : même règle que `private.delivery_lead_hours`. */
export function leadHours(settings: Record<string, unknown>, city: string, shopCity: string): number {
  const fallback = typeof settings['delivery.default_lead_hours'] === 'number' ? settings['delivery.default_lead_hours'] : 48
  const by = settings['delivery.lead_hours']
  const same = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase()
  if (!same(city, shopCity) || by === null || typeof by !== 'object') return fallback
  const hit = Object.entries(by as Record<string, unknown>).find(([k]) => same(k, city))
  return typeof hit?.[1] === 'number' ? hit[1] : fallback
}

/** Livraison rapide dans cette ville : « Livré aujourd’hui », « Livré en 6 h » le soir, rien si la ville suit le délai commun. */
export function quickLabel(settings: Record<string, unknown>, city: string, now = new Date()): string | null {
  const fast = leadHours(settings, city, city)
  if (settings['orders.delivery_enabled'] === false || fast >= leadHours(settings, city, '')) return null
  return arrivalDay(fast, now) === 'aujourd’hui' ? 'Livré aujourd’hui' : `Livré en ${fast} h`
}

export const discountPercent = (price: number, regular: number) => (regular > price ? Math.round(((regular - price) * 100) / regular) : 0)
export const decimal = (n: number) => String(n).replace('.', ',')
export const plural = (n: number, one: string, many = `${one}s`) => `${new Intl.NumberFormat('fr-FR').format(n).replace(/\s/g, ' ')} ${n > 1 ? many : one}`

/** Numéro local à 8 chiffres par paires : « 65 25 82 01 ». */
export function localPhone(phone: string | null | undefined): string {
  const d = (phone ?? '').replace(/\D/g, '')
  const local = d.startsWith('226') && d.length === 11 ? d.slice(3) : d
  return local.replace(/(\d{2})(?=\d)/g, '$1 ')
}
/** « 70 00 00 00 » ou « +226 70000000 » → « +22670000000 » ; null si ce n'est pas un numéro du Burkina Faso. */
export function toE164(input: string): string | null {
  const d = input.replace(/\D/g, '')
  const local = d.length === 11 && d.startsWith('226') ? d.slice(3) : d.length === 13 && d.startsWith('00226') ? d.slice(5) : d
  return local.length === 8 ? `+226${local}` : null
}

/** Texte lisible (noir ou blanc) sur une couleur de bannière. */
export function isDark(hex: string): boolean {
  const m = /^#?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(hex.trim())
  if (!m) return true
  const [r, g, b] = [m[1], m[2], m[3]].map((x) => {
    const c = Number.parseInt(x ?? '0', 16) / 255
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
  }) as [number, number, number]
  return 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.3
}

// ------------------------------------------------------------------------------------------------ Commandes

const DONE = ['delivered', 'collected', 'closed']
export const isDone = (status: string) => DONE.includes(status)

/** Libellé client d'un état (mêmes mots que l'application). */
export function statusLabel(status: string): string {
  switch (status) {
    case 'received':
    case 'technical_check':
    case 'human_review':
    case 'correction_requested':
      return 'À confirmer'
    case 'approved':
      return 'Confirmée'
    case 'production_preparation':
    case 'in_production':
    case 'quality_control':
      return 'En préparation'
    case 'ready':
      return 'Prête'
    case 'ready_for_pickup':
      return 'Prête au retrait'
    case 'out_for_delivery':
      return 'En livraison'
    case 'delivered':
      return 'Livrée'
    case 'collected':
      return 'Retirée'
    case 'delivery_failed':
    case 'returned':
      return 'Livraison à reprogrammer'
    case 'closed':
      return 'Terminée'
    case 'cancelled':
      return 'Annulée'
    default:
      return status
  }
}
export type Tone = 'wait' | 'move' | 'ok' | 'off' | 'bad'
export function statusTone(status: string): Tone {
  if (status === 'received' || status === 'delivery_failed' || status === 'returned') return 'wait'
  if (status === 'cancelled') return 'bad'
  if (status === 'closed') return 'off'
  if (status === 'delivered' || status === 'collected') return 'ok'
  return 'move'
}
/** Étape atteinte sur quatre : à confirmer, prête, en route, livrée ; null si annulée. */
export function stepIndex(status: string): number | null {
  if (status === 'cancelled') return null
  if (isDone(status)) return 3
  if (['out_for_delivery', 'ready_for_pickup', 'delivery_failed', 'returned'].includes(status)) return 2
  if (['approved', 'production_preparation', 'in_production', 'quality_control', 'ready'].includes(status)) return 1
  return 0
}

/** Une entrée par commande : les parts d'une même commande sont réunies. */
export interface OrderRow {
  id: string
  number: string
  created_at: string
  shops: string
  statuses: string[]
  total: number
  thumbs: string[]
  parts: OrderSummary[]
}
export function groupOrders(list: OrderSummary[]): OrderRow[] {
  const by = new Map<string, OrderSummary[]>()
  for (const o of list) by.set(o.group_id ?? o.id, [...(by.get(o.group_id ?? o.id) ?? []), o])
  return [...by.values()].map((parts) => {
    const p = [...parts].sort((a, b) => a.part - b.part)
    const alive = p.filter((x) => x.status !== 'cancelled')
    return {
      id: p[0]!.id,
      number: p[0]!.group_number,
      created_at: p[0]!.created_at,
      shops: p.map((x) => x.shop_name ?? 'BurkiBuy').join(' et '),
      statuses: p.map((x) => x.status),
      total: (alive.length ? alive : p).reduce((a, x) => a + x.total_fcfa, 0),
      thumbs: p.flatMap((x) => x.thumbs).slice(0, 3),
      parts: p,
    }
  })
}
/** État d'ensemble : la part la moins avancée parmi celles qui restent. */
export function overallStatus(statuses: string[]): string {
  const alive = statuses.filter((s) => s !== 'cancelled')
  if (!alive.length) return 'cancelled'
  return alive.reduce((a, b) => ((stepIndex(b) ?? 9) < (stepIndex(a) ?? 9) ? b : a))
}
export const isToPay = (o: OrderRow) => o.parts.some((p) => p.status !== 'cancelled' && !isDone(p.status) && p.paid_fcfa < (p.due_fcfa ?? p.total_fcfa) && !p.proof_pending)

export const priceRangeLabel = (min: number | null, max: number | null) =>
  min && max ? `${money(min)} à ${money(max)}` : max ? `Moins de ${money(max)}` : `Plus de ${money(min ?? 0)}`
