import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, useParams } from 'react-router'
import { getCards, rpc, search, type ShopCardData } from '../api'
import { childrenOf, cities, recentlySeen, rootCategories, searchPath, useSite } from '../context'
import { plural, priceRangeLabel } from '../format'
import { BrandLogo, BrandTile, Cards, Countdown, Crumbs, Empty, Failed, Loading, RayonImage, Section, ShopTile } from '../parts'
import { RayonIcon, SiteIcon } from '../SiteIcon'
import { SellButton } from '../SiteLayout'
import { groupBrands } from '../logic'
import { usePageTitle } from '../usePageTitle'

/** Tous les rayons : grille ; sur téléphone, colonne des rayons et sous-rayons à droite. */
export function RayonsPage() {
  usePageTitle('Tous les produits')
  const { menu } = useSite()
  const roots = rootCategories(menu)
  const [on, setOn] = useState<string | null>(null)
  const current = roots.find((c) => c.id === on) ?? roots[0]
  if (!current) return <Loading />
  const subs = childrenOf(menu, current.id)
  const brands = menu.brands.filter((b) => b.categories.includes(current.id)).slice(0, 6)
  return (
    <>
      <h1 className="s-title">Tous les produits</h1>
      <div className="s-rayons">
        <div className="s-rayons__list" role="tablist" aria-label="Produits" aria-orientation="vertical">
          {roots.map((c) => (
            <button key={c.id} type="button" role="tab" aria-selected={c.id === current.id} onClick={() => setOn(c.id)}>
              <RayonIcon slug={c.slug} size={24} />
              {c.name}
            </button>
          ))}
        </div>
        <div role="tabpanel" aria-label={current.name}>
          <Link to={`/produits/${current.slug}`} className="s-rayons__banner">
            <span>
              <b>{current.name}</b>
              {current.count > 0 ? plural(current.count, 'article') : 'Bientôt'}
            </span>
            <RayonImage rayon={current} size={74} />
          </Link>
          {subs.length > 0 && (
            <div className="s-box">
              <h2 className="s-h3">Types de produits</h2>
              <div className="s-subs">
                {subs.map((s) => (
                  <Link key={s.id} to={`/produits/${s.slug}`}>
                    <RayonImage rayon={s} size={56} />
                    {s.name}
                  </Link>
                ))}
              </div>
            </div>
          )}
          {brands.length > 0 && (
            <div className="s-box">
              <h2 className="s-h3">Marques</h2>
              <div className="s-brands">
                {brands.map((b) => (
                  <BrandTile key={b.slug} brand={b} count={false} />
                ))}
              </div>
            </div>
          )}
          <Link to={`/produits/${current.slug}`} className="s-btn s-btn--line">
            Tout voir
          </Link>
        </div>
      </div>
    </>
  )
}

const PRICE_STEPS = [10_000, 25_000, 75_000]

