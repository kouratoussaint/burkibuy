import { SeasonStrip } from '../Offers'
import { useQuery } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { Link } from 'react-router'
import { BannerArt } from '../../banners/BannerArt'
import { readDesign } from '../../banners/design'
import { RichText } from '../../ui/RichText'
import { getCards, getFeed, getHome, type HomeBanner, imageUrl } from '../api'
import { childrenOf, recentlySeen, rootCategories, searchPath, setting, useSite } from '../context'
import { isDark, money, plural } from '../format'
import { quickLabel } from '../rules'
import { BrandTile, Cards, Countdown, Empty, Failed, Loading, RayonImage, Section, ShopTile } from '../parts'
import { PromoLabel } from '../PromoLabel'
import { RayonIcon, SiteIcon, type SiteIconName } from '../SiteIcon'
import { SellButton, SellTile } from '../SiteLayout'
import { bannerPath } from '../logic'
import { usePageTitle } from '../usePageTitle'

const SECTIONS = ['shortcuts', 'flash', 'categories', 'brands', 'best', 'banners', 'blocks', 'shops', 'reco', 'trending']


/** Grand cadre : bannières de la console ; sans bannière, le slogan et les rayons. */
function Hero({ banners }: { banners: HomeBanner[] }) {
  const { menu } = useSite()
  const [at, setAt] = useState(0)
  const [stopped, setStopped] = useState(false)
  const n = banners.length
  const i = n ? at % n : 0
  useEffect(() => {
    if (n < 2 || stopped || matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const t = setInterval(() => setAt((x) => x + 1), 6000)
    return () => clearInterval(t)
  }, [n, stopped])
  if (!n) {
    return (
      <div className="s-hero">
        <div className="s-hero__slide is-dark" style={{ background: 'var(--mm-color-primary)' }}>
          <div className="s-hero__text">
            <strong>Achetez et vendez en toute sérénité.</strong>
            <span>Des boutiques de tout le Burkina Faso, livrées chez vous.</span>
            <Link to="/produits" className="s-btn s-btn--yellow">
              Voir les produits
            </Link>
          </div>
          <div className="s-hero__art">
            {rootCategories(menu)
              .slice(0, 4)
              .map((c) => (
                <RayonImage key={c.id} rayon={c} size={120} />
              ))}
          </div>
        </div>
      </div>
    )
  }
  const go = (k: number) => {
    setStopped(true)
    setAt((k + n) % n)
  }
  const b = banners[i]!
  const to = bannerPath(b)
  const design = readDesign(b.design)
  return (
    <div className="s-hero" role="group" aria-roledescription="carrousel" aria-label="À la une">
      {design ? (
        <div className="s-hero__design" key={b.id}>
          {to ? (
            <Link to={to}>
              <BannerArt design={design} tall />
            </Link>
          ) : (
            <BannerArt design={design} tall />
          )}
        </div>
      ) : (
      <div className={`s-hero__slide${isDark(b.background) ? ' is-dark' : ''}`} style={{ background: b.background }} key={b.id}>
        <div className="s-hero__text">
          <strong>{b.title}</strong>
          {b.subtitle && <RichText source={b.subtitle} />}
          {to && (
            <Link to={to} className={isDark(b.background) ? 's-btn s-btn--yellow' : 's-btn s-btn--dark'}>
              Voir
            </Link>
          )}
        </div>
        {b.image_path && <img src={imageUrl(b.image_path)} alt="" className="s-hero__img" />}
      </div>
      )}
      {n > 1 && (
        <>
          <button type="button" className="s-arrow s-arrow--prev" onClick={() => go(i - 1)}>
            <SiteIcon name="back" label="Bannière précédente" />
          </button>
          <button type="button" className="s-arrow s-arrow--next" onClick={() => go(i + 1)}>
            <SiteIcon name="chev" label="Bannière suivante" />
          </button>
          <div className="s-dots">
            {banners.map((x, k) => (
              <button key={x.id} type="button" aria-label={`Bannière ${k + 1}`} aria-current={k === i} onClick={() => go(k)}>
                <i />
              </button>
            ))}
          </div>
        </>
      )}
    </div>
  )
}

export function Guarantees() {
  const { menu, city } = useSite()
  const by = menu.settings['delivery.lead_hours'] as Record<string, number> | undefined
  const rest = setting(menu, 'delivery.default_lead_hours', 24)
  const [fastCity, fast] = Object.entries(by ?? {})[0] ?? [city, rest]
  const days = setting(menu, 'returns.window_days', 7)
  const items: [SiteIconName, string, string][] = [
    ['wallet', 'Paiement à la livraison', 'Espèces ou mobile money'],
    ['truck', `Livré en ${fast} h à ${fastCity}`, `${rest} h dans les autres villes`],
    ...(setting(menu, 'returns.enabled', true) ? ([['clock', `Retour pendant ${days} jours`, 'Après la livraison']] as [SiteIconName, string, string][]) : []),
    ['verified', 'Boutiques vérifiées', 'Pièces contrôlées par BurkiBuy'],
  ]
  return (
    <section aria-label="Garanties" className="s-guar">
      {items.map(([icon, title, text]) => (
        <div key={title}>
          <SiteIcon name={icon} size={28} />
          <span>
            <b>{title}</b>
            <small>{text}</small>
          </span>
        </div>
      ))}
    </section>
  )
}

const BLOCK_COLORS = ['#111827', '#831843', '#306E35', '#1E3A8A', '#7C2D12']

export function HomePage() {
  usePageTitle(undefined)
  const { menu, city, session } = useSite()
  const home = useQuery({ queryKey: ['site', 'home', city], queryFn: () => getHome(city), staleTime: 60_000 })
  const [seenIds] = useState(recentlySeen)
  const seen = useQuery({ queryKey: ['site', 'cards', seenIds, city], queryFn: () => getCards(seenIds.slice(0, 6), city), enabled: seenIds.length > 0 })
  const feed = useQuery({ queryKey: ['site', 'feed', city, session?.user.id, seenIds], queryFn: () => getFeed(city, seenIds), staleTime: 60_000 })
  const roots = rootCategories(menu)
  const d = home.data
  const reco = feed.data?.length ? feed.data : (d?.reco ?? [])
  const inHero = Math.max(1, setting(menu, 'site.hero_banners', 3))
  const order = Array.isArray(menu.settings['site.sections']) ? (menu.settings['site.sections'] as string[]) : SECTIONS
  const budget = setting(menu, 'site.budget_price', 5000)
  const quick = quickLabel(menu.settings, city)

  const shortcuts: { label: string; to: string; node: React.ReactNode }[] = [
    { label: 'Promo', to: searchPath({ promo: true }), node: <SiteIcon name="bolt" size={34} /> },
    { label: `Moins de ${money(budget)}`, to: searchPath({ max: budget }), node: <SiteIcon name="wallet" size={34} /> },
    ...(quick ? [{ label: quick, to: searchPath({ rapide: true }), node: <SiteIcon name="truck" size={34} /> }] : []),
    ...[...roots]
      .sort((a, b) => b.count - a.count)
      .slice(0, quick ? 7 : 8)
      .map((c) => ({ label: c.name, to: `/produits/${c.slug}`, node: <RayonImage rayon={c} size={56} /> })),
  ]

  const parts: Record<string, () => React.ReactNode> = {
    shortcuts: () => (
      <nav aria-label="Raccourcis" className="s-rounds">
        {shortcuts.map((s) => (
          <Link key={s.label} to={s.to}>
            <span>{s.node}</span>
            {s.label}
          </Link>
        ))}
      </nav>
    ),
    flash: () =>
      d && d.flash.length > 0 && (
        <section className="s-flash">
          <div className="s-box__head">
            <h2>
              <PromoLabel size={26} />
            </h2>
            {d.flash[0]?.ends_at && <Countdown until={d.flash[0].ends_at} />}
            <Link to={searchPath({ promo: true })} className="s-more">
              Tout voir
              <SiteIcon name="chev" size={16} />
            </Link>
          </div>
          <Cards plain items={d.flash} row />
        </section>
      ),
    categories: () =>
      roots.length > 0 && (
        <Section title="Tous les produits" icon="grid" to="/produits" more="Voir le détail">
          <div className="s-tiles">
            {roots.slice(0, 10).map((c) => (
              <Link key={c.id} to={`/produits/${c.slug}`}>
                <RayonImage rayon={c} />
                <span>{c.name}</span>
              </Link>
            ))}
          </div>
        </Section>
      ),
    brands: () =>
      menu.brands.length > 0 && (
        <Section title="Les marques" icon="tag" to="/marques" more="Toutes les marques">
          <div className="s-brands">
            {menu.brands.slice(0, 12).map((b) => (
              <BrandTile key={b.slug} brand={b} count={false} />
            ))}
          </div>
        </Section>
      ),
    best: () =>
      d && d.best.length > 0 && (
        <Section title="Meilleures ventes" icon="rise" to={searchPath({ tri: 'best' })} more="Le classement">
          <Cards plain items={d.best} ranked row />
        </Section>
      ),
    banners: () =>
      d && d.banners.length > inHero && (
        <div className="s-banners">
          {d.banners.slice(inHero, inHero + 3).map((b) => readDesign(b.design) ? (
            <Link key={b.id} to={bannerPath(b) ?? '/produits'} className="is-design">
              <BannerArt design={readDesign(b.design)!} />
            </Link>
          ) : (
            <Link key={b.id} to={bannerPath(b) ?? '/produits'} className={isDark(b.background) ? 'is-dark' : undefined} style={{ background: b.background }}>
              <span>
                <b>{b.title}</b>
                {b.subtitle && <RichText source={b.subtitle} />}
              </span>
              {b.image_path && <img src={imageUrl(b.image_path)} alt="" />}
            </Link>
          ))}
        </div>
      ),
    blocks: () =>
      d?.blocks
        .filter((b) => b.items.length > 1)
        .map((b, i) => {
          const c = menu.categories.find((x) => x.slug === b.slug)
          return (
            <section className="s-block" key={b.slug}>
              <div style={{ background: BLOCK_COLORS[i % BLOCK_COLORS.length] }}>
                <h2>{b.name}</h2>
                {c &&
                  childrenOf(menu, c.id)
                    .filter((s) => s.count > 0)
                    .slice(0, 3)
                    .map((s) => (
                      <Link key={s.id} to={`/produits/${s.slug}`}>
                        {s.name}
                      </Link>
                    ))}
                <span className="s-block__art">
                  <RayonImage rayon={c ?? { slug: b.slug }} size={60} />
                </span>
                <Link to={`/produits/${b.slug}`} className="s-btn s-btn--ghost">
                  Tout voir
                </Link>
              </div>
              <Cards plain items={b.items} row />
            </section>
          )
        }),
    shops: () =>
      d && d.shops.length > 0 && (
        <Section title="Boutiques à découvrir" icon="shop" to="/boutiques" more="Toutes les boutiques">
          <div className="s-shops">
            {d.shops.map((s) => (
              <ShopTile key={s.id} shop={s} />
            ))}
          </div>
        </Section>
      ),
    reco: () =>
      d && !feed.isPending && reco.length > 0 && (
        <Section title="Recommandé pour vous" icon="heart" to="/recherche" more="Tout voir">
          <Cards plain items={reco} />
          {d.total > reco.length && (
            <Link to="/recherche" className="s-btn s-btn--line s-btn--center">
              Voir les {plural(d.total, 'article')}
            </Link>
          )}
        </Section>
      ),
    trending: () =>
      d && d.trending.length > 0 && (
        <Section title="Recherches populaires">
          <div className="s-chips">
            {d.trending.map((t) => (
              <Link key={t} to={searchPath({ q: t })} className="s-chip">
                {t}
              </Link>
            ))}
          </div>
        </Section>
      ),
  }

  return (
    <>
      <h1 className="s-hidden">BurkiBuy, achetez et vendez en toute sérénité</h1>
      <div className="s-start">
        <nav aria-label="Tous les produits" className="s-start__rayons">
          {roots.slice(0, 10).map((c) => (
            <Link key={c.id} to={`/produits/${c.slug}`}>
              <RayonIcon slug={c.slug} />
              <span>{c.name}</span>
              <SiteIcon name="chev" size={14} />
            </Link>
          ))}
        </nav>
        <Hero banners={d?.banners.slice(0, inHero) ?? []} />
        <div className="s-start__side">
          <SellTile size={58} />
          <Link to="/suivi" className="s-side">
            <span>
              <b>Votre commande</b>
              Où en est-elle ?<u>La suivre</u>
            </span>
            <SiteIcon name="box" size={58} stroke={1.4} />
          </Link>
        </div>
      </div>
      <SeasonStrip />
      <Guarantees />
      {home.isPending && <Loading />}
      {home.isError && <Failed error={home.error} retry={() => void home.refetch()} />}
      {order.filter((k) => k in parts).map((k) => (
        <SectionSlot key={k} render={parts[k]!} />
      ))}
      {d && d.total === 0 && (
        <Empty icon="bag" title="Les premiers articles arrivent" text="Les boutiques préparent leurs produits. Vous vendez ? Soyez parmi les premiers.">
          <SellButton className="s-btn">Ouvrir ma boutique</SellButton>
        </Empty>
      )}
      {(seen.data?.length ?? 0) > 0 && (
        <Section title="Vus récemment" icon="clock">
          <Cards plain items={seen.data!} row />
        </Section>
      )}
    </>
  )
}
const SectionSlot = ({ render }: { render: () => React.ReactNode }) => <>{render()}</>
