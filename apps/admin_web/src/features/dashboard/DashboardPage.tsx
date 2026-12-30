import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { count, fetchConsoleHeader, fetchOverview, type Overview } from '../v2/v2Api'
import { Icon, type IconName } from '../../ui/Icon'
import { Card, CardTitle, Chip, Pill } from '../../ui/ui'
import { dateTime, money, timeOnly } from '../../ui/format'
import '../../ui/list/window.css'
import { UnpaidCard } from './UnpaidCard'
import { LoadError } from '../../ui/LoadError'
import { type OrderStatus, STATUS_LABELS, statusTone } from '../orders/ordersApi'
import { dm, getDashboard, iso, type Dashboard } from './dashboardApi'

const PERIODS = {
  today: 'Aujourd’hui',
  week: '7 jours',
  month: '30 jours',
  calendar: 'Ce mois',
  custom: 'Dates…',
} as const
type Period = keyof typeof PERIODS

function range(p: Exclude<Period, 'custom'>, now = new Date()): [string, string] {
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate())
  const back = (n: number) => iso(new Date(today.getFullYear(), today.getMonth(), today.getDate() - n))
  if (p === 'today') return [iso(today), iso(today)]
  if (p === 'week') return [back(6), iso(today)]
  if (p === 'month') return [back(29), iso(today)]
  return [iso(new Date(today.getFullYear(), today.getMonth(), 1)), iso(today)]
}

/**
 * Sens des couleurs (lot C1, planche Repères) : vert = argent et terminé, ambre = en attente, bleu = en cours,
 * rouge = problème seulement. Une icône par notion, la même sur l'application.
 */
type Tone = 'amber' | 'blue' | 'red'
const num = (o: Overview, k: string) => count(o, k) ?? 0
const text = (o: Overview, k: string) => (typeof o[k] === 'string' ? (o[k] as string) : null)
const many = (n: number, one: string, more: string) => (n > 1 ? more : one)

/** « À traiter » (maquette L3-1) : une ligne par sujet, le plus urgent en haut ; chaque ligne mène à sa liste. */
const TODO: readonly {
  /** Compteurs additionnés ; la ligne n'existe que si la personne a droit à l'un d'eux. */
  keys: string[]
  label: (n: number) => string
  hint?: (o: Overview) => string | null
  icon: IconName
  tone: Tone
  to: string
  action: string
}[] = [
  {
    keys: ['unassigned'],
    label: (n) => many(n, 'Livraison sans livreur', 'Livraisons sans livreur'),
    hint: (o) => (text(o, 'unassigned_since') ? `La plus ancienne : ${dateTime(text(o, 'unassigned_since'))}` : null),
    icon: 'truck',
    tone: 'red',
    to: '/livraisons',
    action: 'Confier',
  },
  {
    keys: ['late_sellers'],
    label: (n) => many(n, 'Boutique en retard', 'Boutiques en retard'),
    hint: () => 'Commandes sans réponse du vendeur',
    icon: 'clock',
    tone: 'red',
    to: '/commandes?onglet=late',
    action: 'Voir',
  },
  {
    keys: ['to_confirm', 'sellers_to_confirm'],
    label: (n) => many(n, 'Commande à confirmer', 'Commandes à confirmer'),
    hint: (o) => `${num(o, 'to_confirm')} de BurkiBuy, ${num(o, 'sellers_to_confirm')} des boutiques`,
    icon: 'box',
    tone: 'amber',
    to: '/commandes?onglet=received',
    action: 'Voir',
  },
  {
    keys: ['proofs'],
    label: (n) => many(n, 'Capture à vérifier', 'Captures à vérifier'),
    hint: (o) => (count(o, 'proofs_fcfa') ? money(num(o, 'proofs_fcfa')) : null),
    icon: 'receipt',
    tone: 'amber',
    to: '/captures',
    action: 'Vérifier',
  },
  {
    keys: ['payouts_to_send'],
    label: (n) => many(n, 'Retrait à envoyer', 'Retraits à envoyer'),
    hint: (o) => [count(o, 'payouts_fcfa') && money(num(o, 'payouts_fcfa')), text(o, 'payouts_due_at') && `avant le ${dateTime(text(o, 'payouts_due_at'))}`].filter(Boolean).join(', ') || null,
    icon: 'send',
    tone: 'amber',
    to: '/retraits',
    action: 'Envoyer',
  },
  { keys: ['returns_open'], label: (n) => many(n, 'Retour à traiter', 'Retours à traiter'), icon: 'ret', tone: 'amber', to: '/retours', action: 'Voir' },
  { keys: ['to_prepare'], label: (n) => many(n, 'Commande à préparer', 'Commandes à préparer'), hint: () => 'Boutique BurkiBuy', icon: 'box', tone: 'blue', to: '/commandes?onglet=prepare', action: 'Préparer' },
  {
    keys: ['awaiting_payment'],
    label: (n) => many(n, 'Paiement attendu', 'Paiements attendus'),
    hint: () => 'Le client doit encore payer sa commande',
    icon: 'hour',
    tone: 'amber',
    to: '/commandes?onglet=awaiting',
    action: 'Voir',
  },
  { keys: ['low_stock'], label: (n) => many(n, 'Article en stock bas', 'Articles en stock bas'), hint: () => 'Boutique BurkiBuy', icon: 'stock', tone: 'amber', to: '/stock', action: 'Voir' },
]

