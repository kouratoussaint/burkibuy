import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router'
import { money } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { Card, CardTitle, StatTile } from '../../ui/ui'
import { DEFINITIONS, getDashboard } from '../dashboard/dashboardApi'

/** Chiffres venus de l'accueil (lot 3) : argent des vendeurs, à payer à la livraison, stock bas, définitions. */
export function PeriodDetails({ from, to }: { from: string; to: string }) {
  const q = useQuery({ queryKey: ['dashboard', from, to], queryFn: () => getDashboard(from, to) })
  const d = q.data
  if (!d) return null
  const f = d.finance
  const low = d.stock_alerts
  return (
    <>
      {(f || low) && (
        <div className="v3-kpis">
          {f && (
            <>
              <StatTile icon="cash" tone="green" label="Encaissé par les vendeurs" value={money(f.cashed_sellers_fcfa)} sub="Espèces reçues à la livraison, sur la période." />
              <StatTile icon="truck" tone="blue" label="À payer à la livraison" value={money(f.cod_upcoming_fcfa)} sub="Aujourd’hui : commandes en cours, pas encore remises." />
            </>
          )}
          <StatTile icon="bag" tone="blue" label="Commandes" value={d.orders.placed} sub={`dont ${d.orders.cancelled} annulée${d.orders.cancelled > 1 ? 's' : ''}`} />
          {low && <StatTile icon="stock" tone="amber" label="Stock bas, boutique BurkiBuy" value={`${low.count} article${low.count > 1 ? 's' : ''}`} sub="Aujourd’hui : articles sous leur seuil." />}
        </div>
      )}
      {low && low.items.length > 0 && (
        <Card>
          <CardTitle
            icon="stock"
            right={
              <Link className="v3-link" to="/stock">
                Voir le stock
              </Link>
            }
          >
            Stock en alerte, boutique BurkiBuy
          </CardTitle>
          {low.items.map((a) => (
            <div key={a.product_name} className="v3-line">
              <span className="v3-grow">
                <b>{a.product_name}</b>
                <small>seuil {a.threshold}</small>
              </span>
              <span className={`v3-pill v3-pill--${a.available <= 0 ? 'bad' : 'warn'}`}>
                {a.available < 0 ? `manque ${-a.available}` : a.available === 0 ? 'rupture' : `${a.available} en stock`}
              </span>
            </div>
          ))}
        </Card>
      )}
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
