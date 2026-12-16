import { useMutation, useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { fcfa, type OrderStatus, STATUS_LABELS } from '../orders/ordersApi'
import { DEFINITIONS, dm, getDashboard, getOrdersReport, iso, reportToCsv, type Dashboard } from './dashboardApi'
import { TodoPanel } from '../v2/TodoPanel'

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

const HANDLE = [
  ['to_confirm', 'À confirmer', 'received'],
  ['to_prepare', 'À préparer', 'approved'],
  ['ready_for_pickup', 'Prêtes au retrait', 'ready_for_pickup'],
  ['out_for_delivery', 'En livraison', 'out_for_delivery'],
  ['delivery_failed', 'Livraisons échouées', 'delivery_failed'],
] as const

/** Tableau de bord (lot 8.5). */
export function DashboardPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('stats.read') || permissions.has('orders.read')
  const [period, setPeriod] = useState<Period>('week')
  const [custom, setCustom] = useState<[string, string]>(() => range('week'))
  const [from, to] = period === 'custom' ? custom : range(period)
  const data = useQuery({ queryKey: ['dashboard', from, to], queryFn: () => getDashboard(from, to), enabled: allowed })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Tableaux de bord » ou « Commandes ».
      </p>
    )
  }
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Tableau de bord</h1>
      </header>
      <TodoPanel />
      <div className="mm-row" role="group" aria-label="Période">
        {Object.entries(PERIODS).map(([k, l]) => (
          <button
            key={k}
            type="button"
            className={k === period ? 'mm-button' : 'mm-button mm-button--ghost'}
            aria-pressed={k === period}
            onClick={() => setPeriod(k as Period)}
          >
            {l}
          </button>
        ))}
        {period === 'custom' && (
          <>
            <label className="mm-field">
              <span>Du</span>
              <input
                className="mm-input"
                type="date"
                value={custom[0]}
                max={custom[1]}
                onChange={(e) => setCustom([e.target.value, custom[1]])}
              />
            </label>
            <label className="mm-field">
              <span>Au</span>
              <input
                className="mm-input"
                type="date"
                value={custom[1]}
                min={custom[0]}
                onChange={(e) => setCustom([custom[0], e.target.value])}
              />
            </label>
          </>
        )}
      </div>
      {data.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {data.error.message}
        </p>
      )}
      {data.data?.can_finance && <ExportButton from={from} to={to} />}
      {data.isPending && <p>Chargement…</p>}
      {data.data && <Body d={data.data} />}
    </section>
  )
}