/** Tableau de bord (lot 3, maquette L3-1) : quatre chiffres, ce qui attend, le graphique, l'argent à encaisser. */
export function DashboardPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('stats.read') || permissions.has('orders.read')
  const [period, setPeriod] = useState<Period>('week')
  const [custom, setCustom] = useState<[string, string]>(() => range('week'))
  const [from, to] = period === 'custom' ? custom : range(period)
  const data = useQuery({ queryKey: ['dashboard', from, to], queryFn: () => getDashboard(from, to), enabled: allowed })
  const overview = useQuery({ queryKey: ['console_overview'], queryFn: fetchOverview, enabled: allowed })
  const header = useQuery({ queryKey: ['console_header'], queryFn: fetchConsoleHeader, enabled: allowed })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Tableaux de bord » ou « Commandes ».
      </p>
    )
  }
  // Lot C1 : « Bonjour Moussa », prénom seul ; le nom complet seulement s'il n'y a pas de prénom.
  const who = header.data?.first_name ?? header.data?.name
  return (
    <section className="v3-page">
      <h1 className="v3-sr">Tableau de bord</h1>
      <div className="v3-toolbar">
        <b className="v3-dash__hello">{who ? `Bonjour ${who}` : 'Le travail du jour'}</b>
        <span className="v3-grow" />
        <div className="v3-row v3-row--wrap" role="group" aria-label="Période">
          {Object.entries(PERIODS).map(([k, l]) => (
            <Chip key={k} active={k === period} onClick={() => setPeriod(k as Period)}>
              {l}
            </Chip>
          ))}
        </div>
      </div>
      {period === 'custom' && (
        <div className="v3-toolbar">
          {(['Du', 'Au'] as const).map((l, i) => (
            <label key={l} className="v3-field v3-field--inline">
              {l}
              <input
                className="v3-select"
                type="date"
                value={custom[i]}
                max={i === 0 ? custom[1] : undefined}
                min={i === 1 ? custom[0] : undefined}
                onChange={(e) => e.target.value && setCustom(i === 0 ? [e.target.value, custom[1]] : [custom[0], e.target.value])}
              />
            </label>
          ))}
        </div>
      )}

      {data.error && <LoadError error={data.error} retry={() => void data.refetch()} what="le tableau de bord" />}
      {data.isPending && <p>Chargement…</p>}
      {data.data && (
        <>
          <Figures d={data.data} payouts={count(overview.data, 'payouts_to_send')} />
          <div className="db-pair db-pair--main">
            <Todo o={{ ...overview.data, returns_open: header.data?.returns_open ?? null }} />
            {data.data.days.length > 1 ? (
              <DayBars d={data.data} />
            ) : (
              <Card>
                <CardTitle>Par jour</CardTitle>
                <p className="v3-hint">Choisissez une période de plusieurs jours pour voir le graphique.</p>
              </Card>
            )}
          </div>
          <div className="db-pair">
            <UnpaidCard />
            <Recent o={overview.data} />
          </div>
        </>
      )}
    </section>
  )
}

