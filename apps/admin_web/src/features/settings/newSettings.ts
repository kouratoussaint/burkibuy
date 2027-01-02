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
    group: 'Market place',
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
export interface GuideItem {
  title: string
  text: string
}
export interface GuidePart {
  on: boolean
  /** Titre de la page ; vide pour les bulles. */
  title: string
  items: GuideItem[]
  warningTitle: string
  warning: string
}
export type GuidePartId = 'order' | 'protection' | 'bubbles'
/** Guide de démarrage de l'application. Sa version (« Montrer de nouveau ») reste gérée par le serveur. */
export type Guide = { on: boolean } & Record<GuidePartId, GuidePart>
export const GUIDE_PARTS: { id: GuidePartId; label: string; hint: string; items: string[] }[] = [
  { id: 'order', label: 'Comment se passe une commande', hint: '4 étapes', items: ['Étape 1', 'Étape 2', 'Étape 3', 'Étape 4'] },
  { id: 'protection', label: 'Protection de l’acheteur', hint: '3 garanties et un avertissement', items: ['Garantie 1', 'Garantie 2', 'Garantie 3'] },
  { id: 'bubbles', label: 'Bulles sur l’accueil', hint: 'Recherche, Articles, Panier, Compte', items: ['Recherche', 'Bouton Articles', 'Panier', 'Compte'] },
]

export const DAILY_TOPICS = { deal: 'La meilleure promo', new: 'Les nouveautés', favorites: 'Ses favoris en promo', shop: 'Une boutique à découvrir', none: 'Rien' } as const
export type DailyTopic = keyof typeof DAILY_TOPICS
export const WEEK_DAYS = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'] as const
/** Rendez-vous du jour : une notification par personne et par jour, au plus. */
export interface Daily {
  on: boolean
  time: string
  /** Sujet de chaque jour, lundi en premier. */
  week: DailyTopic[]
  strict: boolean
  slow: boolean
}

/** Offres aux clients (lot 11) ; les nombres gardent leur texte pendant la saisie. */
export interface Offers {
  welcome: { on: boolean; amount: string; min: string; days: string }
  referral: { on: boolean; referrer: string; referred: string; min: string; days: string; monthly: string }
  visits: { on: boolean; points: string; monthly: string }
  cart: { on: boolean; hours: string }
}
const OFFER_FIELDS = { welcome: ['amount', 'min', 'days'], referral: ['referrer', 'referred', 'min', 'days', 'monthly'], visits: ['points', 'monthly'], cart: ['hours'] } as const

/** Articles selon les goûts : parts sur dix articles ; les nombres gardent leur texte pendant la saisie. */
export interface Taste {
  on: boolean
  same: string
  near: string
  other: string
}
export const tasteTotal = (t: Taste) => [t.same, t.near, t.other].reduce((a, x) => a + (/^\d+$/.test(x.trim()) ? Number(x) : 0), 0)

