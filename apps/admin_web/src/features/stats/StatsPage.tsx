import '../../ui/list/window.css'
import { useQuery } from '@tanstack/react-query'
import { QuickPeek } from '../peek/QuickPeek'
import logoUrl from '../../assets/brand/logo.png'
import { useMemo, useState, type ReactNode } from 'react'
import { Link, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { ExportMenu } from '../../ui/ExportMenu'
import { Icon, type IconName } from '../../ui/Icon'
import { Avatar, Card, CardTitle, Chip, PayMethod } from '../../ui/ui'
import { fetchConsoleHeader } from '../v2/v2Api'
import { CustomerPeek, PeekLinks } from '../peek/Peek'
import { usePublicSettings } from '../../lib/publicSettings'
import { getOrdersReport, reportToCsv } from '../dashboard/dashboardApi'
import { STATUS_LABELS, type OrderStatus } from '../orders/ordersApi'
import {
  basket,
  buildReport,
  type ReportRules,
  cancelRate,
  DAYS,
  defaultGroup,
  fcfa,
  fmt,
  getStats,
  growth,
  heatGrid,
  methods,
  pct,
  peak,
  periodRange,
  profitTiles,
  rangeLabel,
  REPORT_PERIODS,
  returningRate,
  SALES_PERIODS,
  SLOTS,
  trend,
  valuePerCustomer,
  type Group,
  type Period,
  type Stats,
  type Trend,
} from './statsApi'
import { PeriodDetails } from './PeriodDetails'
import { exportStatsExcel, statsReportPdf } from './statsExport'
import { exportLoyaltyExcel, getLoyaltyStats, type LoyaltyStats, shareWithPoints } from './loyaltyStatsApi'
import { getProfit, marginDelta, type Profit } from './profitApi'
import { getMarketStats, rate1 } from './marketApi'
import { MarketTab } from './MarketTab'
import { exportProfitExcel } from './profitExport'

const TABS = {
  ventes: 'Ventes',
  marche: 'Place de marché',
  clients: 'Clients',
  fidelite: 'Fidélité',
  benefice: 'Gain de BurkiBuy',
  rapport: 'Rapport',
} as const
type Tab = keyof typeof TABS
const GROUPS: Record<Group, string> = { day: 'Jour', week: 'Semaine', month: 'Mois' }
const GROUP_TITLE: Record<Group, string> = { day: 'par jour', week: 'par semaine', month: 'par mois' }

/** Statistiques v6 (maquettes ST-W validées le 16/12/2026, D71) : Ventes, Clients, Rapport de la boutique. */
export function StatsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('stats.read') || permissions.has('orders.read')
  const rules = useReportRules()
  const [params, setParams] = useSearchParams()
  const finance = permissions.has('stats.finance')
  const tabs = (Object.keys(TABS) as Tab[]).filter(
    (t) => (t !== 'benefice' || finance) && (t !== 'marche' || permissions.has('stats.read')),
  )
  const tab: Tab = tabs.find((t) => t === params.get('onglet')) ?? 'ventes'
  const [salesPeriod, setSalesPeriod] = useState<Period | 'custom'>('week')
  const [clientPeriod, setClientPeriod] = useState<Period>('month')
  const [marketPeriod, setMarketPeriod] = useState<Period>('month')
  const [loyaltyPeriod, setLoyaltyPeriod] = useState<Period>('month')
  const [profitPeriod, setProfitPeriod] = useState<Period | 'custom'>('calendar')
  const [reportPeriod, setReportPeriod] = useState<Period>('calendar')
  const [custom, setCustom] = useState<[string, string]>(() => periodRange('month'))
  const [groupChoice, setGroupChoice] = useState<Group | null>(null)

  const period = {
    ventes: salesPeriod,
    marche: marketPeriod,
    clients: clientPeriod,
    fidelite: loyaltyPeriod,
    benefice: profitPeriod,
    rapport: reportPeriod,
  }[tab]
  const [from, to] = period === 'custom' ? custom : periodRange(period)
  const group = tab === 'ventes' ? (groupChoice ?? defaultGroup(from, to)) : defaultGroup(from, to)
  const data = useQuery({
    queryKey: ['admin_stats', from, to, group],
    queryFn: () => getStats(from, to, group),
    enabled: allowed && tab !== 'fidelite' && tab !== 'benefice' && tab !== 'marche',
  })
  const market = useQuery({
    queryKey: ['admin_marketplace_stats', from, to],
    queryFn: () => getMarketStats(from, to),
    enabled: allowed && tab === 'marche',
  })
  const profit = useQuery({
    queryKey: ['admin_profit', from, to],
    queryFn: () => getProfit(from, to),
    enabled: allowed && finance && (tab === 'benefice' || tab === 'rapport'),
  })
  const loyalty = useQuery({
    queryKey: ['admin_loyalty_stats', from, to],
    queryFn: () => getLoyaltyStats(from, to),
    enabled: allowed && tab === 'fidelite',
  })
  const header = useQuery({ queryKey: ['console_header'], queryFn: fetchConsoleHeader, enabled: allowed })

  if (!allowed)
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Tableaux de bord » ou « Commandes ».
      </p>
    )

  const s = data.data
  const current = tab === 'fidelite' ? loyalty : tab === 'benefice' ? profit : tab === 'marche' ? market : data
  const periodName =
    period === 'custom'
      ? 'Sur la période'
      : tab === 'rapport'
        ? (REPORT_PERIODS[period as keyof typeof REPORT_PERIODS] ?? 'Sur la période')
        : (SALES_PERIODS[period as keyof typeof SALES_PERIODS] ?? 'Sur la période')

  const chips = (list: Record<string, string>, value: string, set: (p: Period) => void) =>
    Object.entries(list).map(([k, l]) => (
      <Chip key={k} active={k === value} onClick={() => set(k as Period)}>
        {l}
      </Chip>
    ))

  return (
    <section className="v3-page st-page">
      <h1 className="v3-sr">Statistiques</h1>
      <div className="v3-toolbar st-toolbar">
        <div className="st-seg" role="tablist" aria-label="Partie">
          {tabs.map((t) => (
            <button
              key={t}
              type="button"
              role="tab"
              aria-selected={tab === t}
              className={tab === t ? 'is-on' : ''}
              onClick={() => setParams(t === 'ventes' ? {} : { onglet: t }, { replace: true })}
            >
              {TABS[t]}
            </button>
          ))}
        </div>
        <span className="v3-grow" />
        <div className="st-chips" role="group" aria-label="Période">
          {tab === 'ventes' && (
            <>
              {chips(SALES_PERIODS, salesPeriod, (p) => {
                setSalesPeriod(p)
                setGroupChoice(null)
              })}
              <Chip
                active={salesPeriod === 'custom'}
                onClick={() => {
                  setSalesPeriod('custom')
                  setGroupChoice(null)
                }}
              >
                Dates…
              </Chip>
              <span className="st-vs">vs période précédente</span>
            </>
          )}
          {tab === 'marche' &&
            chips(
              {
                week: '7 derniers jours',
                month: '30 derniers jours',
                calendar: 'Ce mois',
                lastmonth: 'Mois dernier',
                year: 'Cette année',
              },
              marketPeriod,
              setMarketPeriod,
            )}
          {tab === 'clients' &&
            chips(
              { week: '7 jours', month: '30 jours', calendar: 'Ce mois', year: 'Cette année' },
              clientPeriod,
              setClientPeriod,
            )}
          {tab === 'fidelite' && (
            <>
              {chips(
                { week: '7 jours', month: '30 jours', calendar: 'Ce mois', year: 'Cette année' },
                loyaltyPeriod,
                setLoyaltyPeriod,
              )}
              <span className="st-vs">vs période précédente</span>
            </>
          )}
          {tab === 'benefice' && (
            <>
              {chips(
                { week: '7 jours', calendar: 'Ce mois', lastmonth: 'Mois dernier', year: 'Cette année' },
                profitPeriod,
                setProfitPeriod,
              )}
              <Chip active={profitPeriod === 'custom'} onClick={() => setProfitPeriod('custom')}>
                Dates…
              </Chip>
              <span className="st-vs">vs période précédente</span>
            </>
          )}
          {tab === 'rapport' && chips(REPORT_PERIODS, reportPeriod, setReportPeriod)}
        </div>
        {profit.data && tab === 'benefice' && (
          <ExportMenu
            items={[
              {
                tag: 'XLS',
                label: 'Excel (.xlsx)',
                hint: 'Gain, articles, catégories, dépenses',
                run: () => exportProfitExcel(profit.data),
              },
            ]}
          />
        )}
        {s && tab !== 'rapport' && tab !== 'fidelite' && tab !== 'benefice' && tab !== 'marche' && <StatsExport s={s} />}
        {loyalty.data && tab === 'fidelite' && (
          <ExportMenu
            items={[
              {
                tag: 'XLS',
                label: 'Excel (.xlsx)',
                hint: 'Chiffres, par jour, clients',
                run: () => exportLoyaltyExcel(loyalty.data),
              },
            ]}
          />
        )}
        {s && tab === 'rapport' && (
          <PdfButton run={() => statsReportPdf(s, periodName, header.data?.name ?? null, rules, profit.data ?? null)} />
        )}
      </div>
      {((tab === 'ventes' && salesPeriod === 'custom') || (tab === 'benefice' && profitPeriod === 'custom')) && (
        <div className="v3-toolbar">
          <label className="v3-field v3-field--inline">
            Du
            <input
              className="v3-select"
              type="date"
              value={custom[0]}
              max={custom[1]}
              onChange={(e) => e.target.value && setCustom([e.target.value, custom[1]])}
            />
          </label>
          <label className="v3-field v3-field--inline">
            Au
            <input
              className="v3-select"
              type="date"
              value={custom[1]}
              min={custom[0]}
              onChange={(e) => e.target.value && setCustom([custom[0], e.target.value])}
            />
          </label>
        </div>
      )}
      {current.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {current.error.message}
        </p>
      )}
      {current.isPending && <p>Chargement…</p>}
      {market.data && tab === 'marche' && <MarketTab m={market.data} />}
      {profit.data && tab === 'benefice' && <ProfitTab pr={profit.data} />}
      {loyalty.data && tab === 'fidelite' && <LoyaltyTab l={loyalty.data} />}
      {s && tab === 'ventes' && (
        <>
          <SalesTab s={s} group={group} setGroup={setGroupChoice} />
          <PeriodDetails from={from} to={to} />
        </>
      )}
      {s && tab === 'clients' && <CustomersTab s={s} />}
      {s && tab === 'rapport' && (
        <ReportTab s={s} periodName={periodName} author={header.data?.name ?? null} profit={profit.data ?? null} />
      )}
    </section>
  )
}