function Fig({ label, value, sub, hero = false }: { label: string; value: React.ReactNode; sub: string; hero?: boolean }) {
  return (
    <div className={`wn-fig${hero ? ' wn-fig--hero' : ''}`}>
      <small>{label}</small>
      <b>{value}</b>
      <small>{sub}</small>
    </div>
  )
}

function Figures({ d, payouts }: { d: Dashboard; payouts: number | null }) {
  const f = d.finance
  const when = d.from === d.to ? `le ${dm(d.from)}` : `du ${dm(d.from)} au ${dm(d.to)}`
  const n = d.orders.placed
  const orders = `${n} commande${n > 1 ? 's' : ''}`
  return (
    <div className="wn-figs">
      {f ? (
        <>
          <Fig hero label="Encaissé par BurkiBuy" value={money(f.cashed_fcfa)} sub={when} />
          <Fig label="Ventes" value={money(f.ordered_fcfa)} sub={orders} />
          <Fig label="Pour les vendeurs" value={money(f.for_sellers_fcfa)} sub={payouts ? `${payouts} retrait${payouts > 1 ? 's' : ''} demandé${payouts > 1 ? 's' : ''}` : 'disponible aujourd’hui'} />
          <Fig
            label="Reste à encaisser"
            value={money(f.handed_over_unpaid_fcfa)}
            sub={`${f.to_collect_orders} commande${f.to_collect_orders > 1 ? 's' : ''} déjà remise${f.to_collect_orders > 1 ? 's' : ''}`}
          />
        </>
      ) : (
        <>
          <Fig hero label="Commandes" value={n} sub={when} />
          <Fig label="Remises" value={d.orders.handed_over} sub="livrées, retirées ou terminées" />
          <Fig label="Nouveaux clients" value={d.customers.new} sub={when} />
          <Fig label="Clients acheteurs" value={d.customers.buyers} sub={when} />
        </>
      )}
    </div>
  )
}

function Todo({ o }: { o: Overview }) {
  const rows = TODO.filter((t) => t.keys.some((k) => count(o, k) !== null))
    .map((t) => ({ ...t, n: t.keys.reduce((a, k) => a + num(o, k), 0) }))
    .filter((t) => t.n > 0)
  return (
    <Card>
      <CardTitle right={rows.length > 0 && <span className="v3-hint">{`${rows.length} sujet${rows.length > 1 ? 's' : ''}`}</span>}>À traiter</CardTitle>
      <div className="wn-list" aria-label="À traiter">
        {rows.map((t) => (
          <Link key={t.to} to={t.to} className="wn-line db-todo">
            <span className={`db-icon v3-tint--${t.tone}`}>
              <Icon name={t.icon} size={20} />
            </span>
            <b className="db-n">{t.n}</b>
            <span className="v3-grow">
              <b>{t.label(t.n)}</b>
              {t.hint?.(o) && <small>{t.hint(o)}</small>}
            </span>
            <span className="v3-link">{t.action}</span>
            <Icon name="chev" size={17} />
          </Link>
        ))}
      </div>
      {rows.length === 0 && <p className="v3-hint">Rien n’attend. Tout est à jour.</p>}
    </Card>
  )
}

interface RecentOrder {
  id: string
  number: string
  status: OrderStatus
  total_fcfa: number
  created_at: string
  customer: string
  shop?: string | null
}

function Recent({ o }: { o: Overview | undefined }) {
  const [today] = useState(() => new Date().toDateString())
  if (!Array.isArray(o?.recent)) return null
  const list = o.recent as RecentOrder[]
  const when = (v: string) => (new Date(v).toDateString() === today ? timeOnly(v) : dateTime(v))
  return (
    <Card>
      <CardTitle
        right={
          <Link className="v3-link" to="/commandes">
            Toutes les commandes
          </Link>
        }
      >
        Dernières commandes
      </CardTitle>
      <div className="wn-list">
        {list.map((r) => (
          <Link key={r.id} to={`/commandes/${r.id}`} className="wn-line">
            <span className="v3-grow">
              <b>{r.customer}</b>
              <small>{[r.number, r.shop, when(r.created_at)].filter(Boolean).join(', ')}</small>
            </span>
            <b className="wn-amount">{money(r.total_fcfa)}</b>
            <Pill tone={statusTone(r.status)}>{STATUS_LABELS[r.status] ?? r.status}</Pill>
          </Link>
        ))}
        {list.length === 0 && <p className="v3-hint">Aucune commande pour l’instant.</p>}
      </div>
    </Card>
  )
}

