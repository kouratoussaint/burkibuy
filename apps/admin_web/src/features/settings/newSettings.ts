/** Réglages du lot 5 : livraison offerte, minimum, heures de service, bandeau, maintenance, alertes de l'équipe. */
export const NOTICE_COLORS = {
  yellow: { label: 'Jaune', bg: '#ffe15a', ink: '#111827' },
  green: { label: 'Vert', bg: '#14361a', ink: '#ffffff' },
  red: { label: 'Rouge', bg: '#8f1d1d', ink: '#ffffff' },
  blue: { label: 'Bleu', bg: '#1e3a8a', ink: '#ffffff' },
  peach: { label: 'Pêche', bg: '#fde9d9', ink: '#7c2d12' },
  white: { label: 'Blanc', bg: '#ffffff', ink: '#111827' },
} as const
export type NoticeColor = keyof typeof NOTICE_COLORS
export const NOTICE_LINKS = { none: 'Rien', promo: 'La page Promo', newest: 'Les nouveautés', shops: 'Les boutiques', help: 'L’aide' } as const
export type NoticeLink = keyof typeof NOTICE_LINKS

export const ALERT_ROLES = { super_admin: 'Administrateur', manager: 'Gérant(e)', caissier: 'Caissier(ère)', livraison: 'Livreur' } as const
export type AlertRole = keyof typeof ALERT_ROLES
export const TEAM_ALERTS: { group: string; items: { key: string; label: string }[] }[] = [
  {
    group: 'Commandes',
    items: [
      { key: 'order_new', label: 'Nouvelle commande de BurkiBuy' },
      { key: 'order_late', label: 'Commande sans confirmation' },
      { key: 'delivery', label: 'Livraison à faire' },
      { key: 'return', label: 'Retour à décider' },
    ],
  },
  {
    group: 'Argent',
    items: [
      { key: 'proof', label: 'Capture à vérifier' },
      { key: 'payout', label: 'Retrait demandé' },
      { key: 'payout_late', label: 'Retrait en retard' },
    ],
  },
  {
    group: 'Place de marché',
    items: [
      { key: 'shop_check', label: 'Boutique à vérifier' },
      { key: 'report', label: 'Signalement' },
      { key: 'review_low', label: 'Avis de 1 ou 2 étoiles' },
      { key: 'stock_out', label: 'Rupture de stock de BurkiBuy' },
    ],
  },
]

export interface ServiceDay {
  on: boolean
  from: string
  to: string
}
export interface NewSettings {
  freeEnabled: boolean
  freeMin: string
  /** Vide : toutes les villes. */
  freeCities: string[]
  freePayer: 'platform' | 'shop'
  minShop: string
  week: ServiceDay
  saturday: ServiceDay
  sunday: ServiceDay
  holidays: { date: string; name: string }[]
  notice: { on: boolean; text: string; from: string; to: string; color: NoticeColor; link: NoticeLink }
  maintenance: { on: boolean; message: string; until: string }
  alerts: Record<string, string[]>
  digestEnabled: boolean
  digestHour: string
  /** Rappelés dans le tableau des alertes. */
  lateHours: number
  payoutHours: number
}

const rec = (x: unknown) => (x && typeof x === 'object' && !Array.isArray(x) ? (x as Record<string, unknown>) : {})
const str = (x: unknown) => (typeof x === 'string' ? x : '')
const num = (x: unknown, d: number) => (typeof x === 'number' ? x : d)
/** Le Burkina Faso est à l'heure UTC : la date affichée est celle enregistrée. */
const local = (x: unknown) => str(x).slice(0, 16)
const iso = (x: string) => (x ? `${x}:00Z` : null)

const day = (x: unknown): ServiceDay => (Array.isArray(x) ? { on: true, from: str(x[0]), to: str(x[1]) } : { on: false, from: '08:00', to: '18:00' })