/** Bouton orange « Télécharger le PDF » (maquette ST-W-Rapport). */
function PdfButton({ run }: { run: () => Promise<void> }) {
  const [state, setState] = useState<'idle' | 'busy' | 'done' | string>('idle')
  return (
    <span className="v3-export">
      <button
        type="button"
        className="v3-btn v3-btn--primary v3-btn--sm"
        disabled={state === 'busy'}
        onClick={async () => {
          setState('busy')
          try {
            await run()
            setState('done')
          } catch (e) {
            setState(e instanceof Error ? e.message : 'Export impossible.')
          }
        }}
      >
        <Icon name="doc" size={16} />
        {state === 'busy' ? 'Préparation…' : 'Télécharger le PDF'}
      </button>
      {state === 'done' && (
        <span className="v3-export__msg" role="status">
          Fichier PDF prêt.
        </span>
      )}
      {state !== 'idle' && state !== 'busy' && state !== 'done' && (
        <span className="v3-export__msg v3-export__msg--err" role="alert">
          {state}
        </span>
      )}
    </span>
  )
}

function StatsExport({ s }: { s: Stats }) {
  const rules = useReportRules()
  const label = (x: string) => STATUS_LABELS[x as OrderStatus] ?? x
  return (
    <ExportMenu
      items={[
        { tag: 'XLS', label: 'Excel (.xlsx)', hint: 'Un onglet par partie', run: () => exportStatsExcel(s) },
        {
          tag: 'PDF',
          label: 'Rapport PDF',
          hint: 'Mis en page avec graphique',
          run: () => statsReportPdf(s, 'Sur la période', null, rules),
        },
        ...(s.can_finance
          ? [
              {
                tag: 'CSV',
                label: 'Détail des commandes',
                hint: 'Pour un autre logiciel',
                run: async () => {
                  const csv = reportToCsv(await getOrdersReport(s.from, s.to), label)
                  const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }))
                  const a = document.createElement('a')
                  a.href = url
                  a.download = `burkibuy-commandes-${s.from}-au-${s.to}.csv`
                  a.click()
                  URL.revokeObjectURL(url)
                },
              },
            ]
          : []),
      ]}
    />
  )
}

// ------------------------------------------------------------------------------------------------ Éléments communs
function TrendLine({ t, short = false }: { t: Trend; short?: boolean }) {
  if (!t) return <span className="st-trend st-trend--none">pas de comparaison</span>
  return (
    <span className={`st-trend ${t.good ? 'st-trend--good' : 'st-trend--bad'}`}>
      <b>
        {t.dir !== 'flat' && <Icon name={t.dir === 'up' ? 'up' : 'down'} size={12} stroke={2.4} />}
        {t.text}
      </b>
      {!short && ' vs période précédente'}
    </span>
  )
}

function Kpi({
  icon,
  tone,
  label,
  value,
  t,
  spark,
}: {
  icon: IconName
  tone: string
  label: string
  value: ReactNode
  t: Trend
  spark?: number[]
}) {
  return (
    <div className="v3-card st-kpi">
      <span className="st-kpi__head">
        <span className={`st-kpi__icon v3-tint--${tone}`}>
          <Icon name={icon} size={16} />
        </span>
        {label}
      </span>
      <b className="st-kpi__value">{value}</b>
      <span className="st-kpi__foot">
        <TrendLine t={t} />
        {spark && spark.length > 1 && <Spark values={spark} />}
      </span>
    </div>
  )
}

function Spark({ values }: { values: number[] }) {
  const max = Math.max(1, ...values)
  const pts = values.map((v, i) => `${(i / (values.length - 1)) * 70},${22 - (v / max) * 20}`).join(' ')
  return (
    <svg className="st-spark" width="72" height="24" viewBox="0 0 72 24" aria-hidden>
      <polyline points={pts} fill="none" stroke="var(--mm-color-primary)" strokeWidth="2" strokeLinejoin="round" />
    </svg>
  )
}

function Bar({
  label,
  value,
  share,
  dark = false,
}: {
  label: ReactNode
  value: ReactNode
  share: number
  dark?: boolean
}) {
  return (
    <div className="st-bar">
      <span className="st-bar__row">
        <span className="v3-grow">{label}</span>
        {value}
      </span>
      <span className="st-bar__track">
        <span
          className={`st-bar__fill${dark ? ' st-bar__fill--dark' : ''}`}
          style={{ width: `${Math.max(share, 2)}%` }}
        />
      </span>
    </div>
  )
}

function Kv({ k, v }: { k: ReactNode; v: ReactNode }) {
  return (
    <div className="st-kv">
      <span>{k}</span>
      <b>{v}</b>
    </div>
  )
}

const axis = (at: string, group: Group) =>
  group === 'month'
    ? new Date(`${at}T12:00:00`).toLocaleDateString('fr-FR', { month: 'short' })
    : `${Number(at.slice(8, 10))}/${Number(at.slice(5, 7))}`