/** Commandé et encaissé par jour (deux séries, deux teintes, légende) ; nombre de commandes sans stats.finance. */
function DayBars({ d }: { d: Dashboard }) {
  const finance = !!d.finance
  const values = d.days.map((x) => (finance ? Math.max(x.ordered_fcfa ?? 0, x.cashed_fcfa ?? 0) : x.orders))
  const max = Math.max(0, ...values)
  // Lot C4 : le maximum annoncé suit l'échelle des barres (francs commandés avec la finance, commandes sinon).
  const best = max > 0 ? d.days[values.indexOf(max)] : undefined
  const bestOrdered = best && finance && (best.ordered_fcfa ?? 0) >= (best.cashed_fcfa ?? 0)
  const h = (v: number) => (max > 0 && v > 0 ? `${Math.max(3, (100 * v) / max)}%` : '0')
  const label = (x: Dashboard['days'][number]) =>
    [
      `${dm(x.day)} : ${x.orders} commande${x.orders > 1 ? 's' : ''}`,
      x.ordered_fcfa !== undefined && `${money(x.ordered_fcfa)} commandés`,
      x.cashed_fcfa !== undefined && `${money(x.cashed_fcfa)} encaissés`,
    ]
      .filter(Boolean)
      .join(' · ')
  const step = Math.max(1, Math.ceil(d.days.length / 14))
  return (
    <Card>
      <CardTitle
        right={
          finance ? (
            <span className="v3-legend">
              <span>
                <i className="v3-legend__a" />
                Commandé
              </span>
              <span>
                <i className="v3-legend__b" />
                Encaissé
              </span>
            </span>
          ) : undefined
        }
      >
        {finance ? 'Commandé et encaissé' : 'Commandes par jour'}
      </CardTitle>
      {best && (
        <p className="v3-hint">
          Maximum :{' '}
          {!finance
            ? `${best.orders} commande${best.orders > 1 ? 's' : ''}`
            : bestOrdered
              ? `${money(best.ordered_fcfa ?? 0)} commandés`
              : `${money(best.cashed_fcfa ?? 0)} encaissés`}{' '}
          le {dm(best.day)}
        </p>
      )}
      <div
        className="v3-chart"
        role="img"
        aria-label={finance ? 'Commandé et encaissé par jour' : 'Commandes par jour'}
      >
        {d.days.map((x, i) => (
          <div key={x.day} className="v3-chart__slot" title={label(x)}>
            <div className="v3-chart__bars">
              {finance ? (
                <>
                  <span className="v3-chart__a" style={{ height: h(x.ordered_fcfa ?? 0) }} />
                  <span className="v3-chart__b" style={{ height: h(x.cashed_fcfa ?? 0) }} />
                </>
              ) : (
                <span className="v3-chart__a" style={{ height: h(x.orders) }} />
              )}
            </div>
            <span className="v3-chart__x">{i % step === 0 ? dm(x.day) : ''}</span>
          </div>
        ))}
      </div>
      <details className="v3-chart__table">
        <summary>Détail par jour</summary>
        <table className="mm-table">
          <thead>
            <tr>
              <th>Jour</th>
              <th>Commandes</th>
              {finance && <th>Commandé</th>}
              {finance && <th>Encaissé</th>}
            </tr>
          </thead>
          <tbody>
            {d.days.map((x) => (
              <tr key={x.day}>
                <td>{dm(x.day)}</td>
                <td>{x.orders}</td>
                {finance && <td>{money(x.ordered_fcfa ?? 0)}</td>}
                {finance && <td>{money(x.cashed_fcfa ?? 0)}</td>}
              </tr>
            ))}
          </tbody>
        </table>
      </details>
    </Card>
  )
}
