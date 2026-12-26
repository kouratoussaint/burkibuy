import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router'
import { RichText } from '../../ui/RichText'
import { type Card, rpc, search, type ShopPageData } from '../api'
import { setting, useSite, whatsappUrl } from '../context'
import { arrivalDay, dateOnly, leadHours, money, plural } from '../format'
import { Cards, Crumbs, Empty, Failed, Loading, Photo, Rating, Section, ShopLogo, Stars, Verified } from '../parts'
import { SiteIcon } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'
import { ReportDialog } from './ProductPage'

const TABS = { accueil: 'Accueil', articles: 'Articles', promotions: 'Promotions', avis: 'Avis', infos: 'À propos' } as const
type Tab = keyof typeof TABS

export function ShopPage() {
  const { id = '' } = useParams()
  const { menu, city, notify, needAccount } = useSite()
  const [params, setParams] = useSearchParams()
  const raw = params.get('onglet') ?? ''
  const tab: Tab = raw in TABS ? (raw as Tab) : 'accueil'
  const rayon = params.get('produits') ?? ''
  const text = params.get('q') ?? ''
  const page = Number(params.get('page')) || 1
  const [report, setReport] = useState(false)
  const shop = useQuery({ queryKey: ['site', 'shop', id], queryFn: () => rpc<ShopPageData | null>('site_shop', { p_id: id }), enabled: /^[0-9a-f-]{36}$/.test(id) })
  const list = (key: string, p: Record<string, unknown>, enabled: boolean) => ({
    queryKey: ['site', 'shop', id, key, city, p],
    queryFn: () => search({ shop: id, city, ...p }),
    enabled,
  })
  const best = useQuery(list('best', { sort: 'best', size: '4' }, tab === 'accueil'))
  const promos = useQuery(list('promo', { promo: true, size: '60' }, true))
  const all = useQuery(list('all', { sort: 'new', page: String(page), ...(rayon ? { category: rayon } : {}), ...(text ? { q: text } : {}) }, tab === 'accueil' || tab === 'articles'))
  usePageTitle(shop.data?.name)
  if (shop.isPending && shop.fetchStatus !== 'idle') return <Loading />
  if (shop.isError) return <Failed error={shop.error} retry={() => void shop.refetch()} />
  const s = shop.data
  if (!s) {
    return (
      <Empty icon="shop" title="Boutique introuvable" text="Elle est peut-être fermée.">
        <Link to="/boutiques" className="s-btn">
          Voir les boutiques
        </Link>
      </Empty>
    )
  }
  const go = (patch: Record<string, string | null>) => {
    const next = new URLSearchParams(params)
    for (const [k, v] of Object.entries(patch)) {
      if (v) next.set(k, v)
      else next.delete(k)
    }
    setParams(next, { replace: false })
  }
  const count: Partial<Record<Tab, number>> = { articles: s.products, promotions: promos.data?.total ?? 0, avis: s.reviews }
  const share = async () => {
    try {
      if (navigator.share) await navigator.share({ title: s.name, url: location.href })
      else {
        await navigator.clipboard.writeText(location.href)
        notify('Lien copié.')
      }
    } catch {
      // Partage fermé par la personne.
    }
  }
  const grid = (items: Card[] | undefined, empty: string, ranked = false) =>
    items ? items.length ? <Cards items={items} ranked={ranked} /> : <p className="s-muted">{empty}</p> : <Loading cards={4} />
  const pages = all.data ? Math.ceil(all.data.total / all.data.size) : 0
  const catalogue = (
    <Section title={rayon ? (s.rayons.find((r) => r.slug === rayon)?.name ?? 'Articles') : text ? `« ${text} »` : 'Tous les articles'} icon="grid">
      {grid(all.data?.items, 'Aucun article ne correspond.')}
      {pages > 1 && (
        <nav aria-label="Pages" className="s-pages">
          {page > 1 && (
            <button type="button" onClick={() => go({ page: String(page - 1), onglet: 'articles' })}>
              Précédent
            </button>
          )}
          <span>
            {page} / {pages}
          </span>
          {page < pages && (
            <button type="button" onClick={() => go({ page: String(page + 1), onglet: 'articles' })}>
              Suivant
            </button>
          )}
        </nav>
      )}
    </Section>
  )
  return (
    <>
      <Crumbs items={[{ label: 'Accueil', to: '/' }, { label: 'Boutiques', to: '/boutiques' }, { label: s.name }]} />
      <section className="s-shophead">
        <div className="s-shophead__cover">
          {s.thumbs.map((t) => (
            <span key={t}>
              <Photo path={t} />
            </span>
          ))}
        </div>
        <div className="s-shophead__line">
          <ShopLogo shop={s} size={82} />
          <div>
            <h1>
              {s.name} {s.verified && <Verified />}
            </h1>
            <p>
              <span>{[s.district, s.city].filter(Boolean).join(', ')}</span>
              <Rating value={s.rating} count={s.reviews} />
              <span>{plural(s.products, 'article')}</span>
              {s.verified && <span>Boutique vérifiée</span>}
            </p>
          </div>
          <div className="s-actions">
            <a className="s-btn s-btn--soft" href={whatsappUrl(menu, `Bonjour, une question sur la boutique ${s.name} : ${location.href}`)} target="_blank" rel="noreferrer">
              <SiteIcon name="chat" size={18} />
              Question
            </a>
            <button type="button" className="s-btn s-btn--soft" onClick={() => void share()}>
              <SiteIcon name="share" size={18} />
              Partager
            </button>
          </div>
        </div>
        <div className="s-shophead__tabs">
          <nav aria-label="Dans la boutique">
            {(Object.keys(TABS) as Tab[]).map((t) => (
              <button key={t} type="button" aria-current={t === tab ? 'page' : undefined} onClick={() => setParams(t === 'accueil' ? {} : { onglet: t })}>
                {TABS[t]}
                {count[t] != null && ` (${count[t]})`}
              </button>
            ))}
          </nav>
          <form
            role="search"
            onSubmit={(e) => {
              e.preventDefault()
              const q = String(new FormData(e.currentTarget).get('q') ?? '').trim()
              setParams(q ? { onglet: 'articles', q } : { onglet: 'articles' })
            }}
          >
            <input type="search" name="q" className="s-input" aria-label="Chercher dans la boutique" placeholder="Chercher dans la boutique" defaultValue={text} key={text} />
          </form>
        </div>
      </section>
      <div className="s-results">
        <aside className="s-stack">
          {s.rayons.length > 0 && (
            <div className="s-box">
              <h2 className="s-h3">Produits de la boutique</h2>
              {s.rayons.map((r) => (
                <button key={r.id} type="button" className="s-flink" aria-pressed={r.slug === rayon} onClick={() => setParams(r.slug === rayon ? {} : { onglet: 'articles', produits: r.slug })}>
                  <span>{r.name}</span>
                  <small>{r.count}</small>
                </button>
              ))}
            </div>
          )}
          <div className="s-box">
            {setting(menu, 'orders.delivery_enabled', true) && (
              <div className="s-fact">
                <SiteIcon name="truck" />
                <span>
                  <b>
                    Livré {arrivalDay(leadHours(menu.settings, city, s.city))} à {city}
                  </b>
                  {menu.delivery_from != null && <small>À partir de {money(menu.delivery_from)}</small>}
                </span>
              </div>
            )}
            {s.pickup && (
              <div className="s-fact">
                <SiteIcon name="pin" />
                <span>
                  <b>Retrait gratuit</b>
                  <small>{[s.city, s.district].filter(Boolean).join(', ')}</small>
                </span>
              </div>
            )}
            {setting(menu, 'returns.enabled', true) && (
              <div className="s-fact">
                <SiteIcon name="clock" />
                <span>
                  <b>Retour pendant {s.return_days} jours</b>
                  <small>Après la livraison</small>
                </span>
              </div>
            )}
          </div>
          {!s.is_platform && setting(menu, 'marketplace.reports_enabled', true) && (
            <button type="button" className="s-textbtn s-textbtn--muted" onClick={() => needAccount('Signalez un problème') && setReport(true)}>
              Signaler cette boutique
            </button>
          )}
        </aside>
        <div className="s-results__main">
          {tab === 'accueil' && (
            <>
              {(promos.data?.items.length ?? 0) > 0 && (
                <Section title="Promotions de la boutique" icon="tag">
                  <Cards items={promos.data!.items.slice(0, 4)} />
                </Section>
              )}
              {(best.data?.total ?? 0) > 4 && (
                <Section title="Les plus vendus" icon="rise">
                  {grid(best.data?.items, '', true)}
                </Section>
              )}
              {catalogue}
            </>
          )}
          {tab === 'articles' && catalogue}
          {tab === 'promotions' && (
            <Section title="Promotions" icon="tag">
              {grid(promos.data?.items, 'Aucune promotion en ce moment.')}
            </Section>
          )}
          {tab === 'avis' && (
            <Section title="Avis des clients" icon="star">
              {s.avis.length === 0 && <p className="s-muted">Pas encore d’avis.</p>}
              {s.avis.map((r) => (
                <article key={r.id} className="s-review">
                  <div>
                    <Stars value={r.rating} />
                    <b>{r.author}</b>
                  </div>
                  {r.comment && <p>{r.comment}</p>}
                  <small>
                    <Link to={`/article/${r.slug}`}>{r.product}</Link>, {dateOnly(r.created_at)}
                  </small>
                  {r.reply && (
                    <div className="s-review__reply">
                      <b>Réponse de {r.reply_by && r.reply_by !== 'BurkiBuy' ? `la boutique ${r.reply_by}` : 'BurkiBuy'}</b>
                      <p>{r.reply}</p>
                    </div>
                  )}
                </article>
              ))}
            </Section>
          )}
          {tab === 'infos' && (
            <Section title="À propos" icon="shop">
              {s.description ? <RichText source={s.description} /> : <p className="s-muted">La boutique n’a pas encore de présentation.</p>}
              <p className="s-muted">Sur BurkiBuy depuis le {dateOnly(s.created_at)}.</p>
            </Section>
          )}
        </div>
      </div>
      {report && <ReportDialog shopId={s.id} onClose={() => setReport(false)} />}
    </>
  )
}