/** Courbes commandé (orange, aire) et encaissé (encre), info-bulle au survol, tableau des valeurs. */
function LineChart({ s, height = 200, width = 640 }: { s: Stats; height?: number; width?: number }) {
  const [hover, setHover] = useState<number | null>(null)
  const W = width
  const H = height
  const pad = { l: 8, r: 8, t: 10, b: 22 }
  const a = s.series.map((x) => (s.can_finance ? (x.ordered_fcfa ?? 0) : x.orders))
  const b = s.series.map((x) => x.cashed_fcfa ?? 0)
  const max = Math.max(1, ...a, ...(s.can_finance ? b : []))
  const n = Math.max(1, s.series.length - 1)
  const x = (i: number) => pad.l + (i / n) * (W - pad.l - pad.r)
  const y = (v: number) => pad.t + (1 - v / max) * (H - pad.t - pad.b)
  const line = (v: number[]) => v.map((val, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)},${y(val).toFixed(1)}`).join('')
  const area = `${line(a)}L${x(a.length - 1)},${H - pad.b}L${x(0)},${H - pad.b}Z`
  const step = Math.max(1, Math.ceil(s.series.length / 6))
  const h = hover != null ? s.series[hover] : null
  return (
    <div className="st-line">
      <svg
        viewBox={`0 0 ${W} ${H}`}
        role="img"
        aria-label={s.can_finance ? 'Montants commandés et encaissés' : 'Nombre de commandes'}
        onMouseLeave={() => setHover(null)}
        onMouseMove={(e) => {
          const r = e.currentTarget.getBoundingClientRect()
          const rel = ((e.clientX - r.left) / r.width) * W
          setHover(Math.max(0, Math.min(s.series.length - 1, Math.round(((rel - pad.l) / (W - pad.l - pad.r)) * n))))
        }}
      >
        {[0, 0.5, 1].map((k) => (
          <line
            key={k}
            x1={pad.l}
            x2={W - pad.r}
            y1={pad.t + k * (H - pad.t - pad.b)}
            y2={pad.t + k * (H - pad.t - pad.b)}
            className="st-gridline"
          />
        ))}
        {s.series.length > 1 && <path d={area} className="st-area" />}
        {s.series.length > 1 && <path d={line(a)} className="st-stroke st-stroke--a" />}
        {s.can_finance && s.series.length > 1 && <path d={line(b)} className="st-stroke st-stroke--b" />}
        {s.series.length === 1 && <circle cx={x(0)} cy={y(a[0] ?? 0)} r={5} className="st-dot" />}
        {hover != null && (
          <>
            <line x1={x(hover)} x2={x(hover)} y1={pad.t} y2={H - pad.b} className="st-cross" />
            <circle cx={x(hover)} cy={y(a[hover] ?? 0)} r={4.5} className="st-dot" />
            {s.can_finance && <circle cx={x(hover)} cy={y(b[hover] ?? 0)} r={4.5} className="st-dot st-dot--b" />}
          </>
        )}
        {s.series.map((p, i) =>
          i % step === 0 ? (
            <text
              key={p.at}
              x={x(i)}
              y={H - 5}
              textAnchor={i === 0 ? 'start' : i === s.series.length - 1 ? 'end' : 'middle'}
              className="st-axis"
            >
              {axis(p.at, s.group)}
            </text>
          ) : null,
        )}
      </svg>
      {h && (
        <div className="st-tip" style={{ left: `${(x(hover!) / W) * 100}%` }} role="status">
          <b>{s.group === 'day' ? rangeLabel(h.at, h.at) : `${GROUPS[s.group]} du ${axis(h.at, 'day')}`}</b>
          {s.can_finance ? (
            <>
              <span>
                <i className="st-key st-key--a" /> Commandé <b>{fcfa(h.ordered_fcfa)}</b>
              </span>
              <span>
                <i className="st-key st-key--b" /> Encaissé <b>{fcfa(h.cashed_fcfa)}</b>
              </span>
            </>
          ) : null}
          <span>
            {h.orders} commande{h.orders > 1 ? 's' : ''}
          </span>
        </div>
      )}
      <details className="v3-chart__table">
        <summary>Voir les valeurs</summary>
        <table>
          <thead>
            <tr>
              <th>Date</th>
              <th>Commandes</th>
              {s.can_finance && <th>Commandé</th>}
              {s.can_finance && <th>Encaissé</th>}
            </tr>
          </thead>
          <tbody>
            {s.series.map((p) => (
              <tr key={p.at}>
                <td>{axis(p.at, s.group === 'month' ? 'month' : 'day')}</td>
                <td>{p.orders}</td>
                {s.can_finance && <td>{fcfa(p.ordered_fcfa)}</td>}
                {s.can_finance && <td>{fcfa(p.cashed_fcfa)}</td>}
              </tr>
            ))}
          </tbody>
        </table>
      </details>
    </div>
  )
}

function Legend({ s }: { s: Stats }) {
  if (!s.can_finance) return null
  return (
    <span className="v3-legend">
      <span>
        <i className="st-key st-key--a" /> Commandé
      </span>
      <span>
        <i className="st-key st-key--b" /> Encaissé (BurkiBuy et vendeurs)
      </span>
    </span>
  )
}

// ------------------------------------------------------------------------------------------------ Ventes
function SalesTab({ s, group, setGroup }: { s: Stats; group: Group; setGroup: (g: Group) => void }) {
  const c = s.current
  const p = s.previous
  const ordered = s.series.map((x) => x.ordered_fcfa ?? 0)
  const cashed = s.series.map((x) => x.cashed_fcfa ?? 0)
  const pay = methods(s)
  const cashTotal = pay.reduce((a, m) => a + m.amount, 0)
  const totalQ = s.by_category.reduce((a, x) => a + x.quantity, 0)
  const totalCat = s.by_category.reduce((a, x) => a + (x.amount_fcfa ?? 0), 0)
  const kept = s.fulfillment.delivery + s.fulfillment.pickup
  const maxDistrict = Math.max(1, ...s.districts.map((d) => d.orders))
  const buyers = c.active_customers
  return (
    <>
      <div className="st-kpis">
        {s.can_finance && (
          <>
            <Kpi
              icon="box"
              tone="orange"
              label="Montant commandé"
              value={fcfa(c.ordered_fcfa)}
              t={trend(c.ordered_fcfa, p.ordered_fcfa)}
              spark={ordered}
            />
            <Kpi
              icon="wallet"
              tone="green"
              label="Montant encaissé"
              value={fcfa(c.cashed_fcfa)}
              t={trend(c.cashed_fcfa, p.cashed_fcfa)}
              spark={cashed}
            />
          </>
        )}
        <Kpi
          icon="bag"
          tone="blue"
          label="Commandes"
          value={fmt(c.orders)}
          t={trend(c.orders, p.orders, 'diff')}
          spark={s.series.map((x) => x.orders)}
        />
        {s.can_finance && (
          <Kpi icon="tag" tone="violet" label="Panier moyen" value={fcfa(basket(c))} t={trend(basket(c), basket(p))} />
        )}
        <Kpi
          icon="bag"
          tone="orange"
          label="Articles vendus"
          value={fmt(c.items_sold)}
          t={trend(c.items_sold, p.items_sold, 'diff')}
        />
        <Kpi
          icon="users"
          tone="blue"
          label="Nouveaux clients"
          value={fmt(c.new_customers)}
          t={trend(c.new_customers, p.new_customers, 'diff')}
        />
        <Kpi
          icon="x"
          tone="red"
          label="Taux d’annulation"
          value={`${cancelRate(c)} %`}
          t={trend(cancelRate(c), cancelRate(p), 'pts', true)}
        />
        <Kpi
          icon="clock"
          tone="green"
          label="Délai moyen de remise"
          value={c.handover_days != null ? `${fmt(c.handover_days, 1)} jour${c.handover_days >= 2 ? 's' : ''}` : '—'}
          t={trend(c.handover_days, p.handover_days, 'days', true)}
        />
      </div>

      <div className="st-grid st-grid--chart">
        <Card>
          <CardTitle
            icon="chart"
            right={
              <span className="st-chartbar">
                <Legend s={s} />
                <span className="st-groups" role="group" aria-label="Regroupement">
                  {(Object.keys(GROUPS) as Group[]).map((g) => (
                    <Chip key={g} active={g === group} onClick={() => setGroup(g)}>
                      {GROUPS[g]}
                    </Chip>
                  ))}
                </span>
              </span>
            }
          >
            {s.can_finance ? 'Commandé et encaissé' : 'Commandes'} {GROUP_TITLE[group]}
          </CardTitle>
          <LineChart s={s} height={230} />
        </Card>
        {s.can_finance && (
          <Card>
            <CardTitle icon="wallet" right={<b>{fcfa(cashTotal)}</b>}>
              Encaissé par moyen
            </CardTitle>
            {pay.length === 0 ? (
              <p className="v3-hint">Aucun encaissement sur la période.</p>
            ) : (
              <>
                <div className="st-stack" aria-hidden>
                  {pay.map((m) => (
                    <span key={m.method} className={`st-stack__${m.method}`} style={{ flexGrow: m.amount }} />
                  ))}
                </div>
                {pay.map((m) => (
                  <div key={m.method} className="st-method">
                    <PayMethod method={m.method} size={28} />
                    <span className="v3-grow">{m.label}</span>
                    <b>{fcfa(m.amount)}</b>
                    <small>{m.share} %</small>
                  </div>
                ))}
              </>
            )}
            {(s.outstanding_fcfa ?? 0) > 0 && (
              <p className="st-note st-note--warn">
                <b>{fcfa(s.outstanding_fcfa)}</b> restent à encaisser
                {(s.handed_over_unpaid_fcfa ?? 0) > 0 && (
                  <>, dont {fcfa(s.handed_over_unpaid_fcfa)} de commandes déjà remises</>
                )}
                .
              </p>
            )}
          </Card>
        )}
      </div>

      <div className="st-grid st-grid--products">
        <Card>
          <CardTitle icon="grid">Ventes par catégorie</CardTitle>
          {s.by_category.length === 0 && <p className="v3-hint">Aucune vente sur la période.</p>}
          {s.by_category.map((x) => (
            <Bar
              key={x.name}
              label={x.name}
              share={s.can_finance ? pct(x.amount_fcfa ?? 0, totalCat) : pct(x.quantity, totalQ)}
              value={
                <span className="st-bar__val">
                  <b>{s.can_finance ? fcfa(x.amount_fcfa) : `${x.quantity} pièces`}</b>
                  <small>{s.can_finance ? pct(x.amount_fcfa ?? 0, totalCat) : pct(x.quantity, totalQ)} %</small>
                </span>
              }
            />
          ))}
        </Card>
        <Card>
          <CardTitle icon="trophy">Articles</CardTitle>
          {s.top_products.length === 0 ? (
            <p className="v3-hint">Aucune vente sur la période.</p>
          ) : (
            <table className="st-table">
              <thead>
                <tr>
                  <th>Article</th>
                  <th>Pièces</th>
                  {s.can_finance && <th>Commandé</th>}
                  <th>Évol.</th>
                </tr>
              </thead>
              <tbody>
                {s.top_products.map((t) => {
                  const g = growth(t.quantity, t.previous_quantity)
                  return (
                    <tr key={t.product_id ?? t.name}>
                      <td>
                        <span className="st-thumb">
                          <Icon name="bag" size={15} />
                        </span>
                        <b>
                          <QuickPeek kind="product" id={t.product_id} label={t.name} />
                        </b>
                      </td>
                      <td>{t.quantity}</td>
                      {s.can_finance && <td>{fcfa(t.amount_fcfa)}</td>}
                      <td>
                        {g == null ? (
                          <span className="st-trend st-trend--none">nouveau</span>
                        ) : (
                          <TrendLine t={trend(t.quantity, t.previous_quantity)} short />
                        )}
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          )}
        </Card>
      </div>

      <div className="st-grid st-grid--three">
        <Card>
          <CardTitle icon="truck">Remise et quartiers</CardTitle>
          <div className="st-split">
            <div className="st-box st-box--orange">
              <small>Livraison</small>
              <b>{pct(s.fulfillment.delivery, kept)} %</b>
              <small>
                {s.fulfillment.delivery} commande{s.fulfillment.delivery > 1 ? 's' : ''}
              </small>
            </div>
            <div className="st-box">
              <small>Retrait</small>
              <b>{pct(s.fulfillment.pickup, kept)} %</b>
              <small>
                {s.fulfillment.pickup} commande{s.fulfillment.pickup > 1 ? 's' : ''}
              </small>
            </div>
          </div>
          {s.districts.map((d) => (
            <Bar key={d.name} label={d.name} value={<b>{d.orders} cmd</b>} share={pct(d.orders, maxDistrict)} dark />
          ))}
        </Card>
        <Card>
          <CardTitle icon="users">Clients</CardTitle>
          <div className="st-split st-split--3">
            <div className="st-box st-box--blue">
              <small>Nouveaux</small>
              <b>{c.new_customers}</b>
              <small>{pct(c.new_customers, buyers)} % des acheteurs</small>
            </div>
            <div className="st-box st-box--green">
              <small>Fidèles</small>
              <b>{c.returning_customers}</b>
              <small>2 commandes et +</small>
            </div>
            <div className="st-box">
              <small>Invités</small>
              <b>{c.guest_customers}</b>
              <small>sans compte</small>
            </div>
          </div>
          <TopCustomers s={s} limit={3} />
        </Card>
        <Card>
          <CardTitle icon="clock">Rapidité et qualité</CardTitle>
          <Quality s={s} />
        </Card>
      </div>

      <Card>
        <CardTitle icon="spark">Jours et heures forts</CardTitle>
        <Heatmap s={s} />
      </Card>
    </>
  )
}

function Quality({ s }: { s: Stats }) {
  const c = s.current
  return (
    <>
      <Kv k="Reçue → confirmée" v={c.confirm_minutes != null ? minutes(c.confirm_minutes) : '—'} />
      <Kv k="Commande → remise" v={c.handover_days != null ? `${fmt(c.handover_days, 1)} jour` : '—'} />
      <Kv
        k="Captures vérifiées en moins d’1 h"
        v={c.proofs_reviewed > 0 ? `${pct(c.proofs_fast, c.proofs_reviewed)} %` : '—'}
      />
      <Kv
        k="Annulations"
        v={c.cancelled > 0 && s.cancel_reason ? `${c.cancelled} · ${s.cancel_reason}` : c.cancelled}
      />
      <Kv
        k="Retours"
        v={
          c.returns > 0 && c.items_sold > 0
            ? `${c.returns} · ${fmt((c.returns / c.items_sold) * 100, 1)} % des pièces`
            : c.returns
        }
      />
      <Kv
        k="Note moyenne des avis"
        v={c.rating != null ? `${fmt(c.rating, 1)} / 5 · ${c.reviews} avis` : 'aucun avis'}
      />
    </>
  )
}

function minutes(m: number) {
  if (m < 60) return `${fmt(m)} min`
  const h = Math.floor(m / 60)
  return `${h} h ${String(Math.round(m % 60)).padStart(2, '0')}`
}

function Heatmap({ s }: { s: Stats }) {
  const g = heatGrid(s)
  const max = Math.max(1, ...g.flat())
  const pk = peak(s)
  return (
    <>
      <div className="st-heat" role="table" aria-label="Commandes par jour et par heure">
        <span role="row" className="st-heat__row">
          <span />
          {DAYS.map((d) => (
            <span key={d} role="columnheader" className="st-heat__day">
              {d.slice(0, 3)}
            </span>
          ))}
        </span>
        {SLOTS.map((sl, r) => (
          <span role="row" key={sl.label} className="st-heat__row">
            <span role="rowheader" className="st-heat__slot" title={sl.title}>
              {sl.label}
            </span>
            {g[r]!.map((n, d) => (
              <span
                key={d}
                role="cell"
                className="st-heat__cell"
                title={`${DAYS[d]}, ${sl.title} : ${n} commande${n > 1 ? 's' : ''}`}
                style={{
                  opacity: n === 0 ? 0.35 : 0.35 + 0.65 * (n / max),
                  background: n === 0 ? 'var(--v3-soft)' : undefined,
                }}
              />
            ))}
          </span>
        ))}
      </div>
      <p className="v3-hint">
        {pk
          ? `Le ${pk.day.toLowerCase()} vers ${pk.slot} concentre le plus de commandes.`
          : 'Aucune commande sur la période.'}
      </p>
    </>
  )
}

function TopCustomers({ s, limit = 5 }: { s: Stats; limit?: number }) {
  if (!s.top_customers) return <p className="v3-hint">Les noms des clients demandent la permission « Clients ».</p>
  if (s.top_customers.length === 0) return <p className="v3-hint">Aucun client sur la période.</p>
  return (
    <div className="st-people">
      {s.top_customers.slice(0, limit).map((t) => (
        <div key={t.id} className="st-person">
          <Avatar name={t.name} size={30} />
          <span className="v3-grow st-person__inline">
            <CustomerPeek name={t.name} customerId={t.id} /> <small>· {t.orders} cmd</small>
          </span>
          {s.can_finance && <b>{fcfa(t.amount_fcfa)}</b>}
        </div>
      ))}
    </div>
  )
}

// ------------------------------------------------------------------------------------------------ Clients
const SEXES = { female: 'Femmes', male: 'Hommes', unknown: 'Non précisé' } as const
type Sex = keyof typeof SEXES
/** Sexe des acheteurs, leurs achats et leurs catégories (lot 5, maquette L5-6). */
function GenderCards({ g, finance }: { g: NonNullable<Stats['genders']>; finance: boolean }) {
  const [only, setOnly] = useState<'all' | 'female' | 'male'>('all')
  const all = Object.keys(SEXES) as Sex[]
  const shown = only === 'all' ? all : [only]
  const of = (k: Sex) => g.groups[k]
  const n = (k: Sex) => of(k)?.buyers ?? 0
  const hidden = all.some((k) => of(k)?.hidden)
  const cell = (k: Sex, v: number | null | undefined, format: (v: number) => string) => (of(k)?.hidden || v == null ? '—' : format(v))
  return (
    <>
      <div className="st-grid st-sex">
        <div className="st-sex__col">
          <Card>
            <CardTitle icon="users" right={<small className="v3-hint">{fmt(g.buyers)} acheteur{g.buyers > 1 ? 's' : ''}</small>}>
              Sexe des acheteurs
            </CardTitle>
            <div className="st-sexbar" aria-hidden="true">
              {all.filter((k) => n(k) > 0).map((k) => (
                <span key={k} className={`is-${k}`} style={{ flexGrow: n(k) }} />
              ))}
            </div>
            <div className="st-sexes">
              {all.map((k) => (
                <span key={k}>
                  <small>
                    <i className={`is-${k}`} />
                    {SEXES[k]}
                  </small>
                  {of(k)?.hidden ? (
                    <b title="Groupe trop petit pour être détaillé">Moins de {g.min_group}</b>
                  ) : (
                    <span>
                      <b>{fmt(n(k))}</b> <small>{pct(n(k), g.buyers)} %</small>
                    </span>
                  )}
                </span>
              ))}
            </div>
          </Card>
          <Card>
            <CardTitle
              icon="bag"
              right={
                <select className="mm-input st-sexpick" aria-label="Femmes et hommes" value={only} onChange={(e) => setOnly(e.target.value as typeof only)}>
                  <option value="all">Femmes et hommes</option>
                  <option value="female">Femmes</option>
                  <option value="male">Hommes</option>
                </select>
              }
            >
              Achats
            </CardTitle>
            <table className="st-sextable">
              <thead>
                <tr>
                  <td />
                  {shown.map((k) => (
                    <th key={k} scope="col">
                      {SEXES[k]}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {(
                  [
                    ['Commandes', (k: Sex) => cell(k, of(k)?.orders, fmt)],
                    ...(finance
                      ? ([
                          ['Encaissé', (k: Sex) => cell(k, of(k)?.cashed_fcfa, fcfa)],
                          ['Panier moyen', (k: Sex) => cell(k, of(k)?.basket_fcfa, fcfa)],
                        ] as const)
                      : []),
                    ['Déjà revenus', (k: Sex) => cell(k, of(k)?.back_percent, (v) => `${fmt(v)} %`)],
                  ] as const
                ).map(([label, value]) => (
                  <tr key={label}>
                    <th scope="row">{label}</th>
                    {shown.map((k) => (
                      <td key={k}>{value(k)}</td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </Card>
        </div>
        <Card>
          <CardTitle icon="list">Par catégorie</CardTitle>
          {g.categories.length === 0 && <p className="v3-hint">Pas encore assez d’acheteurs par catégorie.</p>}
          {g.categories.map((c) => (
            <div key={c.name} className="st-sexcat">
              <b>{c.name}</b>
              {only !== 'male' && <span>{c.female} %</span>}
              <span className="st-sexbar" role="img" aria-label={`Femmes ${c.female} %, hommes ${c.male} %`}>
                {c.female > 0 && <span className="is-female" style={{ flexGrow: c.female }} />}
                {c.male > 0 && <span className="is-male" style={{ flexGrow: c.male }} />}
              </span>
              {only !== 'female' && <span>{c.male} %</span>}
            </div>
          ))}
        </Card>
      </div>
      <p className="v3-hint st-sexnote">
        <Icon name="lock" size={16} />
        {hidden || g.categories.length === 0 ? `Un groupe de moins de ${g.min_group} personnes n’est pas détaillé.` : 'Donné librement par les clients, jamais montré aux vendeurs.'}
      </p>
    </>
  )
}

function CustomersTab({ s }: { s: Stats }) {
  const settings = usePublicSettings()
  const c = s.current
  const p = s.previous
  const maxWeek = Math.max(1, ...s.new_by_week.map((w) => w.customers))
  const withAccount = c.active_customers - c.guest_customers
  return (
    <>
      <div className="st-kpis">
        <Kpi
          icon="users"
          tone="blue"
          label="Clients actifs"
          value={fmt(c.active_customers)}
          t={trend(c.active_customers, p.active_customers, 'diff')}
        />
        <Kpi
          icon="user"
          tone="orange"
          label="Nouveaux clients"
          value={fmt(c.new_customers)}
          t={trend(c.new_customers, p.new_customers, 'diff')}
        />
        <Kpi
          icon="ret"
          tone="green"
          label="Taux de réachat"
          value={`${returningRate(c)} %`}
          t={trend(returningRate(c), returningRate(p), 'pts')}
        />
        {s.can_finance && (
          <Kpi
            icon="wallet"
            tone="amber"
            label="Valeur par client"
            value={fcfa(valuePerCustomer(c))}
            t={trend(valuePerCustomer(c), valuePerCustomer(p))}
          />
        )}
      </div>
      <div className="st-grid st-grid--clients">
        <Card>
          <CardTitle icon="users">Qui achète</CardTitle>
          <div className="st-split st-split--2x2">
            <div className="st-box st-box--blue">
              <small>Avec compte</small>
              <b>{withAccount}</b>
              <small>{pct(withAccount, c.active_customers)} %</small>
            </div>
            <div className="st-box">
              <small>Invités</small>
              <b>{c.guest_customers}</b>
              <small>{pct(c.guest_customers, c.active_customers)} %</small>
            </div>
            <div className="st-box st-box--orange">
              <small>1re commande</small>
              <b>{c.new_customers}</b>
              <small>nouveaux</small>
            </div>
            <div className="st-box st-box--green">
              <small>Fidèles</small>
              <b>{c.returning_customers}</b>
              <small>{settings.loyalMin} cmd et +</small>
            </div>
          </div>
        </Card>
        <Card>
          <CardTitle icon="chart">Nouveaux clients par semaine</CardTitle>
          <div className="st-cols" role="img" aria-label="Nouveaux clients par semaine, huit dernières semaines">
            {s.new_by_week.map((w, i) => (
              <span key={w.week} className="st-col" title={`Semaine du ${rangeLabel(w.week, w.week)} : ${w.customers}`}>
                <small>{w.customers || ''}</small>
                <span
                  className={`st-col__bar${i === s.new_by_week.length - 1 ? ' is-last' : ''}`}
                  style={{ height: `${Math.max((w.customers / maxWeek) * 100, 3)}%` }}
                />
                <small>S{isoWeek(w.week)}</small>
              </span>
            ))}
          </div>
        </Card>
        <Card>
          <CardTitle icon="clock">Habitudes</CardTitle>
          <Kv
            k="Délai moyen entre deux commandes"
            v={s.habits.days_between_orders != null ? `${fmt(s.habits.days_between_orders)} jours` : '—'}
          />
          <Kv
            k="Commandes par client actif"
            v={s.habits.orders_per_customer != null ? fmt(s.habits.orders_per_customer, 1) : '—'}
          />
          {s.can_finance && (
            <>
              <Kv k="Panier moyen · nouveau client" v={fcfa(s.habits.basket_new_fcfa)} />
              <Kv k="Panier moyen · client fidèle" v={fcfa(s.habits.basket_returning_fcfa)} />
            </>
          )}
          <Kv
            k="Clients ayant laissé un avis"
            v={c.reviewers > 0 && c.rating != null ? `${c.reviewers} · note ${fmt(c.rating, 1)}` : c.reviewers}
          />
        </Card>
      </div>
      {s.genders && <GenderCards g={s.genders} finance={s.can_finance} />}
      <div className="st-grid st-grid--three">
        <Card>
          <CardTitle icon="trophy" right={<small className="v3-hint">sur la période</small>}>
            Meilleurs clients
          </CardTitle>
          <TopCustomers s={s} />
        </Card>
        <Card>
          <CardTitle
            icon="ret"
            right={<small className="v3-hint">plus de {settings.relaunchDays} jours sans commande</small>}
          >
            À relancer
          </CardTitle>
          {!s.to_relaunch ? (
            <p className="v3-hint">Demande la permission « Clients ».</p>
          ) : s.to_relaunch.length === 0 ? (
            <p className="v3-hint">Aucun client à relancer.</p>
          ) : (
            <div className="st-people">
              {s.to_relaunch.map((t) => (
                <div key={t.id} className="st-person">
                  <Avatar name={t.name} size={30} />
                  <span className="v3-grow">
                    <CustomerPeek name={t.name} customerId={t.id} />
                    <small>
                      dernière commande il y a {t.days} jours · {t.orders} cmd
                    </small>
                  </span>
                  {t.whatsapp && (
                    <a
                      className="st-wa"
                      href={`https://wa.me/${t.whatsapp.replace(/\D/g, '')}`}
                      target="_blank"
                      rel="noreferrer"
                    >
                      <Icon name="chat" size={14} />
                      WhatsApp
                    </a>
                  )}
                </div>
              ))}
            </div>
          )}
        </Card>
        <Card>
          <CardTitle icon="wallet">Reste à payer</CardTitle>
          {!s.dues ? (
            <p className="v3-hint">Demande les permissions « Clients » et « Montants ».</p>
          ) : s.dues.length === 0 ? (
            <p className="v3-hint">Tout est payé.</p>
          ) : (
            <div className="st-people">
              {s.dues.map((d) => (
                <div key={d.order_id} className="st-person">
                  <Avatar name={d.name} size={30} />
                  <span className="v3-grow">
                    <PeekLinks customerName={d.name} orderId={d.order_id} orderNumber={d.number} />
                    <small>{(STATUS_LABELS[d.status as OrderStatus] ?? d.status).toLowerCase()}</small>
                  </span>
                  <b>{fcfa(d.balance_fcfa)}</b>
                </div>
              ))}
            </div>
          )}
        </Card>
      </div>
    </>
  )
}