/** Page d'un rayon ou d'un sous-rayon. */
export function RayonPage() {
  const { slug = '' } = useParams()
  const { menu, city } = useSite()
  const base = { category: slug, city }
  const q = (key: string, p: Record<string, unknown>) => ({
    queryKey: ['site', 'rayon', slug, city, key],
    queryFn: () => search({ ...base, ...p }),
    staleTime: 60_000,
  })
  const best = useQuery(q('best', { sort: 'best', size: '12' }))
  const flash = useQuery(q('flash', { flash: true, size: '6' }))
  const fresh = useQuery(q('new', { sort: 'new', size: '6' }))
  const cat = best.data?.category
  usePageTitle(cat?.name)
  if (best.isPending) return <Loading cards={12} />
  if (best.isError) {
    return best.error.message.includes('introuvable') ? (
      <Empty icon="grid" title="Produits introuvables">
        <Link to="/produits" className="s-btn">
          Voir tous les produits
        </Link>
      </Empty>
    ) : (
      <Failed error={best.error} retry={() => void best.refetch()} />
    )
  }
  const d = best.data
  const path = d.category?.path ?? []
  const root = path[0]
  const subs = cat ? childrenOf(menu, cat.id) : []
  const brands = d.facets.brands.flatMap((f) => {
    const b = menu.brands.find((x) => x.slug === f.slug)
    return b ? [{ ...b, count: f.count }] : []
  })
  const { min, max } = d.facets.price
  const ranges = [null, ...PRICE_STEPS].map((from, i) => [from, PRICE_STEPS[i] ?? null] as const).filter(([a, b]) => (min ?? 0) <= (b ?? Infinity) && (max ?? 0) >= (a ?? 0))
  const small = d.total <= 12
  return (
    <>
      <Crumbs items={[{ label: 'Accueil', to: '/' }, ...path.map((p, i) => ({ label: p.name, to: i < path.length - 1 ? `/produits/${p.slug}` : undefined }))]} />
      <section className="s-rhead">
        <div>
          <h1>{cat?.name}</h1>
          <p>{d.category?.description || plural(d.total, 'article')}</p>
        </div>
        <RayonImage rayon={{ slug: cat && menu.categories.find((c) => c.id === cat.id)?.image_path ? cat.slug : (root?.slug ?? slug), image_path: menu.categories.find((c) => c.id === cat?.id)?.image_path }} size={110} />
      </section>
      {subs.length > 0 && (
        <nav aria-label="Types de produits" className="s-subs s-subs--page">
          {subs.map((s) => (
            <Link key={s.id} to={`/produits/${s.slug}`}>
              <RayonImage rayon={s} size={70} />
              {s.name}
            </Link>
          ))}
        </nav>
      )}
      {d.total === 0 ? (
        <Empty icon="bag" title="Les premiers articles arrivent" text="Aucune boutique ne vend encore ces produits.">
          <Link to="/produits" className="s-btn s-btn--line">
            Voir les autres produits
          </Link>
        </Empty>
      ) : (
        <>
          {(flash.data?.items.length ?? 0) > 2 && (
            <section className="s-flash">
              <div className="s-box__head">
                <SiteIcon name="bolt" size={26} stroke={2.2} />
                <h2>Ventes flash</h2>
                <Countdown until={flash.data!.items.map((c) => c.ends_at ?? '9').sort()[0]!} />
                <Link to={searchPath({ produits: slug, flash: true })} className="s-more">
                  Tout voir
                  <SiteIcon name="chev" size={16} />
                </Link>
              </div>
              <Cards items={flash.data!.items} row />
            </section>
          )}
          {brands.length > 0 && (
            <Section title="Marques" icon="tag" to="/marques" more="Toutes les marques">
              <div className="s-brands">
                {brands.slice(0, 12).map((b) => (
                  <Link key={b.slug} to={searchPath({ produits: slug, marque: b.slug })} className="s-brand">
                    <BrandLogo brand={b} />
                    <span>{plural(b.count, 'article')}</span>
                  </Link>
                ))}
              </div>
            </Section>
          )}
          {!small && ranges.length > 1 && (
            <Section title="Par prix" icon="wallet">
              <div className="s-ranges">
                {ranges.map(([a, b]) => (
                  <Link key={`${a}-${b}`} to={searchPath({ produits: slug, min: a ?? undefined, max: b ?? undefined })}>
                    {priceRangeLabel(a, b)}
                  </Link>
                ))}
              </div>
            </Section>
          )}
          {small ? (
            <Section title="Tous les articles" icon="grid" to={searchPath({ produits: slug })} more="Filtrer">
              <Cards items={d.items} />
            </Section>
          ) : (
            <>
              <Section title="Meilleures ventes" icon="rise" to={searchPath({ produits: slug, tri: 'best' })} more="Le classement">
                <Cards items={d.items.slice(0, 6)} ranked row />
              </Section>
              {fresh.data && (
                <Section title="Nouveautés" icon="spark" to={searchPath({ produits: slug, tri: 'new' })}>
                  <Cards items={fresh.data.items} row />
                </Section>
              )}
              <Link to={searchPath({ produits: slug })} className="s-btn s-btn--line s-btn--center">
                Voir les {plural(d.total, 'article')}
              </Link>
            </>
          )}
        </>
      )}
      <Seen />
    </>
  )
}

/** Articles vus récemment sur ce navigateur. */
export function Seen({ except }: { except?: string }) {
  const { city } = useSite()
  const [ids] = useState(() => recentlySeen().filter((x) => x !== except).slice(0, 6))
  const q = useQuery({ queryKey: ['site', 'cards', ids, city], queryFn: () => getCards(ids, city), enabled: ids.length > 0 })
  if (!q.data?.length) return null
  return (
    <Section title="Vus récemment" icon="clock">
      <Cards items={q.data} row />
    </Section>
  )
}