function Body({ d }: { d: Dashboard }) {
  const f = d.finance
  return (
    <>
      <div className="mm-tile mm-stack">
        <h2>À traiter maintenant</h2>
        <div className="mm-kpis">
          {HANDLE.map(([key, label, status]) => (
            <Link key={key} className="mm-kpi" to={`/commandes?statut=${status}`} data-active={d.to_handle[key] > 0}>
              <strong>{d.to_handle[key]}</strong>
              <span>{label}</span>
            </Link>
          ))}
        </div>
      </div>
      <div className="mm-grid-2">
        <div className="mm-tile mm-stack">
          <h2>Sur la période</h2>
          <p className="mm-muted">{d.from === d.to ? `le ${dm(d.from)}` : `du ${dm(d.from)} au ${dm(d.to)}`}</p>
          <dl className="mm-stats">
            <dt>Commandes passées</dt>
            <dd>{d.orders.placed}</dd>
            <dt>dont annulées</dt>
            <dd>{d.orders.cancelled}</dd>
            <dt>dont remises</dt>
            <dd>{d.orders.handed_over}</dd>
            {f && (
              <>
                <dt>Montant commandé</dt>
                <dd>
                  <strong>{fcfa(f.ordered_fcfa)}</strong>
                </dd>
                <dt>Montant encaissé</dt>
                <dd>
                  <strong>{fcfa(f.cashed_fcfa)}</strong>
                </dd>
                <dt>Panier moyen</dt>
                <dd>{fcfa(f.average_basket_fcfa)}</dd>
              </>
            )}
            <dt>Nouveaux clients</dt>
            <dd>{d.customers.new}</dd>
            <dt>Clients acheteurs</dt>
            <dd>{d.customers.buyers}</dd>
          </dl>
        </div>
        {f && (
          <div className="mm-tile mm-stack">
            <h2>À encaisser aujourd’hui</h2>
            <dl className="mm-stats">
              <dt>Reste à encaisser</dt>
              <dd>
                <strong>{fcfa(f.outstanding_fcfa)}</strong>
              </dd>
              <dt>dont remis non soldé</dt>
              <dd>{fcfa(f.handed_over_unpaid_fcfa)}</dd>
            </dl>
          </div>
        )}
      </div>
      {d.days.length > 1 && <DayBars d={d} />}
      <div className="mm-grid-2">
        <div className="mm-tile mm-stack">
          <h2>Meilleures ventes</h2>
          {d.top_products.length === 0 ? (
            <p className="mm-muted">Aucune vente sur la période.</p>
          ) : (
            <ol>
              {d.top_products.map((t) => (
                <li key={t.product_id}>
                  {t.name} — {t.quantity} vendu{t.quantity > 1 ? 's' : ''}
                  {t.amount_fcfa !== undefined && ` · ${fcfa(t.amount_fcfa)}`}
                </li>
              ))}
            </ol>
          )}
        </div>
        {d.stock_alerts && (
          <div className="mm-tile mm-stack">
            <h2>Stock en alerte ({d.stock_alerts.count})</h2>
            {d.stock_alerts.items.length === 0 ? (
              <p className="mm-muted">Aucune variante sous son seuil.</p>
            ) : (
              <ul>
                {d.stock_alerts.items.map((a) => (
                  <li key={a.sku}>
                    {[a.product_name, a.size, a.color_name].filter(Boolean).join(' · ')} ({a.sku}) —{' '}
                    {a.available < 0 ? (
                      <strong className="mm-text-error">manque {-a.available}</strong>
                    ) : a.available === 0 ? (
                      <strong className="mm-text-error">rupture</strong>
                    ) : (
                      `${a.available} (seuil ${a.threshold})`
                    )}
                  </li>
                ))}
              </ul>
            )}
            {d.stock_alerts.count > 0 && <Link to="/catalogue">Voir le stock</Link>}
          </div>
        )}
      </div>
      <details className="mm-tile">
        <summary>Définitions des indicateurs</summary>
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

/** Commandes par jour : une série, une teinte, valeur au survol, détail en tableau. */
function DayBars({ d }: { d: Dashboard }) {
  const max = Math.max(0, ...d.days.map((x) => x.orders))
  const best = d.days.find((x) => x.orders === max && max > 0)
  const label = (x: Dashboard['days'][number]) =>
    [
      `${dm(x.day)} : ${x.orders} commande${x.orders > 1 ? 's' : ''}`,
      x.ordered_fcfa !== undefined && `${fcfa(x.ordered_fcfa)} commandés`,
      x.cashed_fcfa !== undefined && `${fcfa(x.cashed_fcfa)} encaissés`,
    ]
      .filter(Boolean)
      .join(' · ')
  return (
    <div className="mm-tile mm-stack">
      <h2>Commandes par jour</h2>
      {best && (
        <p className="mm-muted">
          Maximum : {max} le {dm(best.day)}
        </p>
      )}
      <div className="mm-bars" role="img" aria-label="Commandes par jour">
        {d.days.map((x) => (
          <div key={x.day} className="mm-bars__slot" title={label(x)}>
            {x.orders > 0 && <div className="mm-bars__bar" style={{ height: `${4 + (91 * x.orders) / max}%` }} />}
          </div>
        ))}
      </div>
      <div className="mm-row mm-muted" style={{ justifyContent: 'space-between' }}>
        <span>{dm(d.days[0]!.day)}</span>
        <span>{dm(d.days[d.days.length - 1]!.day)}</span>
      </div>
      <details>
        <summary>Détail par jour</summary>
        <table className="mm-table">
          <thead>
            <tr>
              <th>Jour</th>
              <th>Commandes</th>
              {d.finance && <th>Commandé</th>}
              {d.finance && <th>Encaissé</th>}
            </tr>
          </thead>
          <tbody>
            {d.days.map((x) => (
              <tr key={x.day}>
                <td>{dm(x.day)}</td>
                <td>{x.orders}</td>
                {d.finance && <td>{fcfa(x.ordered_fcfa ?? 0)}</td>}
                {d.finance && <td>{fcfa(x.cashed_fcfa ?? 0)}</td>}
              </tr>
            ))}
          </tbody>
        </table>
      </details>
    </div>
  )
}

/** Export CSV du rapport « commandé / encaissé » de la période (lot 8.6). */
function ExportButton({ from, to }: { from: string; to: string }) {
  const exportCsv = useMutation({
    mutationFn: async () => {
      const rows = await getOrdersReport(from, to)
      const csv = reportToCsv(rows, (s) => STATUS_LABELS[s as OrderStatus] ?? s)
      const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }))
      const a = document.createElement('a')
      a.href = url
      a.download = `monmood-commandes-${from}-au-${to}.csv`
      a.click()
      URL.revokeObjectURL(url)
      return rows.length
    },
  })
  return (
    <div className="mm-row">
      <button
        type="button"
        className="mm-button mm-button--ghost"
        disabled={exportCsv.isPending}
        onClick={() => exportCsv.mutate()}
      >
        Exporter les commandes (CSV)
      </button>
      {exportCsv.data !== undefined && (
        <span className="mm-muted" role="status">
          {exportCsv.data} commande{exportCsv.data > 1 ? 's' : ''} exportée{exportCsv.data > 1 ? 's' : ''}.
        </span>
      )}
      {exportCsv.error && (
        <span className="mm-banner mm-banner--error" role="alert">
          {exportCsv.error.message}
        </span>
      )}
    </div>
  )
}