function isoWeek(day: string) {
  const d = new Date(`${day}T12:00:00`)
  const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
  const n = t.getUTCDay() || 7
  t.setUTCDate(t.getUTCDate() + 4 - n)
  const y = new Date(Date.UTC(t.getUTCFullYear(), 0, 1))
  return Math.ceil(((t.getTime() - y.getTime()) / 86_400_000 + 1) / 7)
}

// ------------------------------------------------------------------------------------------------ Rapport
function ReportTab({
  s,
  periodName,
  author,
  profit,
}: {
  s: Stats
  periodName: string
  author: string | null
  profit: Profit | null
}) {
  const rules = useReportRules()
  const r = useMemo(() => buildReport(s, periodName, rules, profit), [s, periodName, rules, profit])
  const c = s.current
  const p = s.previous
  const tiles: [string, string, Trend][] = s.can_finance
    ? [
        ['Encaissé', fcfa(c.cashed_fcfa), trend(c.cashed_fcfa, p.cashed_fcfa)],
        ['Commandé', fcfa(c.ordered_fcfa), trend(c.ordered_fcfa, p.ordered_fcfa)],
        ['Commandes', fmt(c.orders), trend(c.orders, p.orders, 'diff')],
        ['Clients actifs', fmt(c.active_customers), trend(c.active_customers, p.active_customers, 'diff')],
        ['Panier moyen', fcfa(basket(c)), trend(basket(c), basket(p))],
        ['Annulations', `${cancelRate(c)} %`, trend(cancelRate(c), cancelRate(p), 'pts', true)],
        [
          'Délai de remise',
          c.handover_days != null ? `${fmt(c.handover_days, 1)} j` : '—',
          trend(c.handover_days, p.handover_days, 'days', true),
        ],
        ['Note des avis', c.rating != null ? `${fmt(c.rating, 1)} / 5` : '—', trend(c.rating, p.rating, 'rating')],
      ]
    : [
        ['Commandes', fmt(c.orders), trend(c.orders, p.orders, 'diff')],
        ['Articles vendus', fmt(c.items_sold), trend(c.items_sold, p.items_sold, 'diff')],
        ['Clients actifs', fmt(c.active_customers), trend(c.active_customers, p.active_customers, 'diff')],
        ['Nouveaux clients', fmt(c.new_customers), trend(c.new_customers, p.new_customers, 'diff')],
        ['Taux de réachat', `${returningRate(c)} %`, trend(returningRate(c), returningRate(p), 'pts')],
        ['Annulations', `${cancelRate(c)} %`, trend(cancelRate(c), cancelRate(p), 'pts', true)],
        [
          'Délai de remise',
          c.handover_days != null ? `${fmt(c.handover_days, 1)} j` : '—',
          trend(c.handover_days, p.handover_days, 'days', true),
        ],
        ['Note des avis', c.rating != null ? `${fmt(c.rating, 1)} / 5` : '—', trend(c.rating, p.rating, 'rating')],
      ]
  tiles.push(...profitTiles(profit))
  return (
    <article className="st-report" aria-label="Rapport de la boutique">
      <header className="st-report__head">
        <img src={logoUrl} alt="BurkiBuy" className="st-report__logo" />
        <small>
          Édité le {new Date().toLocaleDateString('fr-FR')}
          {author && (
            <>
              <br />
              par {author}
            </>
          )}
        </small>
      </header>
      <small className="st-report__kicker">Rapport de la boutique · {rangeLabel(s.from, s.to)}</small>
      <h2 className="st-report__title">{r.headline}</h2>
      <p className="st-report__sum">{r.summary}</p>
      <div className="st-report__tiles">
        {tiles.map(([label, value, t]) => (
          <div key={label} className="st-report__tile">
            <small>{label}</small>
            <b>{value}</b>
            <TrendLine t={t} short />
          </div>
        ))}
      </div>
      <div className="st-report__boxes">
        <div className="st-report__box st-report__box--good">
          <h3>Points forts</h3>
          <ul>
            {(r.strengths.length ? r.strengths : ['Rien de marquant sur cette période.']).map((x) => (
              <li key={x}>{x}</li>
            ))}
          </ul>
        </div>
        <div className="st-report__box st-report__box--watch">
          <h3>À surveiller</h3>
          <ul>
            {(r.watch.length ? r.watch : ['Rien à signaler.']).map((x) => (
              <li key={x}>{x}</li>
            ))}
          </ul>
        </div>
      </div>
      <div className="st-report__bottom">
        <div>
          <h3>
            {s.can_finance ? 'Commandé et encaissé' : 'Commandes'} {GROUP_TITLE[s.group]}
          </h3>
          <LineChart s={s} height={190} width={400} />
        </div>
        <div>
          <h3>En bref</h3>
          {r.brief.length === 0 ? (
            <p className="v3-hint">Aucune vente sur la période.</p>
          ) : (
            r.brief.map(([k, v]) => <Kv key={k} k={k} v={v} />)
          )}
        </div>
      </div>
      <footer className="st-report__foot">
        <span>BurkiBuy · Rapport de la boutique</span>
        <span>Comparaison : {rangeLabel(s.prev_from, s.prev_to)}</span>
      </footer>
    </article>
  )
}

