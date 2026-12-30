import { ExportMenu } from '../../ui/ExportMenu'
import { QuickPeek } from '../peek/QuickPeek'
import { exportName } from '../../lib/exporter'
import { useQuery } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { useSession } from '../../app/session-context'
import { type OrderStatus, STATUS_LABELS } from '../orders/ordersApi'
import { getJournal } from '../payments/paymentsApi'
import { count, fetchConsoleHeader, fetchOverview } from '../v2/v2Api'
import { Icon, type IconName } from '../../ui/Icon'
import { Card, CardTitle, Chip, PayMethod, StatTile } from '../../ui/ui'
import { money } from '../../ui/format'
import { UnpaidCard } from './UnpaidCard'
import { LoadError } from '../../ui/LoadError'
import { DEFINITIONS, dm, getDashboard, getOrdersReport, iso, reportToCsv, type Dashboard } from './dashboardApi'

const PERIODS = {
  today: 'Aujourd’hui',
  week: '7 jours',
  month: '30 jours',
  calendar: 'Ce mois',
  custom: 'Dates choisies',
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
type Tone = 'green' | 'amber' | 'blue' | 'red' | 'grey'
/** « À traiter » (maquette C1-1) : seulement ce qui attend ; chaque tuile mène à sa liste. */
const TODO: readonly { key: string; label: string; icon: IconName; tone: Tone; to: string }[] = [
  { key: 'to_confirm', label: 'À confirmer, boutique BurkiBuy', icon: 'box', tone: 'blue', to: '/commandes?onglet=received' },
  { key: 'sellers_to_confirm', label: 'À confirmer par les boutiques', icon: 'box', tone: 'blue', to: '/commandes?onglet=received' },
  { key: 'late_sellers', label: 'Boutiques en retard', icon: 'clock', tone: 'red', to: '/commandes?onglet=late' },
  { key: 'awaiting_payment', label: 'Attendent le paiement du client', icon: 'hour', tone: 'amber', to: '/commandes?onglet=awaiting' },
  { key: 'proofs', label: 'Captures à vérifier', icon: 'receipt', tone: 'amber', to: '/captures' },
  { key: 'payouts_to_send', label: 'Retraits à envoyer', icon: 'send', tone: 'amber', to: '/retraits' },
  { key: 'to_prepare', label: 'À préparer', icon: 'box', tone: 'blue', to: '/commandes?onglet=prepare' },
  { key: 'unassigned', label: 'Livraisons sans livreur', icon: 'truck', tone: 'red', to: '/livraisons' },
  { key: 'low_stock', label: 'Stock bas, boutique BurkiBuy', icon: 'stock', tone: 'amber', to: '/stock' },
  { key: 'returns_open', label: 'Retours à traiter', icon: 'ret', tone: 'amber', to: '/retours' },
]
const LOWER = (t: string) => t.charAt(0).toLowerCase() + t.slice(1)

/** Tableau de bord v3 : à faire, chiffres de la période (commandé et encaissé toujours distingués), graphiques. */
export function DashboardPage() {
  const { permissions } = useSession()
  const navigate = useNavigate()
  const allowed = permissions.has('stats.read') || permissions.has('orders.read')
  const canJournal = permissions.has('payments.record') || permissions.has('payments.void')
  const [period, setPeriod] = useState<Period>('week')
  const [custom, setCustom] = useState<[string, string]>(() => range('week'))
  const [from, to] = period === 'custom' ? custom : range(period)
  const data = useQuery({ queryKey: ['dashboard', from, to], queryFn: () => getDashboard(from, to), enabled: allowed })
  const overview = useQuery({ queryKey: ['console_overview'], queryFn: fetchOverview, enabled: allowed })
  const header = useQuery({ queryKey: ['console_header'], queryFn: fetchConsoleHeader, enabled: allowed })
  const journal = useQuery({
    queryKey: ['journal', from, to],
    queryFn: () => getJournal(from, to),
    enabled: allowed && canJournal,
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Tableaux de bord » ou « Commandes ».
      </p>
    )
  }
  // Lot C1 : « Bonjour Moussa », prénom seul ; le nom complet seulement s'il n'y a pas de prénom.
  const who = header.data?.first_name ?? header.data?.name
  const known = TODO.map((t) => ({
    ...t,
    n: t.key === 'returns_open' ? (header.data?.returns_open ?? null) : count(overview.data, t.key),
  })).filter((t) => t.n !== null)
  const todos = known.filter((t) => (t.n ?? 0) > 0)
  const calm = known.filter((t) => t.n === 0)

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
        {data.data?.can_finance && <ExportButton from={from} to={to} />}
      </div>
      {period === 'custom' && (
        <div className="v3-toolbar">
          <label className="v3-field v3-field--inline">
            Du
            <input
              className="v3-select"
              type="date"
              value={custom[0]}
              max={custom[1]}
              onChange={(e) => setCustom([e.target.value, custom[1]])}
            />
          </label>
          <label className="v3-field v3-field--inline">
            Au
            <input
              className="v3-select"
              type="date"
              value={custom[1]}
              min={custom[0]}
              onChange={(e) => setCustom([custom[0], e.target.value])}
            />
          </label>
        </div>
      )}

      {data.error && <LoadError error={data.error} retry={() => void data.refetch()} what="le tableau de bord" />}
      {data.isPending && <p>Chargement…</p>}
      {data.data && (
        <Body
          d={data.data}
          byMethod={journal.data?.by_method ?? null}
          cashedTotal={journal.data?.total_fcfa ?? null}
          onStock={() => void navigate('/stock')}
          todo={
            known.length > 0 && (
              <Card>
                <CardTitle icon="list">À traiter</CardTitle>
                {todos.length > 0 && (
                  <div className="v3-todo2" aria-label="À traiter">
                    {todos.map((t) => (
                      <Link key={t.key} to={t.to} className={t.tone === 'red' ? 'v3-todo2__late' : undefined}>
                        <span className={`v3-todo2__icon v3-tint--${t.tone}`}>
                          <Icon name={t.icon} size={20} />
                        </span>
                        <span className="v3-grow">
                          <b>{t.n}</b>
                          <small>{t.label}</small>
                        </span>
                        <Icon name="chev" size={16} />
                      </Link>
                    ))}
                  </div>
                )}
                <p className="v3-hint">
                  {todos.length === 0
                    ? 'Rien en attente.'
                    : calm.length > 0 && `Rien d’autre en attente : ${calm.map((t) => LOWER(t.label)).join(', ')}.`}
                </p>
              </Card>
            )
          }
        />
      )}
    </section>
  )
}

