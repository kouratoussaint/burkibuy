import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router'
import { Failed, Loading } from '../../site/parts'
import { dateTime, money, plural } from '../../site/format'
import { SiteIcon, type SiteIconName } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { getMoney, getProducts, KEY, type Money, type MyShop, useMarketInfo, useOrderCounts, useReturnsToAnswer } from '../api'
import { useShop } from '../BoutiqueLayout'
import { Figures } from '../figures'
import { currentPrice, rate, since } from '../logic'
import { Box, Line, Logo, Pill, Thumb, Two } from '../parts'
import { OrdersTable } from './OrdersPage'

export function OverviewPage() {
  const shop = useShop()
  usePageTitle('Ma boutique')
  const orders = useOrderCounts()
  const back = useReturnsToAnswer().data
  const products = useQuery({ queryKey: [KEY, 'products', 'recent'], queryFn: () => getProducts('all', '', 'recent', 0, 4) })
  const cash = useQuery({ queryKey: [KEY, 'money'], queryFn: getMoney })
  const n = products.data?.counts
  const o = orders.data?.counts
  const failed = orders.error ?? products.error ?? cash.error
  if (failed && !orders.data && !products.data) return <Failed error={failed} retry={() => void Promise.all([orders.refetch(), products.refetch(), cash.refetch()])} />
  const todo: ({ n: number; label: string; note: string; icon: SiteIconName; to: string; tone: string } | false)[] = [
    { n: o?.to_confirm ?? 0, label: 'À confirmer', note: orders.data?.oldest_at ? `La plus ancienne : ${since(orders.data.oldest_at)}` : 'Tout est confirmé', icon: 'bell', to: '/ma-boutique/commandes?etat=to_confirm', tone: 'wait' },
    { n: o?.to_prepare ?? 0, label: 'À préparer', note: 'Commandes confirmées', icon: 'box', to: '/ma-boutique/commandes?etat=to_prepare', tone: 'move' },
    { n: o?.to_deliver ?? 0, label: 'À livrer', note: 'Prêtes ou en route', icon: 'truck', to: '/ma-boutique/commandes?etat=to_deliver', tone: 'move' },
    { n: n?.low_stock ?? 0, label: 'Stock bas', note: 'Articles à réapprovisionner', icon: 'clock', to: '/ma-boutique/articles?etat=low_stock', tone: (n?.low_stock ?? 0) > 0 ? 'wait' : 'soft' },
    (n?.withdrawn ?? 0) > 0 && { n: n!.withdrawn, label: n!.withdrawn > 1 ? 'Articles retirés' : 'Article retiré', note: 'Voir le motif', icon: 'shield', to: '/ma-boutique/articles?etat=withdrawn', tone: 'bad' },
  ]
  return (
    <>
      <div className="b-hero">
        <Logo path={shop.logo_path} name={shop.name} size={64} />
        <div>
          <h1>{shop.name}</h1>
          <span>
            {shop.city}
            {n && `, ${plural(n.published, 'article')} en ligne`}
          </span>
        </div>
        <span className="b-hero__acts">
          <Link to={`/boutique/${shop.id}`} className="s-btn s-btn--soft">
            <SiteIcon name="eye" size={19} />
            <span>
              Voir<span className="s-only-wide"> comme un client</span>
            </span>
          </Link>
          <Link to="/ma-boutique/articles/nouveau" className="s-btn s-btn--yellow">
            <SiteIcon name="plus" size={19} />
            Ajouter un article
          </Link>
        </span>
      </div>
      {back && back.counts.to_answer > 0 && (
        <Link to="/ma-boutique/retours" className="s-notice s-notice--wait">
          <b>{plural(back.counts.to_answer, 'retour')} à traiter.</b> Répondez sous {back.seller_hours} h, sinon BurkiBuy décide à votre place.
        </Link>
      )}
      <Figures title="Mes chiffres">
        {() => (
          <Link to="/ma-boutique/statistiques" className="s-btn s-btn--line b-allstats">
            <SiteIcon name="chart" size={19} />
            Toutes mes statistiques
          </Link>
        )}
      </Figures>
      <h2 className="b-h2">À traiter</h2>
      <div className="b-todo">
        {todo.map(
          (t) =>
            t && (
              <Link key={t.label} to={t.to} className={`is-${t.tone}`}>
                <span>
                  <b>{t.n}</b>
                  <strong>{t.label}</strong>
                  <small>{t.note}</small>
                </span>
                <SiteIcon name={t.icon} size={28} />
              </Link>
            ),
        )}
      </div>
      <Two
        main={
          <>
            <Box title="Dernières commandes" icon="box" more={{ to: '/ma-boutique/commandes', label: 'Toutes' }}>
              {!orders.data ? (
                <Loading cards={2} />
              ) : orders.data.items.length ? (
                <OrdersTable items={orders.data.items} compact />
              ) : (
                <p className="s-muted">Vos commandes arrivent ici. Vous recevez aussi une notification.</p>
              )}
            </Box>
            <Box title="Mes articles" more={{ to: '/ma-boutique/articles', label: 'Tout voir' }}>
              {!products.data ? (
                <Loading cards={2} />
              ) : products.data.items.length ? (
                <ul className="b-rows">
                  {products.data.items.map((p) => {
                    const { price } = currentPrice(p)
                    return (
                      <li key={p.id}>
                        <Thumb path={p.thumb_path} />
                        <Link to={`/ma-boutique/articles/${p.id}`}>
                          <b>{p.name}</b>
                          <small>
                            {price == null ? 'Sans prix' : money(price)}, {p.available} en stock
                          </small>
                        </Link>
                        <ProductPill p={p} />
                      </li>
                    )
                  })}
                </ul>
              ) : (
                <p className="s-muted">Une photo, un prix, une quantité : votre article est en vente dès que vous le publiez.</p>
              )}
            </Box>
          </>
        }
        side={
          <>
            {cash.data && <Wallet m={cash.data} />}
            {cash.data && <MonthBox title="Ce mois-ci" month={cash.data.month} commission={cash.data.commission_rate} />}
            <Start shop={shop} published={(n?.published ?? 0) > 0} />
          </>
        }
      />
    </>
  )
}

