import type { NoticeColor, NoticeLink } from '../features/settings/newSettings'
import type { Cart } from './api'
import { arrivalDay, leadHours } from './format'

/** Règles du lot 5 montrées aux clients ; le serveur les vérifie toutes à la commande. */
const rec = (x: unknown) => (x && typeof x === 'object' && !Array.isArray(x) ? (x as Record<string, unknown>) : {})
const text = (x: unknown) => (typeof x === 'string' ? x.trim() : '')
type Settings = Record<string, unknown>

/** Bandeau à montrer maintenant, ou null. */
export function currentNotice(settings: Settings, now = new Date()): { text: string; color: NoticeColor; link: NoticeLink } | null {
  const n = rec(settings['app.notice'])
  const t = text(n['text'])
  const at = now.toISOString()
  const before = text(n['from']) && new Date(text(n['from'])).toISOString() > at
  const after = text(n['to']) && new Date(text(n['to'])).toISOString() <= at
  if (n['on'] !== true || !t || before || after) return null
  return { text: t, color: (text(n['color']) || 'yellow') as NoticeColor, link: (text(n['link']) || 'none') as NoticeLink }
}

/** La page porte déjà le titre « BurkiBuy s'améliore » : le message ne le répète pas. */
const withoutTitle = (m: string) => m.replace(/^BurkiBuy s['’]améliore\s*[.!:,]?\s*/i, '')

export function maintenance(settings: Settings): { message: string; until: string | null } | null {
  const m = rec(settings['app.maintenance'])
  return m['on'] === true ? { message: withoutTitle(text(m['message'])) || 'Nous revenons très vite.', until: text(m['until']) || null } : null
}

/** Même calcul que `private.service_deadline`, en heures à partir de [now]. Le Burkina Faso est à l'heure UTC. */
export function serviceHours(settings: Settings, hours: number, now = new Date()): number {
  const open = rec(settings['delivery.service_hours'])
  if (Object.keys(open).length === 0) return hours
  const off = new Set((Array.isArray(settings['delivery.holidays']) ? settings['delivery.holidays'] : []).map((h) => text(rec(h)['date'])))
  let left = hours * 3_600_000
  const start = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())
  const minutes = (t: unknown) => {
    const [h, m] = String(t).split(':').map(Number)
    return ((h ?? 0) * 60 + (m ?? 0)) * 60_000
  }
  for (let i = 0; i <= 90; i++) {
    const day = start + i * 86_400_000
    const d = new Date(day)
    const slot = open[String(d.getUTCDay() || 7)]
    if (!Array.isArray(slot) || off.has(d.toISOString().slice(0, 10))) continue
    const from = Math.max(day + minutes(slot[0]), now.getTime())
    const to = day + minutes(slot[1])
    if (to <= from) continue
    if (to - from >= left) return (from + left - now.getTime()) / 3_600_000
    left -= to - from
  }
  return hours
}
/** Heures d'ici la livraison d'une boutique vers une ville. */
export const arrivalHours = (settings: Settings, city: string, shopCity: string, now = new Date()) => serviceHours(settings, leadHours(settings, city, shopCity), now)

/** Livraison rapide dans cette ville : « Livré aujourd’hui », « Livré en 6 h » le soir, rien si la ville suit le délai commun. */
export function quickLabel(settings: Settings, city: string, now = new Date()): string | null {
  const fast = leadHours(settings, city, city)
  if (settings['orders.delivery_enabled'] === false || fast >= leadHours(settings, city, '')) return null
  const real = serviceHours(settings, fast, now)
  const day = arrivalDay(real, now)
  return day === 'aujourd’hui' ? 'Livré aujourd’hui' : real === fast ? `Livré en ${fast} h` : `Livré ${day}`
}

export type CartRules = NonNullable<Cart['rules']>
/** Ce qu'il manque pour la commande minimum d'une boutique ; 0 si elle est atteinte, ou si rien n'y est commandable (en pause, épuisé). */
export const missingMin = (rules: CartRules | undefined, amount: number) => (amount > 0 ? Math.max((rules?.min_shop ?? 0) - amount, 0) : 0)
/** Livraison offerte dans cette ville : montant qui manque (0 : offerte), ou null si elle n'existe pas ici. */
export function missingFree(rules: CartRules | undefined, city: string, amount: number): number | null {
  if (rules?.free_min == null || amount <= 0) return null
  const same = (a: string) => a.trim().toLowerCase() === city.trim().toLowerCase()
  if (rules.free_cities.length > 0 && !rules.free_cities.some(same)) return null
  return Math.max(rules.free_min - amount, 0)
}
/** Part de la remise de chaque boutique, dans l'ordre du panier : même partage que le serveur, au franc près. */
export function shareDiscount(totals: number[], discount: number, only: number | null): number[] {
  if (only !== null) return totals.map((_, i) => (i === only ? discount : 0))
  const all = Math.max(totals.reduce((a, b) => a + b, 0), 1)
  let before = 0
  return totals.map((t) => {
    const share = Math.floor((discount * (before + t)) / all) - Math.floor((discount * before) / all)
    before += t
    return share
  })
}