export function BrandsPage() {
  usePageTitle('Marques')
  const { menu } = useSite()
  const [text, setText] = useState('')
  const [letter, setLetter] = useState<string | null>(null)
  const fold = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
  const groups = groupBrands(menu.brands.filter((b) => fold(b.name).includes(fold(text.trim()))))
  const popular = [...menu.brands].sort((a, b) => b.count - a.count).slice(0, 12)
  if (!menu.brands.length) return <Empty icon="tag" title="Les marques arrivent bientôt" />
  return (
    <>
      <Crumbs items={[{ label: 'Accueil', to: '/' }, { label: 'Marques' }]} />
      <div className="s-titlebar">
        <h1 className="s-title">Toutes les marques</h1>
        <input type="search" className="s-input" aria-label="Chercher une marque" placeholder="Chercher une marque" value={text} onChange={(e) => setText(e.target.value)} />
      </div>
      {!text && (
        <Section title="Marques populaires" icon="rise">
          <div className="s-brands">
            {popular.map((b) => (
              <BrandTile key={b.slug} brand={b} />
            ))}
          </div>
        </Section>
      )}
      <Section title="De A à Z" icon="tag">
        <div className="s-letters">
          <button type="button" aria-pressed={letter === null} onClick={() => setLetter(null)}>
            Tout
          </button>
          {groups.map(([l]) => (
            <button key={l} type="button" aria-pressed={l === letter} onClick={() => setLetter(l)}>
              {l}
            </button>
          ))}
        </div>
        {groups.length === 0 && <p className="s-muted">Aucune marque ne correspond.</p>}
        <div className="s-az">
          {groups
            .filter(([l]) => letter === null || l === letter)
            .map(([l, list]) => (
              <div key={l}>
                <h3>{l}</h3>
                {list.map((b) => (
                  <Link key={b.slug} to={searchPath({ marque: b.slug })}>
                    {b.name}
                    <span>{b.count}</span>
                  </Link>
                ))}
              </div>
            ))}
        </div>
      </Section>
    </>
  )
}

type ShopTab = 'all' | 'verified' | 'pickup' | 'promo'
export function ShopsPage() {
  usePageTitle('Boutiques')
  const { menu } = useSite()
  const q = useQuery({ queryKey: ['site', 'shops'], queryFn: () => rpc<ShopCardData[]>('site_shops'), staleTime: 60_000 })
  const [town, setTown] = useState('')
  const [cat, setCat] = useState('')
  const [sort, setSort] = useState('sold')
  const [tab, setTab] = useState<ShopTab>('all')
  const all = q.data ?? []
  const base = all.filter((s) => (!town || s.city === town) && (!cat || s.categories.includes(cat)))
  const tabs: [ShopTab, string, (s: ShopCardData) => boolean][] = [
    ['all', 'Toutes', () => true],
    ['verified', 'Vérifiées', (s) => s.verified],
    ['pickup', 'Retrait gratuit', (s) => s.pickup],
    ['promo', 'En promotion', (s) => s.promo],
  ]
  const list = base
    .filter(tabs.find(([id]) => id === tab)![2])
    .sort((a, b) => (sort === 'rated' ? (b.rating ?? 0) - (a.rating ?? 0) || b.reviews - a.reviews : sort === 'new' ? b.created_at.localeCompare(a.created_at) : b.sold - a.sold))
  const towns = cities(menu).filter((c) => all.some((s) => s.city === c))
  return (
    <>
      <Crumbs items={[{ label: 'Accueil', to: '/' }, { label: 'Boutiques' }]} />
      <div className="s-titlebar">
        <h1 className="s-title">Toutes les boutiques</h1>
        <label>
          Ville
          <select className="s-input" value={town} onChange={(e) => setTown(e.target.value)}>
            <option value="">Toutes</option>
            {towns.map((c) => (
              <option key={c}>{c}</option>
            ))}
          </select>
        </label>
        <label>
          Produits
          <select className="s-input" value={cat} onChange={(e) => setCat(e.target.value)}>
            <option value="">Tous</option>
            {rootCategories(menu).map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
        <label>
          Trier
          <select className="s-input" value={sort} onChange={(e) => setSort(e.target.value)}>
            <option value="sold">Les plus vendues</option>
            <option value="rated">Mieux notées</option>
            <option value="new">Les plus récentes</option>
          </select>
        </label>
      </div>
      <div className="s-chips">
        {tabs.map(([id, label, test]) => (
          <button key={id} type="button" className="s-chip" aria-pressed={tab === id} onClick={() => setTab(id)}>
            {label} {base.filter(test).length}
          </button>
        ))}
      </div>
      {q.isPending && <Loading cards={4} />}
      {q.isError && <Failed error={q.error} retry={() => void q.refetch()} />}
      {q.data && list.length === 0 && <Empty icon="shop" title={all.length ? 'Aucune boutique ne correspond' : 'Les premières boutiques arrivent'} />}
      <div className="s-shops">
        {list.map((s) => (
          <ShopTile key={s.id} shop={s} />
        ))}
      </div>
      <section className="s-sell">
        <div>
          <h2>Vendez sur BurkiBuy</h2>
          <p>Votre boutique est ouverte tout de suite, vos articles sont en vente dès que vous les publiez.</p>
        </div>
        <SellButton className="s-btn">Ouvrir ma boutique</SellButton>
      </section>
    </>
  )
}
