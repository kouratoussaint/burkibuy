import type { ReactNode } from 'react'
import { Link } from 'react-router'
import { Icon, type IconName } from '../../ui/Icon'
import { Card, CardTitle, Pill } from '../../ui/ui'
import { duration, rate1, share, watchLine, type MarketStats, type WatchReason } from './marketApi'
import { fcfa } from './statsApi'

type Tone = 'ok' | 'wait' | 'info' | 'bad' | 'mute'

/** Une case chiffrée : icône teintée selon les repères (vert argent, ambre attente, bleu information, rouge problème). */
function Tile({
  icon,
  tone,
  label,
  value,
  sub,
  hero = false,
}: {
  icon: IconName
  tone: Tone
  label: string
  value: ReactNode
  sub?: ReactNode
  hero?: boolean
}) {
  return (
    <div className={`mk-tile${hero ? ' mk-tile--hero' : ''}`}>
      <span className="mk-tile__head">
        <span className={`pm-ib pm-ib--${hero ? 'ok' : tone} mk-ib`}>
          <Icon name={icon} size={15} />
        </span>
        {label}
      </span>
      <b className="mk-tile__value">{value}</b>
      {sub && <span className="mk-tile__sub">{sub}</span>}
    </div>
  )
}

function Rate({ label, value, of, tone, sub }: { label: string; value: string; of: number; tone: Tone; sub: string }) {
  return (
    <div className="mk-rate">
      <span className="mk-rate__row">
        <b>{label}</b>
        <b className={`mk-rate__v mk-rate__v--${tone}`}>{value}</b>
      </span>
      <span className="mk-rate__track">
        <span className={`mk-rate__fill mk-rate__fill--${tone}`} style={{ width: `${Math.max(0, Math.min(100, of))}%` }} />
      </span>
      <small>{sub}</small>
    </div>
  )
}

const REASONS: Record<WatchReason, { label: string; icon: IconName; tone: 'bad' | 'warn' }> = {
  cancelled: { label: 'Annulations', icon: 'x', tone: 'bad' },
  late: { label: 'Retards', icon: 'clock', tone: 'warn' },
  reports: { label: 'Signalements', icon: 'flag', tone: 'bad' },
}