export function ProductPill({ p }: { p: { state: string; low_stock: boolean } }) {
  if (p.state === 'withdrawn') return <Pill tone="bad">Retiré par BurkiBuy</Pill>
  if (p.state === 'draft') return <Pill tone="off">Brouillon</Pill>
  if (p.state === 'archived') return <Pill tone="off">Archivé</Pill>
  return p.low_stock ? <Pill tone="wait">Stock bas</Pill> : <Pill tone="ok">En ligne</Pill>
}

/** Argent disponible, ou somme due quand le vendeur doit une commission. */
export function Wallet({ m }: { m: Money }) {
  if (m.debt_fcfa > 0) {
    return (
      <section className="b-wallet b-wallet--debt">
        <span>
          <SiteIcon name="shield" size={22} />
          {m.blocked ? 'Boutique bloquée : vous devez à BurkiBuy' : 'Vous devez à BurkiBuy'}
        </span>
        <b>{money(m.debt_fcfa)}</b>
        <Link to="/ma-boutique/argent" className="s-btn s-btn--yellow">
          Régler
        </Link>
      </section>
    )
  }
  const can = !m.payout && m.available_fcfa >= m.min_amount_fcfa && m.available_fcfa > 0
  return (
    <section className="b-wallet">
      <span>
        <SiteIcon name="wallet" size={22} />
        Disponible
      </span>
      <b>{money(m.available_fcfa)}</b>
      {m.pending_fcfa > 0 && (
        <small>
          En attente : <strong>{money(m.pending_fcfa)}</strong>, disponibles {plural(m.return_days, 'jour')} après la livraison
        </small>
      )}
      {m.payout ? (
        <Link to="/ma-boutique/argent" className="s-btn s-btn--yellow">
          Retrait de {money(m.payout.amount_fcfa)} en cours
        </Link>
      ) : can ? (
        <Link to="/ma-boutique/retrait" className="s-btn s-btn--yellow">
          Faire une demande de retrait
        </Link>
      ) : (
        <small>Un retrait se demande à partir de {money(m.min_amount_fcfa)}.</small>
      )}
    </section>
  )
}
export function MonthBox({ title, month, commission }: { title: string; month: Money['month']; commission: number | null }) {
  return (
    <Box title={title} icon="rise">
      <Line label="Ventes d’articles" value={money(month.sales_fcfa)} />
      <Line label={`Commission BurkiBuy${commission == null ? '' : `, ${rate(commission)}`}`} value={month.commission_fcfa ? `−${money(month.commission_fcfa)}` : money(0)} />
      <hr />
      <Line label="Vous gagnez" value={money(month.earnings_fcfa)} strong />
    </Box>
  )
}

function Start({ shop, published }: { shop: MyShop; published: boolean }) {
  const badge = useMarketInfo().data?.badge_enabled ?? true
  if (published && (shop.verified || !badge)) return null
  const step = (done: boolean, title: string, note: string, action?: React.ReactNode) => (
    <li>
      <span className={done ? 'b-tick is-done' : 'b-tick'}>{done && <SiteIcon name="check" size={15} stroke={2.6} label="Fait" />}</span>
      <span>
        <b>{title}</b>
        <small>{note}</small>
      </span>
      {action}
    </li>
  )
  const asked = shop.badge?.status
  return (
    <Box title="Bien démarrer">
      <ul className="b-start">
        {step(true, 'Boutique ouverte', dateTime(shop.created_at))}
        {step(
          published,
          'Premier article publié',
          'En vente dès la publication',
          !published && (
            <Link to="/ma-boutique/articles/nouveau" className="s-btn s-btn--soft">
              Ajouter
            </Link>
          ),
        )}
        {(badge || shop.verified) &&
          step(
            shop.verified,
            'Boutique vérifiée',
            asked === 'pending' ? 'Documents en cours de contrôle' : asked === 'rejected' && !shop.verified ? 'Demande refusée' : 'Vérification facultative',
            !shop.verified && asked !== 'pending' && (
              <Link to="/ma-boutique/badge" className="s-btn s-btn--soft">
                {asked === 'rejected' ? 'Refaire' : 'Demander'}
              </Link>
            ),
          )}
      </ul>
    </Box>
  )
}