export interface NewSettings {
  /** null : pas encore reçu du serveur, rien n'est envoyé. */
  taste: Taste | null
  /** null : pas encore reçu du serveur, rien n'est envoyé. */
  offers: Offers | null
  /** null : pas encore reçu du serveur, rien n'est envoyé. */
  daily: Daily | null
  /** null : pas encore reçu du serveur, rien n'est envoyé. */
  guide: Guide | null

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

function parseGuide(x: unknown): Guide | null {
  if (!x || typeof x !== 'object') return null
  const g = rec(x)
  const part = (id: GuidePartId, n: number): GuidePart => {
    const p = rec(g[id])
    const items = Array.isArray(p['items']) ? p['items'].map(rec) : []
    return {
      on: p['on'] !== false,
      title: str(p['title']),
      items: Array.from({ length: n }, (_, i) => ({ title: str(items[i]?.['title']), text: str(items[i]?.['text']) })),
      warningTitle: str(p['warning_title']),
      warning: str(p['warning']),
    }
  }
  return { on: g['on'] !== false, order: part('order', 4), protection: part('protection', 3), bubbles: part('bubbles', 4) }
}

function parseDaily(x: unknown): Daily | null {
  if (!x || typeof x !== 'object') return null
  const d = rec(x)
  const week = Array.isArray(d['week']) ? d['week'].map(str) : []
  return {
    on: d['on'] === true,
    time: str(d['time']) || '18:30',
    week: WEEK_DAYS.map((_, i) => (week[i] && week[i] in DAILY_TOPICS ? (week[i] as DailyTopic) : 'none')),
    strict: d['strict'] !== false,
    slow: d['slow'] !== false,
  }
}

function parseTaste(x: unknown): Taste | null {
  if (!x || typeof x !== 'object') return null
  const t = rec(x)
  return { on: t['on'] === true, same: String(num(t['same'], 5)), near: String(num(t['near'], 3)), other: String(num(t['other'], 2)) }
}

function parseOffers(v: Record<string, unknown>): Offers | null {
  if (!v['offers.welcome']) return null
  return Object.fromEntries(
    Object.entries(OFFER_FIELDS).map(([k, fields]) => {
      const o = rec(v[`offers.${k}`])
      return [k, { on: o['on'] === true, ...Object.fromEntries(fields.map((f) => [f, String(num(o[f], 0))])) }]
    }),
  ) as unknown as Offers
}
function offersValue(o: Offers): Record<string, unknown> {
  return Object.fromEntries(
    Object.entries(OFFER_FIELDS).map(([k, fields]) => {
      const x = o[k as keyof Offers] as unknown as Record<string, string | boolean>
      return [
        `offers.${k}`,
        {
          on: x['on'],
          ...Object.fromEntries(
            fields.map((f) => {
              const t = String(x[f]).replace(/\s/g, '')
              if (!/^\d{1,7}$/.test(t)) throw new Error('Offres aux clients : indiquez un nombre entier partout.')
              return [f, Number(t)]
            }),
          ),
        },
      ]
    }),
  )
}

function guideValue(g: Guide) {
  const part = ({ id, label }: (typeof GUIDE_PARTS)[number]) => {
    const p = g[id]
    const texts = [...p.items.flatMap((i) => [i.title, i.text]), ...(id === 'bubbles' ? [] : [p.title]), ...(id === 'protection' ? [p.warningTitle, p.warning] : [])]
    if (texts.some((t) => !t.trim())) throw new Error(`Guide de démarrage, ${label} : aucun texte ne peut rester vide.`)
    return {
      on: p.on,
      ...(id === 'bubbles' ? {} : { title: p.title.trim() }),
      items: p.items.map((i) => ({ title: i.title.trim(), text: i.text.trim() })),
      ...(id === 'protection' ? { warning_title: p.warningTitle.trim(), warning: p.warning.trim() } : {}),
    }
  }
  return { on: g.on, ...Object.fromEntries(GUIDE_PARTS.map((p) => [p.id, part(p)])) }
}

export function parseNewSettings(v: Record<string, unknown>): NewSettings {
  const hours = rec(v['delivery.service_hours'])
  const n = rec(v['app.notice'])
  const m = rec(v['app.maintenance'])
  const holidays = v['delivery.holidays']
  const cities = v['delivery.free_cities']
  return {
    offers: parseOffers(v),
    taste: parseTaste(v['reco.taste']),
    daily: parseDaily(v['daily.rdv']),
    guide: parseGuide(v['app.guide']),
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
  if (s.daily && (s.daily.time < '07:00' || s.daily.time > '21:00')) throw new Error('Rendez-vous du jour : choisissez une heure entre 07:00 et 21:00.')
  if (s.taste && tasteTotal(s.taste) !== 10) throw new Error(`Articles selon les goûts : le total doit faire 10 articles (${tasteTotal(s.taste)} ici).`)
  return {
    ...(s.taste ? { 'reco.taste': { on: s.taste.on, same: int('Ce que le client regarde', s.taste.same, 10), near: int('Même grande catégorie', s.taste.near, 10), other: int('Découverte', s.taste.other, 10) } } : {}),
    ...(s.offers ? offersValue(s.offers) : {}),
    ...(s.daily ? { 'daily.rdv': { ...s.daily, time: s.daily.time.slice(0, 5) } } : {}),
    ...(s.guide ? { 'app.guide': guideValue(s.guide) } : {}),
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