/** Seuils du rapport réglés dans Paramètres › Catalogue et clients (lot F2). */
function useReportRules(): ReportRules {
  const p = usePublicSettings()
  return useMemo(
    () => ({ growth: p.growthThreshold, cancel: p.cancelThreshold, relaunchDays: p.relaunchDays }),
    [p.growthThreshold, p.cancelThreshold, p.relaunchDays],
  )
}

// ------------------------------------------------------------------------------------------------ Fidélité (FI-2)
/** Statistiques › Fidélité (maquette FI2-W-Stats validée le 17/12/2026). */
function LoyaltyTab({ l }: { l: LoyaltyStats }) {
  const c = l.current
  const p = l.previous
  const n = (x: number) => x.toLocaleString('fr-FR')
  const days = l.daily ?? []
  const max = Math.max(1, ...days.flatMap((d) => [d.earned, d.used]))
  const origin = [
    ['Montant des commandes', c.from_amount],
    ['Commandes terminées', c.from_orders],
    ['Bonus', c.from_bonus],
    ['Premiers avis', c.from_reviews],
    ['Ajustements de l’équipe', c.from_adjust],
  ] as const
  const originTotal = Math.max(
    1,
    origin.reduce((s, [, v]) => s + v, 0),
  )
  return (
    <>
      {!l.enabled && (
        <p className="mm-banner mm-banner--info" role="status">
          Le programme de fidélité est en pause (Paramètres › Fidélité).
        </p>
      )}
      <div className="st-kpis">
        <Kpi icon="star" tone="violet" label="Points gagnés" value={n(c.earned)} t={trend(c.earned, p.earned)} />
        <Kpi icon="bag" tone="orange" label="Points utilisés" value={n(c.used)} t={trend(c.used, p.used)} />
        <Kpi
          icon="tag"
          tone="red"
          label="Réductions accordées"
          value={fcfa(c.discount_fcfa)}
          t={trend(c.discount_fcfa, p.discount_fcfa)}
        />
        <Kpi
          icon="list"
          tone="blue"
          label="Commandes avec des points"
          value={`${shareWithPoints(c)} %`}
          t={trend(shareWithPoints(c), shareWithPoints(p), 'pts')}
        />
        <Kpi
          icon="clock"
          tone="grey"
          label="Points expirés"
          value={n(c.expired)}
          t={trend(c.expired, p.expired, 'pct', true)}
        />
        <Kpi icon="wallet" tone="green" label="Solde en circulation" value={n(l.held)} t={null} />
        <Kpi icon="users" tone="blue" label="Clients avec des points" value={n(l.customers_with_points)} t={null} />
        <Kpi
          icon="clock"
          tone="amber"
          label={`Expirent sous ${l.notice_days} jours`}
          value={n(l.expiring_soon)}
          t={null}
        />
      </div>
      <p className="mm-muted st-note">
        {c.orders_with_points} commande{c.orders_with_points > 1 ? 's' : ''} sur {c.orders} avec des points ·{' '}
        {fcfa(l.held * l.point_value)} de réductions possibles · {l.customers_can_spend} client
        {l.customers_can_spend > 1 ? 's peuvent' : ' peut'} déjà utiliser ses points · clients prévenus avant
        l’expiration.
      </p>
      <div className="st-grid st-grid--chart">
        <Card>
          <CardTitle
            icon="chart"
            right={
              <span className="v3-legend">
                <span>
                  <i className="st-key st-key--a" /> Gagnés
                </span>
                <span>
                  <i className="st-key st-key--b" /> Utilisés
                </span>
              </span>
            }
          >
            Points gagnés et utilisés par jour
          </CardTitle>
          {days.length === 0 ? (
            <p className="mm-muted">Aucun mouvement sur la période.</p>
          ) : (
            <div className="fi-bars" role="img" aria-label="Points gagnés et utilisés par jour">
              {days.map((d, i) => (
                <span key={d.day} className="fi-bars__day" title={`${d.day} : ${d.earned} gagnés, ${d.used} utilisés`}>
                  <span className="fi-bars__pair">
                    <i style={{ height: `${(d.earned / max) * 100}%` }} />
                    <i className="ink" style={{ height: `${(d.used / max) * 100}%` }} />
                  </span>
                  {i % Math.ceil(days.length / 10) === 0 && (
                    <small>
                      {Number(d.day.slice(8, 10))}/{Number(d.day.slice(5, 7))}
                    </small>
                  )}
                </span>
              ))}
            </div>
          )}
        </Card>
        <Card>
          <CardTitle icon="spark">D’où viennent les points</CardTitle>
          {origin.map(([label, v]) => (
            <Bar
              key={label}
              label={label}
              value={
                <b>
                  {n(v)} <span className="mm-muted">{Math.round((v / originTotal) * 100)} %</span>
                </b>
              }
              share={(v / originTotal) * 100}
            />
          ))}
          {c.removed > 0 && <p className="mm-muted st-note">Retirés après un retour : {n(c.removed)} points.</p>}
        </Card>
      </div>
      <div className="st-grid st-grid--chart">
        <Card>
          <CardTitle icon="users">Clients qui utilisent leurs points</CardTitle>
          {l.customers.length === 0 ? (
            <p className="mm-muted">Aucun point utilisé sur la période.</p>
          ) : (
            <table className="fi-history">
              <thead>
                <tr>
                  <th>Client</th>
                  <th className="num">Utilisés</th>
                  <th className="num">Réduction</th>
                  <th className="num">Solde</th>
                </tr>
              </thead>
              <tbody>
                {l.customers.map((x) => (
                  <tr key={x.id}>
                    <td>
                      <span className="v3-cell-person">
                        <Avatar name={x.name} size={28} />
                        <b>
                          <CustomerPeek name={x.name} customerId={x.id} />
                        </b>
                      </span>
                    </td>
                    <td className="num">{n(x.used)}</td>
                    <td className="num">
                      <b>{fcfa(x.discount_fcfa)}</b>
                    </td>
                    <td className="num">{n(x.balance)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Card>
        <Card>
          <CardTitle icon="trophy">Effet sur les commandes</CardTitle>
          <Kv k="Panier moyen avec des points" v={fcfa(l.basket_with_points)} />
          <Kv k="Panier moyen sans points" v={fcfa(l.basket_without_points)} />
          <Kv
            k="Clients revenus après avoir gagné des points"
            v={l.returning.earners ? `${Math.round((l.returning.returned / l.returning.earners) * 100)} %` : '—'}
          />
          <Kv
            k="Délai moyen entre deux commandes"
            v={l.days_between_orders == null ? '—' : `${Math.round(l.days_between_orders)} jours`}
          />
          <p className="mm-muted st-note">Comparaisons simples sur la période, sans interprétation.</p>
        </Card>
      </div>
    </>
  )
}

// ------------------------------------------------------------------------------------------------ Gain de BurkiBuy
/**
 * Statistiques › Gain de BurkiBuy (maquette C4-W-Gain validée le 29/12/2026, après P2B-W-Benefice D101) : stats.finance.
 * Gain = commission sur les ventes des vendeurs + marge de la boutique BurkiBuy − dépenses ; frais de livraison non
 * comptés. Les tableaux de marge ne portent que sur les articles de la boutique BurkiBuy.
 */
function unknownText(c: Profit['current']): string {
  const n = c.unknown_products.length
  const names = c.unknown_products.map((x) => x.name).join(', ')
  return `${n} article${n > 1 ? 's' : ''} de la boutique BurkiBuy ${n > 1 ? 'n’ont' : 'n’a'} pas de prix d’achat : leur marge n’est pas comptée (${fcfa(c.unknown_sales_fcfa)} de ventes : ${names}).`
}

function ProfitTab({ pr }: { pr: Profit }) {
  const { permissions } = useSession()
  const c = pr.current
  const p = pr.previous
  const md = marginDelta(pr)
  const catMax = Math.max(1, ...c.by_category.map((x) => x.margin_fcfa))
  const expTotal = Math.max(1, c.expenses_fcfa)
  const rate = c.seller_sales_fcfa > 0 ? (c.commission_fcfa * 100) / c.seller_sales_fcfa : null
  const t = p.profit_fcfa > 0 ? trend(c.profit_fcfa, p.profit_fcfa) : null
  const expenseNames = c.expenses_by_category.slice(0, 3).map((x) => x.name.toLowerCase())
  const lines: { icon: IconName; tone: string; label: string; sub: string; value: number; minus?: boolean }[] = [
    {
      icon: 'wallet',
      tone: 'ok',
      label: 'Commission sur les ventes des vendeurs',
      sub: `${fcfa(c.seller_sales_fcfa)} de ventes${rate != null ? `, taux moyen ${rate1(rate)}` : ''}`,
      value: c.commission_fcfa,
    },
    {
      icon: 'shop',
      tone: 'ok',
      label: 'Marge de la boutique BurkiBuy',
      sub: `${fcfa(c.known_sales_fcfa)} de ventes − ${fcfa(c.cost_fcfa)} de prix d’achat`,
      value: c.gross_margin_fcfa,
    },
    {
      icon: 'receipt',
      tone: 'bad',
      label: 'Dépenses',
      sub:
        c.expenses_count === 0
          ? 'Aucune dépense sur la période'
          : `${expenseNames.join(', ')}${c.expenses_by_category.length > 3 ? '…' : ''} (${c.expenses_count})`,
      value: c.expenses_fcfa,
      minus: true,
    },
  ]
  return (
    <>
      <Card>
        <CardTitle icon="chart">Gain de BurkiBuy</CardTitle>
        <ul className="gn-calc">
          {lines.map((x) => (
            <li key={x.label}>
              <span className={`pm-ib pm-ib--${x.tone} mk-ib`}>
                <Icon name={x.icon} size={15} />
              </span>
              <span className="v3-grow">
                <b>{x.label}</b>
                <small>{x.sub}</small>
              </span>
              <b className={x.minus ? 'gn-neg' : 'gn-pos'}>
                {x.minus || x.value < 0 ? `− ${fcfa(Math.abs(x.value))}` : `+ ${fcfa(x.value)}`}
              </b>
            </li>
          ))}
        </ul>
        <div className="gn-total">
          <b className="v3-grow">Gain de BurkiBuy</b>
          <b className="gn-total__v">{c.profit_fcfa < 0 ? `− ${fcfa(-c.profit_fcfa)}` : fcfa(c.profit_fcfa)}</b>
          {t && (
            <span className={`gn-total__t${t.good ? '' : ' gn-total__t--bad'}`}>
              {t.text} sur la période d’avant
            </span>
          )}
        </div>
        {(c.offered_fcfa ?? 0) > 0 && <p className="v3-hint">Livraisons offertes, payées au livreur par BurkiBuy : {fcfa(c.offered_fcfa!)}. Non déduites du gain.</p>}
        {c.unknown_pieces > 0 && (
          <p className="mm-banner mm-banner--warning pf-warn" role="status">
            <span>
              <Icon name="warn" size={15} /> {unknownText(c)}
            </span>
            {c.unknown_products[0] && <Link to={`/catalogue/produits/${c.unknown_products[0].id}`}>Voir l’article</Link>}
          </p>
        )}
        <p className="v3-hint">
          Les ventes des vendeurs ne sont pas un gain de BurkiBuy : seule sa commission compte. Frais de livraison non
          comptés. Comparaison : {rangeLabel(pr.prev_from, pr.prev_to)}.
        </p>
      </Card>
      <div className="st-grid pf-grid">
        <div className="pf-col">
          <Card>
            <CardTitle icon="trophy">Articles les plus rentables (boutique BurkiBuy)</CardTitle>
            {c.products.length === 0 ? (
              <p className="v3-hint">Aucune vente terminée sur la période.</p>
            ) : (
              <table className="st-table">
                <thead>
                  <tr>
                    <th>Article</th>
                    <th>Pièces</th>
                    <th>Ventes</th>
                    <th>Marge</th>
                    <th>%</th>
                  </tr>
                </thead>
                <tbody>
                  {c.products.slice(0, 10).map((x) => (
                    <tr key={x.id} className={x.unknown ? 'pf-unknown' : undefined}>
                      <td>
                        <span className="st-thumb">
                          <Icon name="bag" size={15} />
                        </span>
                        <b>
                          <QuickPeek kind="product" id={x.id} label={x.name} />
                        </b>
                      </td>
                      <td>{x.pieces}</td>
                      <td>{fcfa(x.sales_fcfa)}</td>
                      <td>{x.unknown ? '—' : <b className="pf-pos">{fcfa(x.margin_fcfa)}</b>}</td>
                      <td>
                        {x.unknown ? (
                          <span className="v3-pill v3-pill--warn">coût inconnu</span>
                        ) : (
                          `${fmt(x.margin_pct ?? 0, 0)} %`
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Card>
        </div>
        <div className="pf-col">
          <Card>
            <CardTitle icon="grid">Marge par catégorie</CardTitle>
            {c.by_category.length === 0 ? (
              <p className="v3-hint">Aucune vente à coût connu.</p>
            ) : (
              c.by_category.map((x) => (
                <Bar
                  key={x.name}
                  label={x.name}
                  share={pct(Math.max(0, x.margin_fcfa), catMax)}
                  value={
                    <span className="st-bar__val">
                      <b>{fcfa(x.margin_fcfa)}</b>
                      <small>{x.margin_pct != null ? `${fmt(x.margin_pct, 0)} %` : ''}</small>
                    </span>
                  }
                />
              ))
            )}
          </Card>
          <Card>
            <CardTitle
              icon="wallet"
              right={
                permissions.has('expenses.manage') ? (
                  <Link className="v3-link" to="/depenses">
                    Voir les dépenses
                  </Link>
                ) : undefined
              }
            >
              Dépenses par catégorie
            </CardTitle>
            {c.expenses_by_category.length === 0 ? (
              <p className="v3-hint">Aucune dépense sur la période.</p>
            ) : (
              c.expenses_by_category.map((x) => (
                <Bar
                  key={x.name}
                  dark
                  label={x.name}
                  share={pct(x.amount_fcfa, expTotal)}
                  value={
                    <span className="st-bar__val">
                      <b>{fcfa(x.amount_fcfa)}</b>
                      <small>{pct(x.amount_fcfa, expTotal)} %</small>
                    </span>
                  }
                />
              ))
            )}
          </Card>
          <Card>
            <CardTitle icon="doc">Dans le rapport de la boutique</CardTitle>
            <ul className="pf-rules">
              <li>
                <Icon name="check" size={15} /> Chiffres clés : « Marge brute » et « Gain de BurkiBuy »
              </li>
              <li>
                <Icon name="check" size={15} /> Point fort si la marge brute progresse d’au moins 1 point
                {md != null && md >= 1 ? ` (ici : +${fmt(md, 1)} points)` : ''}
              </li>
              <li>
                <Icon name="x" size={15} /> Point à surveiller si la marge baisse de plus de {pr.margin_drop_pts} points
                (Paramètres › Catalogue et clients)
              </li>
              <li>
                <Icon name="x" size={15} /> Point à surveiller si des ventes n’ont pas de prix d’achat
              </li>
            </ul>
          </Card>
        </div>
      </div>
    </>
  )
}