export function parseNewSettings(v: Record<string, unknown>): NewSettings {
  const hours = rec(v['delivery.service_hours'])
  const n = rec(v['app.notice'])
  const m = rec(v['app.maintenance'])
  const holidays = v['delivery.holidays']
  const cities = v['delivery.free_cities']
  return {
    freeEnabled: v['delivery.free_enabled'] === true,
    freeMin: String(num(v['delivery.free_min'], 25000)),
    freeCities: Array.isArray(cities) ? cities.filter((c): c is string => typeof c === 'string') : [],
    freePayer: v['delivery.free_payer'] === 'shop' ? 'shop' : 'platform',
    minShop: String(num(v['orders.min_shop_amount'], 0)),
    week: day(hours['1']),
    saturday: day(hours['6']),
    sunday: day(hours['7']),
    holidays: Array.isArray(holidays) ? holidays.map(rec).map((h) => ({ date: str(h['date']), name: str(h['name']) })) : [],
    notice: {
      on: n['on'] === true,
      text: str(n['text']),
      from: local(n['from']),
      to: local(n['to']),
      color: str(n['color']) in NOTICE_COLORS ? (n['color'] as NoticeColor) : 'yellow',
      link: str(n['link']) in NOTICE_LINKS ? (n['link'] as NoticeLink) : 'none',
    },
    maintenance: { on: m['on'] === true, message: str(m['message']), until: local(m['until']) },
    alerts: Object.fromEntries(Object.entries(rec(v['team.alerts'])).map(([k, r]) => [k, Array.isArray(r) ? r.filter((x): x is string => typeof x === 'string') : []])),
    digestEnabled: v['team.digest_enabled'] !== false,
    digestHour: String(num(v['team.digest_hour'], 19)),
    lateHours: num(v['orders.seller_alert_hours'], 6),
    payoutHours: num(v['payouts.delay_hours'], 24),
  }
}

/** Valeurs envoyées au serveur, contrôlées avant l'envoi. */
export function newSettingsValues(s: NewSettings): Record<string, unknown> {
  const int = (label: string, t: string, max = 1_000_000) => {
    const c = t.replace(/\s/g, '')
    if (!/^\d+$/.test(c) || Number(c) > max) throw new Error(`${label} : un nombre entier${max < 1_000_000 ? `, ${max} au plus` : ''}.`)
    return Number(c)
  }
  const open: Record<string, [string, string]> = {}
  const put = (label: string, d: ServiceDay, days: number[]) => {
    if (!d.on) return
    if (!d.from || !d.to || d.from >= d.to) throw new Error(`Heures de service, ${label} : la fin doit suivre le début.`)
    for (const i of days) open[i] = [d.from, d.to]
  }
  put('lundi à vendredi', s.week, [1, 2, 3, 4, 5])
  put('samedi', s.saturday, [6])
  put('dimanche', s.sunday, [7])
  if (s.holidays.some((h) => !h.date)) throw new Error('Jours fériés : indiquez la date de chaque jour.')
  if (s.notice.on && !s.notice.text.trim()) throw new Error('Écrivez le texte du bandeau.')
  if (s.notice.from && s.notice.to && s.notice.to <= s.notice.from) throw new Error('Bandeau : la fin doit suivre le début.')
  return {
    'delivery.free_enabled': s.freeEnabled,
    'delivery.free_min': int('Livraison offerte', s.freeMin),
    'delivery.free_cities': s.freeCities,
    'delivery.free_payer': s.freePayer,
    'orders.min_shop_amount': int('Commande minimum', s.minShop),
    'delivery.service_hours': open,
    'delivery.holidays': [...s.holidays].sort((a, b) => a.date.localeCompare(b.date)).map((h) => ({ date: h.date, name: h.name.trim() })),
    'app.notice': { on: s.notice.on, text: s.notice.text.trim(), from: iso(s.notice.from), to: iso(s.notice.to), color: s.notice.color, link: s.notice.link },
    'app.maintenance': { on: s.maintenance.on, message: s.maintenance.message.trim(), until: iso(s.maintenance.until) },
    'team.alerts': s.alerts,
    'team.digest_enabled': s.digestEnabled,
    'team.digest_hour': int('Heure du résumé', s.digestHour, 23),
  }
}