const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n > 1 ? many : one}`
const pctText = (v: number | null) => (v == null ? '—' : `${v} %`)

/** Statistiques › Place de marché (lot C4, maquette C4-W-PlaceDeMarche validée le 29/12/2026). */
export function MarketTab({ m }: { m: MarketStats }) {
  const s = m.sales
  const q = m.quality
  const cancelled = share(q.cancelled_by_sellers, q.released)
  const receipts = share(q.receipts_confirmed, q.handed)
  const proofs = share(q.proofs_within_hour, q.proofs)
  const payouts = share(q.payouts_on_time, q.payouts)
  const placed = m.payment.pay_first + m.payment.on_delivery
  const first = share(m.payment.pay_first, placed)
  return (
    <div className="mk-page">
      <Card>
        <CardTitle icon="bag">Ventes de la place de marché</CardTitle>
        <div className="mk-tiles">
          <Tile
            hero
            icon="bag"
            tone="ok"
            label="Ventes de toutes les boutiques"
            value={fcfa(s.total_fcfa)}
            sub={`${plural(s.orders, 'commande livrée et payée', 'commandes livrées et payées')}`}
          />
          {s.commission_fcfa !== undefined && (
            <Tile
              icon="wallet"
              tone="ok"
              label="Commission gagnée"
              value={fcfa(s.commission_fcfa)}
              sub={`Sur ${fcfa(s.seller_sales_fcfa)} de ventes des vendeurs`}
            />
          )}
          {s.commission_fcfa !== undefined && (
            <Tile
              icon="chart"
              tone="info"
              label="Taux moyen de commission"
              value={s.rate_pct == null ? '—' : rate1(s.rate_pct)}
              sub="Commission ÷ ventes des vendeurs"
            />
          )}
          <Tile
            icon="shop"
            tone="mute"
            label="Boutique BurkiBuy"
            value={fcfa(s.platform_sales_fcfa)}
            sub={s.platform_share_pct == null ? 'Aucune vente sur la période' : `${s.platform_share_pct} % des ventes`}
          />
        </div>
      </Card>

      {m.money && (
        <Card>
          <CardTitle icon="wallet">Argent</CardTitle>
          <div className="mk-tiles">
            <Tile
              icon="wallet"
              tone="ok"
              label="Encaissé par BurkiBuy"
              value={fcfa(m.money.cashed_platform_fcfa)}
              sub="Mobile money vérifié et espèces de l’équipe"
            />
            <Tile
              icon="cash"
              tone="ok"
              label="Encaissé par les vendeurs"
              value={fcfa(m.money.cashed_sellers_fcfa)}
              sub="Espèces à la livraison"
            />
            <Tile
              icon="send"
              tone="wait"
              label="Pour les vendeurs"
              value={fcfa(m.money.for_sellers_fcfa)}
              sub="Disponible et retraits demandés, aujourd’hui"
            />
            <Tile
              icon="lock"
              tone="bad"
              label="Dû par les vendeurs"
              value={fcfa(m.money.debt_fcfa)}
              sub={m.money.debtors > 0 ? plural(m.money.debtors, 'boutique') : 'Aucune boutique'}
            />
          </div>
        </Card>
      )}

      <Card>
        <CardTitle icon="shop">Boutiques</CardTitle>
        <div className="mk-tiles mk-tiles--3">
          <Tile icon="shop" tone="ok" label="Actives" value={m.shops.active} sub="Au moins une vente sur la période" />
          <Tile icon="plus" tone="info" label="Nouvelles" value={m.shops.new} sub="Ouvertes sur la période" />
          <Tile icon="lock" tone="bad" label="Suspendues" value={m.shops.suspended} sub="Aujourd’hui" />
        </div>
        <div className="mk-two">
          <div>
            <h3 className="mk-sub">
              <Icon name="trophy" size={16} /> Les 5 meilleures (ventes)
            </h3>
            {m.shops.top.length === 0 ? (
              <p className="v3-hint">Aucune vente de vendeur sur la période.</p>
            ) : (
              <ul className="mk-list">
                {m.shops.top.map((x) => (
                  <li key={x.id}>
                    <span className="v3-grow">
                      <Link className="mk-name" to={`/vendeurs?q=${encodeURIComponent(x.name)}`}>
                        {x.name}
                      </Link>
                      <small>
                        {[x.city, plural(x.orders, 'commande')].filter(Boolean).join(' · ')}
                      </small>
                    </span>
                    {x.sales_fcfa !== undefined && <b>{fcfa(x.sales_fcfa)}</b>}
                  </li>
                ))}
              </ul>
            )}
          </div>
          <div>
            <h3 className="mk-sub mk-sub--bad">
              <Icon name="warn" size={16} /> À surveiller
            </h3>
            {m.shops.watch.length === 0 ? (
              <p className="v3-hint">Aucune boutique à surveiller sur la période.</p>
            ) : (
              <ul className="mk-list">
                {m.shops.watch.map((x) => {
                  const w = watchLine(x)
                  const r = REASONS[w.main]
                  return (
                    <li key={x.id}>
                      <span className="v3-grow">
                        <Link className="mk-name" to={`/vendeurs?q=${encodeURIComponent(x.name)}`}>
                          {x.name}
                        </Link>
                        <small>{w.text}</small>
                      </span>
                      <Pill tone={r.tone} icon={r.icon}>
                        {r.label}
                      </Pill>
                    </li>
                  )
                })}
              </ul>
            )}
            <p className="v3-hint">
              Annulations par le vendeur ou faute de réponse, commandes passées en retard, signalements ouverts. 5 au
              plus.
            </p>
          </div>
        </div>
      </Card>

      <Card>
        <CardTitle icon="check">Qualité du service</CardTitle>
        <div className="mk-rates">
          <Rate
            label="Délai moyen de confirmation"
            value={q.confirm_minutes == null ? '—' : duration(q.confirm_minutes)}
            of={q.confirm_minutes == null ? 0 : Math.min(100, (q.confirm_minutes / 240) * 100)}
            tone="info"
            sub={
              q.confirmed_orders > 0
                ? `Entre la commande transmise au vendeur et sa réponse (${plural(q.confirmed_orders, 'commande')})`
                : 'Aucune commande confirmée sur la période'
            }
          />
          <Rate
            label="Annulées par les vendeurs"
            value={pctText(cancelled)}
            of={cancelled ?? 0}
            tone="bad"
            sub={`${q.cancelled_by_sellers} commande${q.cancelled_by_sellers > 1 ? 's' : ''} sur ${q.released}, faute de réponse comprise`}
          />
          <Rate
            label="Réceptions confirmées par les clients"
            value={pctText(receipts)}
            of={receipts ?? 0}
            tone="ok"
            sub={`« J’ai bien reçu » sur ${plural(q.handed, 'commande remise', 'commandes remises')}`}
          />
          <Rate
            label="Captures validées en moins d’une heure"
            value={pctText(proofs)}
            of={proofs ?? 0}
            tone="ok"
            sub={plural(q.proofs, 'capture vérifiée', 'captures vérifiées')}
          />
          <Rate
            label="Retraits envoyés dans le délai"
            value={pctText(payouts)}
            of={payouts ?? 0}
            tone="ok"
            sub={
              q.payouts > 0
                ? `${q.payouts_on_time} retrait${q.payouts_on_time > 1 ? 's' : ''} sur ${q.payouts}, délai ${q.payout_hours} h`
                : `Aucun retrait envoyé sur la période (délai ${q.payout_hours} h)`
            }
          />
        </div>
      </Card>

      <Card>
        <CardTitle icon="cash">Paiement des commandes</CardTitle>
        {placed === 0 || first == null ? (
          <p className="v3-hint">Aucune commande passée sur la période.</p>
        ) : (
          <>
            <div className="mk-split" role="img" aria-label={`Payées à la commande ${first} %, à la livraison ${100 - first} %`}>
              {first > 0 && <span className="mk-split__a" style={{ width: `${first}%` }} />}
              {first < 100 && <span className="mk-split__b" style={{ width: `${100 - first}%` }} />}
            </div>
            <div className="mk-split__legend">
              <span>
                <i className="mk-split__a" />
                Payées à la commande {first} %
              </span>
              <span>
                <i className="mk-split__b" />À la livraison {100 - first} %
              </span>
            </div>
          </>
        )}
        <p className="v3-hint">
          Sur les commandes passées dans la période. Une commande chez plusieurs boutiques compte une fois par boutique.
        </p>
      </Card>
    </div>
  )
}
