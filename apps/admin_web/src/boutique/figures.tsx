import { type ReactNode, useState } from 'react'
import { QuickPeek } from '../features/peek/QuickPeek'
import { Link } from 'react-router'
import { Failed, Loading } from '../site/parts'
import { money, plural } from '../site/format'
import { SiteIcon, type SiteIconName } from '../site/SiteIcon'
import { Box, Tabs, Thumb } from './parts'
import { barLabel, duration, type Period, PERIODS, type SellerStats, share, shortAmount, trend, useSellerStats } from './stats'

/** « Mes chiffres » : période, ventes et six chiffres (maquette V2-W-MaBoutique, validée le 30/12/2026). */
export function Figures({ title, children }: { title: string; children?: (s: SellerStats) => ReactNode }) {
  const [period, setPeriod] = useState<Period>('30j')
  const stats = useSellerStats(period)
  const s = stats.data
  return (
    <>
      <div className="b-figs__head">
        <h2>{title}</h2>
        <Tabs label="Période" value={period} tabs={PERIODS.map((p) => ({ ...p }))} onChange={setPeriod} />
      </div>
      {stats.isError ? (
        <Failed error={stats.error} retry={() => void stats.refetch()} />
      ) : !s ? (
        <Loading cards={2} />
      ) : (
        <>
          <div className="b-figs">
            <Sales s={s} />
            <div className="b-figs__tiles">
              <Tile icon="box" tone="move" label="Commandes" value={s.orders} note={`${plural(s.done, 'terminée')}, ${s.open} en cours`} />
              <Tile icon="wallet" tone="ok" label="Vous gagnez" value={money(s.earnings_fcfa)} note="Commission déduite" />
              <Tile icon="shirt" tone="ok" label="Articles vendus" value={s.pieces} note={`Panier moyen ${money(s.basket_fcfa)}`} />
              <Tile icon="star" tone="wait" label="Note" value={s.rating == null ? '—' : `${s.rating.toFixed(1).replace('.', ',')} / 5`} note={s.reviews ? `${s.reviews} avis` : 'Aucun avis'} />
              <Tile icon="users" tone="move" label="Clients" value={s.customers} note={s.returning_customers ? `dont ${s.returning_customers} déjà venu${s.returning_customers > 1 ? 's' : ''}` : 'Aucun déjà venu'} />
              <Tile icon="ret" tone="wait" label="Retours" value={s.returns} note={`${share(s.returns, s.orders)} % des commandes`} />
            </div>
          </div>
          {children?.(s)}
        </>
      )}
    </>
  )
}

function Sales({ s }: { s: SellerStats }) {
  const max = Math.max(0, ...s.series.map((x) => x.sales_fcfa))
  const t = trend(s)
  return (
    <section className="b-sales">
      <div className="b-sales__top">
        <span>Ventes</span>
        {t != null && (
          <span className={t < 0 ? 'b-pill b-pill--wait' : 'b-pill b-pill--ok'} title="Par rapport à la période d’avant">
            {t > 0 ? '+' : t < 0 ? '−' : ''}
            {Math.abs(t)} %
          </span>
        )}
      </div>
      <strong>{money(s.sales_fcfa)}</strong>
      <small>Articles seulement, livraison non comptée</small>
      {max > 0 && (
        <ol className="b-bars" aria-label="Ventes de la période">
          {s.series.map((x) => (
            <li key={x.from} title={money(x.sales_fcfa)}>
              <span>{x.sales_fcfa > 0 && shortAmount(x.sales_fcfa)}</span>
              <i style={{ height: x.sales_fcfa ? 6 + (70 * x.sales_fcfa) / max : 2 }} className={x.sales_fcfa ? undefined : 'is-none'} />
              <small>{barLabel(s.step, x.from, x.to)}</small>
            </li>
          ))}
        </ol>
      )}
    </section>
  )
}

function Tile({ icon, tone, label, value, note }: { icon: SiteIconName; tone: string; label: string; value: ReactNode; note: string }) {
  return (
    <div className="b-fig">
      <span>
        <i className={`b-fig__icon is-${tone}`}>
          <SiteIcon name={icon} size={17} />
        </i>
        {label}
      </span>
      <b>{value}</b>
      <small>{note}</small>
    </div>
  )
}

