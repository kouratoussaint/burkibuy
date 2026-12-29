import { LoadError } from '../../ui/LoadError'
import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { money } from '../../ui/format'
import { Card, Chip, Pill } from '../../ui/ui'
import { periodRange, rangeLabel } from '../stats/statsApi'
import { fetchShopFigures, type ShopFigure } from './payoutsApi'
import { DebtState } from './PayoutsPage'

const PERIODS = { calendar: 'Ce mois', lastmonth: 'Mois dernier', year: 'Cette année' } as const
type PeriodKey = keyof typeof PERIODS | 'custom'

const stateLabel = (s: ShopFigure) =>
  s.blocked ? 'Bloquée' : s.status === 'suspended' ? 'Suspendue' : s.status === 'closed' ? 'Fermée' : s.warned ? 'Bientôt bloquée' : 'Ouverte'

function State({ s }: { s: ShopFigure }) {
  if (!s.blocked && s.status === 'suspended') return <Pill tone="bad">Suspendue</Pill>
  if (s.status === 'closed') return <Pill tone="mute">Fermée</Pill>
  return <DebtState blocked={s.blocked} warned={s.warned} />
}

const plural = (n: number, one: string, many: string) => `${n} ${n > 1 ? many : one}`

/** Chiffres par boutique (maquette V3-W-ChiffresParBoutique) : ventes de la période, soldes d'aujourd'hui. */
export function ShopFiguresPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('shops.payouts') || permissions.has('stats.finance')
  const [period, setPeriod] = useState<PeriodKey>('calendar')
  const [custom, setCustom] = useState<[string, string]>(() => periodRange('calendar'))
  const [from, to] = period === 'custom' ? custom : periodRange(period)
  const valid = from !== '' && to !== '' && from <= to
  const q = useQuery({
    queryKey: ['shop-figures', from, to],
    queryFn: () => fetchShopFigures(from, to),
    enabled: allowed && valid,
    placeholderData: keepPreviousData,
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande le droit « Envoyer les retraits des vendeurs ».
      </p>
    )
  }
  const d = q.data
  const spec = () => ({
    title: 'Chiffres par boutique',
    subtitle: `Ventes : ${rangeLabel(from, to)}. Soldes au moment de l’export.`,
    filename: exportName('chiffres-par-boutique'),
    columns: [
      { header: 'Vendeur', value: (r: ShopFigure) => r.name, width: 28 },
      { header: 'Ville', value: (r: ShopFigure) => (r.is_platform ? '' : r.city), width: 20 },
      { header: 'Ventes', value: (r: ShopFigure) => r.sales_fcfa, money: true },
      { header: 'Commission', value: (r: ShopFigure) => r.commission_fcfa, money: true },
      { header: 'Disponible', value: (r: ShopFigure) => r.available_fcfa, money: true },
      { header: 'En attente', value: (r: ShopFigure) => r.pending_fcfa, money: true },
      { header: 'Doit à BurkiBuy', value: (r: ShopFigure) => r.debt_fcfa, money: true },
      { header: 'État', value: stateLabel },
    ],
    rows: d?.items ?? [],
    totals: true,
  })
  return (
    <div className="v3-page">
      <div className="v3-toolbar">
        {(Object.keys(PERIODS) as (keyof typeof PERIODS)[]).map((k) => (
          <Chip key={k} active={period === k} onClick={() => setPeriod(k)}>
            {PERIODS[k]}
          </Chip>
        ))}
        <Chip active={period === 'custom'} onClick={() => setPeriod('custom')}>
          Dates…
        </Chip>
        {period === 'custom' && (
          <>
            <input type="date" className="mm-input po-date" aria-label="Du" value={from} max={to} onChange={(e) => setCustom([e.target.value, to])} />
            <input type="date" className="mm-input po-date" aria-label="Au" value={to} min={from} onChange={(e) => setCustom([from, e.target.value])} />
          </>
        )}
        <span className="v3-grow" />
        {d && <ExportMenu load={spec} />}
      </div>
      {!valid && (
        <p className="mm-banner mm-banner--info" role="status">
          Choisissez une date de début et une date de fin.
        </p>
      )}
      {q.error && <LoadError error={q.error} retry={() => void q.refetch()} what="les chiffres par boutique" />}
      {q.isPending && valid && <p>Chargement…</p>}
      {d && (
        <>
          <div className="v3-kpis">
            <Kpi on label="Commission gagnée" value={d.commission_fcfa} sub={`Sur ${money(d.seller_sales_fcfa)} de ventes des vendeurs`} />
            <Kpi
              label="Retraits à envoyer"
              value={d.available_fcfa + d.requested_fcfa}
              sub={d.requested ? `Dont ${plural(d.requested, 'demande', 'demandes')} : ${money(d.requested_fcfa)}` : 'Aucune demande en cours'}
            />
            <Kpi label="En attente" value={d.pending_fcfa} sub="Délai de retour en cours" />
            <Kpi label="Dû par les vendeurs" value={d.debt_fcfa} sub={plural(d.debtors, 'boutique', 'boutiques')} />
          </div>
          <Card className="sh-list">
            <table className="mm-table po-figures">
              <thead>
                <tr>
                  <th>Vendeur</th>
                  <th className="sh-num">Ventes</th>
                  <th className="sh-num">Commission</th>
                  <th className="sh-num">Disponible</th>
                  <th className="sh-num">En attente</th>
                  <th className="sh-num">Doit à BurkiBuy</th>
                  <th>État</th>
                </tr>
              </thead>
              <tbody>
                {d.items.map((s) => (
                  <tr key={s.id}>
                    <th scope="row">
                      {s.name}
                      <small className="mm-muted mm-block">{s.is_platform ? 'Boutique de la plateforme' : s.city}</small>
                    </th>
                    <td className="sh-num">{money(s.sales_fcfa)}</td>
                    {s.is_platform ? (
                      <td colSpan={4} />
                    ) : (
                      <>
                        <td className="sh-num">{money(s.commission_fcfa)}</td>
                        <td className="sh-num">{money(s.available_fcfa)}</td>
                        <td className="sh-num">{money(s.pending_fcfa)}</td>
                        <td className={`sh-num${s.blocked ? ' po-bad' : s.warned ? ' po-warn' : ''}`}>{money(s.debt_fcfa)}</td>
                      </>
                    )}
                    <td>
                      <State s={s} />
                    </td>
                  </tr>
                ))}
              </tbody>
              <tfoot>
                <tr>
                  <th scope="row">Total</th>
                  <td className="sh-num">{money(d.sales_fcfa)}</td>
                  <td className="sh-num">{money(d.commission_fcfa)}</td>
                  <td className="sh-num">{money(d.available_fcfa)}</td>
                  <td className="sh-num">{money(d.pending_fcfa)}</td>
                  <td className="sh-num">{money(d.debt_fcfa)}</td>
                  <td />
                </tr>
              </tfoot>
            </table>
          </Card>
          <p className="mm-muted">Ventes et commission : période choisie. Disponible, en attente et sommes dues : aujourd’hui.</p>
        </>
      )}
    </div>
  )
}

function Kpi({ label, value, sub, on = false }: { label: string; value: number; sub: string; on?: boolean }) {
  return (
    <section className={`po-kpi${on ? ' po-kpi--on' : ''}`}>
      <span>{label}</span>
      <b>{money(value)}</b>
      <small>{sub}</small>
    </section>
  )
}