function Body({
  d,
  byMethod,
  cashedTotal,
  onStock,
  todo,
}: {
  d: Dashboard
  byMethod: Record<string, number> | null
  cashedTotal: number | null
  onStock: () => void
  todo: ReactNode
}) {
  const f = d.finance
  const when = d.from === d.to ? `le ${dm(d.from)}` : `du ${dm(d.from)} au ${dm(d.to)}`
  const lowStock = d.stock_alerts?.count ?? null
  return (
    <>
      <p className="v3-hint v3-dash__when">Sur la période : {when}</p>
      <div className="v3-kpis">
        {f ? (
          <>
            <StatTile
              icon="bag"
              tone="green"
              label="Ventes"
              value={money(f.ordered_fcfa)}
              sub={`Commandes non annulées, toutes boutiques, ${when}.`}
            />
            <StatTile
              icon="wallet"
              tone="green"
              featured
              label="Encaissé par BurkiBuy"
              value={money(f.cashed_fcfa)}
              sub={`Mobile money vérifié et espèces reçues par l’équipe, ${when}.`}
            />
            <StatTile
              icon="cash"
              tone="green"
              label="Encaissé par les vendeurs"
              value={money(f.cashed_sellers_fcfa)}
              sub={`Espèces reçues à la livraison par les vendeurs, ${when}.`}
            />
            <StatTile
              icon="send"
              tone="green"
              label="Pour les vendeurs"
              value={money(f.for_sellers_fcfa)}
              sub="Aujourd’hui : argent disponible des vendeurs et retraits demandés."
            />
          </>
        ) : (
          <>
            <StatTile
              icon="bag"
              tone="blue"
              label="Commandes"
              value={d.orders.placed}
              sub={`dont ${d.orders.cancelled} annulée${d.orders.cancelled > 1 ? 's' : ''}`}
            />
            <StatTile
              icon="check"
              tone="green"
              label="Remises"
              value={d.orders.handed_over}
              sub="livrées, retirées ou terminées"
            />
            <StatTile icon="users" tone="blue" label="Nouveaux clients" value={d.customers.new} />
            <StatTile icon="user" tone="amber" label="Clients acheteurs" value={d.customers.buyers} />
          </>
        )}
      </div>

      {f && (
        <div className="v3-kpis">
          <StatTile
            icon="hour"
            tone="amber"
            label="Reste à encaisser"
            value={money(f.handed_over_unpaid_fcfa)}
            sub={`${f.to_collect_orders} commande${f.to_collect_orders > 1 ? 's' : ''} déjà livrée${f.to_collect_orders > 1 ? 's' : ''} ou retirée${f.to_collect_orders > 1 ? 's' : ''}, pas encore payée${f.to_collect_orders > 1 ? 's' : ''}.`}
          />
          <StatTile
            icon="truck"
            tone="blue"
            label="À payer à la livraison"
            value={money(f.cod_upcoming_fcfa)}
            sub="Commandes en cours, pas encore remises : payées au livreur ou au vendeur."
          />
          <StatTile
            icon="bag"
            tone="blue"
            label="Commandes"
            value={d.orders.placed}
            sub={`dont ${d.orders.cancelled} annulée${d.orders.cancelled > 1 ? 's' : ''} · panier moyen ${money(f.average_basket_fcfa)}`}
          />
          {lowStock !== null && (
            <StatTile
              icon="stock"
              tone="amber"
              label="Stock bas, boutique BurkiBuy"
              value={`${lowStock} article${lowStock > 1 ? 's' : ''}`}
              sub="Même compte que la liste « Stock en alerte »."
              onClick={lowStock > 0 ? onStock : undefined}
            />
          )}
        </div>
      )}
      {todo}

      <div className="v3-dash__grid">
        {d.days.length > 1 ? (
          <DayBars d={d} />
        ) : (
          <Card>
            <CardTitle icon="chart">Par jour</CardTitle>
            <p className="v3-hint">Choisissez une période de plusieurs jours pour voir le graphique.</p>
          </Card>
        )}
        {f && (
          <Card>
            <CardTitle icon="wallet" right={cashedTotal !== null ? <b>{money(cashedTotal)}</b> : undefined}>
              Encaissé par moyen
            </CardTitle>
            {byMethod &&
              Object.entries(byMethod)
                .filter(([, v]) => v > 0)
                .sort((a, b) => b[1] - a[1])
                .map(([m, v]) => (
                  <div key={m} className="v3-line v3-line--big">
                    <PayMethod method={m} size={30} />
                    <span className="v3-grow">{METHOD_NAMES[m] ?? m}</span>
                    <b>{money(v)}</b>
                  </div>
                ))}
            {byMethod && Object.values(byMethod).every((v) => !v) && (
              <p className="v3-hint">Aucun encaissement sur la période.</p>
            )}
            <p className="v3-hint">Encaissé par BurkiBuy et par les vendeurs, sur la période.</p>
          </Card>
        )}
      </div>

      <UnpaidCard />

      <div className="v3-dash__pair">
        <Card>
          <CardTitle icon="trophy">Meilleures ventes</CardTitle>
          {d.top_products.length === 0 ? (
            <p className="v3-hint">Aucune vente sur la période.</p>
          ) : (
            <ol className="v3-rank">
              {d.top_products.map((t, i) => (
                <li key={t.product_id}>
                  <b className="v3-rank__n">{i + 1}</b>
                  <span className="v3-grow">
                    <QuickPeek kind="product" id={t.product_id} label={t.name} />
                  </span>
                  <span className="v3-hint">
                    {t.quantity} vendu{t.quantity > 1 ? 's' : ''}
                    {t.amount_fcfa !== undefined && ` · ${money(t.amount_fcfa)}`}
                  </span>
                </li>
              ))}
            </ol>
          )}
        </Card>
        {d.stock_alerts && (
          <Card>
            <CardTitle
              icon="grid"
              right={
                d.stock_alerts.count > 0 ? (
                  <button type="button" className="v3-link" onClick={onStock}>
                    Voir le stock
                  </button>
                ) : undefined
              }
            >
              Stock en alerte, boutique BurkiBuy ({d.stock_alerts.count})
            </CardTitle>
            {d.stock_alerts.items.length === 0 ? (
              <p className="v3-hint">Aucun article sous son seuil.</p>
            ) : (
              d.stock_alerts.items.map((a) => (
                <div key={a.product_name} className="v3-line">
                  <span className="v3-grow">
                    <b>{a.product_name}</b>
                    <small>seuil {a.threshold}</small>
                  </span>
                  {a.available < 0 ? (
                    <span className="v3-pill v3-pill--bad">manque {-a.available}</span>
                  ) : a.available === 0 ? (
                    <span className="v3-pill v3-pill--bad">rupture</span>
                  ) : (
                    <span className="v3-pill v3-pill--warn">
                      {a.available} (seuil {a.threshold})
                    </span>
                  )}
                </div>
              ))
            )}
          </Card>
        )}
      </div>
      <details className="v3-card v3-defs">
        <summary>
          <Icon name="info" size={18} /> Comment ces chiffres sont calculés
        </summary>
        <ul>
          {DEFINITIONS.map(([name, def]) => (
            <li key={name}>
              <strong>{name}</strong> : {def}
            </li>
          ))}
        </ul>
      </details>
    </>
  )
}