function Bar({ label, value, note, part, tone = 'ok' }: { label: ReactNode; value: string; note: string; part?: number; tone?: string }) {
  return (
    <div className={`b-prop is-${tone}`}>
      <span>
        <b>{label}</b>
        <strong>{value}</strong>
      </span>
      {part != null && (
        <i aria-hidden="true">
          <i style={{ width: `${Math.round(Math.min(1, Math.max(0, part)) * 100)}%` }} />
        </i>
      )}
      <small>{note}</small>
    </div>
  )
}

export function TopBox({ s }: { s: SellerStats }) {
  const best = s.top[0]?.sales_fcfa || 1
  return (
    <Box title="Meilleurs articles" icon="trophy">
      {s.top.length ? (
        s.top.map((t, i) => (
          <div key={t.id ?? i} className="b-best">
            <Thumb path={t.thumb} size={44} />
            <Bar label={<QuickPeek kind="product" id={t.id} side="shop" label={t.name} />} value={money(t.sales_fcfa)} note={plural(t.pieces, 'vendu')} part={t.sales_fcfa / best} tone="ink" />
          </div>
        ))
      ) : (
        <p className="s-muted">Aucune vente sur la période.</p>
      )}
    </Box>
  )
}
export function QualityBox({ s }: { s: SellerStats }) {
  const all = s.orders + s.cancelled
  return (
    <Box title="Qualité de service" icon="check">
      <Bar label="Délai de confirmation" value={s.confirm_minutes == null ? '—' : duration(s.confirm_minutes)} note={s.confirm_minutes == null ? 'Aucune commande confirmée' : 'Moyenne de vos réponses'} tone="move" />
      <Bar label="Commandes annulées" value={`${share(s.cancelled_by_shop, all)} %`} note="Par vous ou faute de réponse" part={all ? s.cancelled_by_shop / all : 0} tone={s.cancelled_by_shop ? 'bad' : 'ok'} />
      <Bar label="Retours" value={`${share(s.returns, s.orders)} %`} note={`${plural(s.returns, 'commande')} sur ${s.orders}`} part={s.orders ? s.returns / s.orders : 0} tone={s.returns ? 'wait' : 'ok'} />
      <Bar label="Réceptions confirmées" value={s.handed ? `${share(s.receipts, s.handed)} %` : '—'} note={s.handed ? `« J’ai bien reçu » : ${s.receipts} sur ${s.handed}` : 'Aucune commande remise'} part={s.handed ? s.receipts / s.handed : 0} />
    </Box>
  )
}
export function CitiesBox({ s }: { s: SellerStats }) {
  return (
    <Box title="Villes des clients" icon="pin">
      {s.cities.length ? (
        s.cities.map((c) => <Bar key={c.city} label={c.city} value={String(c.orders)} note={`${share(c.orders, s.orders)} % des commandes`} part={s.orders ? c.orders / s.orders : 0} />)
      ) : (
        <p className="s-muted">Aucune commande sur la période.</p>
      )}
    </Box>
  )
}
export function OrdersBox({ s }: { s: SellerStats }) {
  const rows: [string, number][] = [
    ['Terminées', s.done],
    ['En cours', s.open],
    ['Annulées', s.cancelled],
  ]
  return (
    <Box title="Commandes" icon="box">
      {rows.map(([label, n]) => (
        <div className="b-line" key={label}>
          <span>{label}</span>
          <b>{n}</b>
        </div>
      ))}
    </Box>
  )
}
export function WatchBox({ s }: { s: SellerStats }) {
  return (
    <Box title="Articles à surveiller" icon="clock">
      <Link to="/ma-boutique/articles?etat=low_stock" className="b-line b-line--link">
        <span>En rupture de stock</span>
        <b>{plural(s.out_of_stock, 'article')}</b>
      </Link>
      <Link to="/ma-boutique/articles?etat=low_stock" className="b-line b-line--link">
        <span>Stock bas</span>
        <b>{plural(s.low_stock, 'article')}</b>
      </Link>
      {s.unsold.length ? (
        <details className="b-unsold">
          <summary className="b-line b-line--link">
            <span>Sans vente sur la période</span>
            <b>{plural(s.unsold.length, 'article')}</b>
          </summary>
          <ul>
            {s.unsold.map((n, i) => (
              <li key={i}>{n}</li>
            ))}
          </ul>
        </details>
      ) : (
        <div className="b-line">
          <span>Sans vente sur la période</span>
          <b>0 article</b>
        </div>
      )}
    </Box>
  )
}