const METHOD_NAMES: Record<string, string> = {
  orange_money: 'Orange Money',
  moov_money: 'Moov Money',
  cash: 'Espèces',
  other: 'Autre',
  mobile_money: 'Mobile money',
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
        icon="chart"
        right={
          finance ? (
            <span className="v3-legend">
              <span>
                <i className="v3-legend__a" />
                Commandé
              </span>
              <span>
                <i className="v3-legend__b" />
                Encaissé (BurkiBuy et vendeurs)
              </span>
            </span>
          ) : undefined
        }
      >
        {finance ? 'Commandé et encaissé par jour' : 'Commandes par jour'}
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

/** Export du rapport « commandé / encaissé » de la période (lot 8.6) : Excel, PDF ou CSV. */
function ExportButton({ from, to }: { from: string; to: string }) {
  const label = (s: string) => STATUS_LABELS[s as OrderStatus] ?? s
  const period = from === to ? `le ${dm(from)}` : `du ${dm(from)} au ${dm(to)}`
  return (
    <ExportMenu
      label="Exporter le rapport"
      load={async () => ({
        title: 'Rapport commandé / encaissé',
        subtitle: period,
        filename: exportName(`rapport-${from}-au-${to}`),
        totals: true,
        rows: await getOrdersReport(from, to),
        columns: [
          { header: 'Commande', value: (r) => r.number, width: 13 },
          { header: 'Date', value: (r) => r.day.split('-').reverse().join('/'), width: 11 },
          { header: 'Client', value: (r) => r.customer, width: 22 },
          { header: 'Statut', value: (r) => label(r.status), width: 16 },
          { header: 'Mode', value: (r) => (r.fulfillment === 'delivery' ? 'Livraison' : 'Retrait'), width: 10 },
          { header: 'Commandé (FCFA)', value: (r) => r.ordered_fcfa, money: true, width: 16 },
          { header: 'Encaissé (FCFA)', value: (r) => r.paid_fcfa, money: true, width: 16 },
          { header: 'Reste (FCFA)', value: (r) => r.balance_fcfa, money: true, width: 14 },
        ],
      })}
      extra={[
        {
          label: 'CSV',
          run: async () => {
            const csv = reportToCsv(await getOrdersReport(from, to), label)
            const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }))
            const a = document.createElement('a')
            a.href = url
            a.download = `burkibuy-commandes-${from}-au-${to}.csv`
            a.click()
            URL.revokeObjectURL(url)
          },
        },
      ]}
    />
  )
}
