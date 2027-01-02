import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { type ReactNode, useEffect, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { logInterest, logSearch, search } from '../api'
import { recentlySeen, useSite } from '../context'
import { money, plural } from '../format'
import { quickLabel } from '../rules'
import { Cards, Crumbs, Dialog, Empty, Failed, Loading, Star } from '../parts'
import { SiteIcon } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'
import { FLAGS, pageList, readFilters, SORTS, toQuery } from '../filters'
import { Seen } from './ListPages'



function Group({ title, children }: { title: string; children: ReactNode }) {
  return (
    <fieldset>
      <legend>{title}</legend>
      {children}
    </fieldset>
  )
}
function Check({ label, count, checked, onChange, type = 'checkbox', name }: { label: ReactNode; count?: number; checked: boolean; onChange: () => void; type?: 'checkbox' | 'radio'; name?: string }) {
  return (
    <label className={count === 0 && !checked ? 's-check is-none' : 's-check'}>
      <input type={type} name={name} checked={checked} onChange={onChange} />
      <span>{label}</span>
      {count != null && <small>{count}</small>}
    </label>
  )
}

export function SearchPage() {
  const { menu, city, member, session } = useSite()
  const [params, setParams] = useSearchParams()
  const f = readFilters(params)
  const [seen] = useState(recentlySeen)
  const q = useQuery({
    // Sans filtre, l'ordre suit les goûts : la réponse d'un compte ne sert jamais à un autre.
    queryKey: ['site', 'search', toQuery(f, city), session?.user.id],
    queryFn: () => search({ ...toQuery(f, city), seen }),
    placeholderData: keepPreviousData,
    staleTime: 30_000,
  })
  const [open, setOpen] = useState(false)
  const [brandText, setBrandText] = useState('')
  const [allBrands, setAllBrands] = useState(false)
  const d = q.data
  const quick = quickLabel(menu.settings, city)
  const found = d?.total
  // Tendances : un mot qui a trouvé des articles est compté (sans lien avec la personne).
  useEffect(() => {
    if (f.q && found) logSearch(f.q)
  }, [f.q, found])
  const catId = menu.categories.find((c) => c.slug === f.rayon)?.id
  useEffect(() => {
    if (catId && member) logInterest({ category: catId })
  }, [catId, member])

  /** Change un filtre et revient à la première page. */
  const set = (patch: Record<string, string | string[] | null>, keepPage = false) => {
    const next = new URLSearchParams(params)
    if (!keepPage) next.delete('page')
    for (const [k, v] of Object.entries(patch)) {
      next.delete(k)
      if (Array.isArray(v)) v.forEach((x) => next.append(k, x))
      else if (v) next.set(k, v)
    }
    setParams(next)
    if (keepPage) window.scrollTo({ top: 0 })
  }
  const flip = (k: (typeof FLAGS)[number]) => set({ [k]: f[k] ? null : '1' })
  const brandName = (slug: string) => menu.brands.find((b) => b.slug === slug)?.name ?? slug
  const catName = menu.categories.find((c) => c.slug === f.rayon)?.name
  const single = f.marques.length === 1 ? brandName(f.marques[0]!) : undefined
  const title = f.q
    ? `« ${f.q} »`
    : f.rapide
      ? `${quick ?? 'Livraison rapide'} à ${city}`
      : (single ?? catName ?? (f.promo ? 'Promo' : f.tri === 'new' ? 'Nouveautés' : f.tri === 'best' ? 'Meilleures ventes' : f.max && !f.min ? `Moins de ${money(Number(f.max))}` : 'Tous les articles'))
  usePageTitle(title)

  const tags: [string, () => void][] = [
    ...(f.rayon && title !== catName ? [[catName ?? f.rayon, () => set({ produits: null })] as [string, () => void]] : []),
    ...(f.rapide ? [[quick ?? 'Livraison rapide', () => flip('rapide')] as [string, () => void]] : []),
    ...(f.retrait ? [['Retrait gratuit', () => flip('retrait')] as [string, () => void]] : []),
    ...f.marques.map((m) => [brandName(m), () => set({ marque: f.marques.filter((x) => x !== m) })] as [string, () => void]),
    ...(f.min || f.max
      ? [[f.min && f.max ? `${money(Number(f.min))} à ${money(Number(f.max))}` : f.max ? `Jusqu’à ${money(Number(f.max))}` : `Dès ${money(Number(f.min))}`, () => set({ min: null, max: null })] as [string, () => void]]
      : []),
    ...(f.note ? [[`${f.note} étoiles et plus`, () => set({ note: null })] as [string, () => void]] : []),
    ...(f.verifiee ? [['Boutique vérifiée', () => flip('verifiee')] as [string, () => void]] : []),
    ...(f.couleur ? [[f.couleur, () => set({ couleur: null })] as [string, () => void]] : []),
    ...(f.promo ? [['En promotion', () => flip('promo')] as [string, () => void]] : []),
    ...(f.dispo ? [['Disponibles', () => flip('dispo')] as [string, () => void]] : []),
  ]
  const clear = () => setParams(f.q ? { q: f.q } : {})
  const fold = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
  const brands = (d?.facets.brands ?? []).filter((b) => fold(b.name).includes(fold(brandText)))

  const filters = d && (
    <div className="s-filters">
      {d.facets.categories.length > 0 && (
        <Group title="Produits">
          {d.category && (
            <button type="button" className="s-flink" onClick={() => set({ produits: d.category!.path.length > 1 ? d.category!.path[d.category!.path.length - 2]!.slug : null })}>
              <SiteIcon name="back" size={14} />
              <span>{d.category.path.length > 1 ? d.category.path[d.category.path.length - 2]!.name : 'Tous les produits'}</span>
            </button>
          )}
          {d.facets.categories.map((c) => (
            <button key={c.id} type="button" className="s-flink" onClick={() => set({ produits: c.slug })}>
              <span>{c.name}</span>
              <small>{c.count}</small>
            </button>
          ))}
        </Group>
      )}
      <Group title="Livraison">
        {quick && <Check label={quick} count={d.facets.quick} checked={f.rapide} onChange={() => flip('rapide')} />}
        <Check label="Retrait gratuit" count={d.facets.pickup} checked={f.retrait} onChange={() => flip('retrait')} />
      </Group>
      {d.facets.brands.length > 0 && (
        <Group title="Marque">
          {d.facets.brands.length > 6 && (
            <input type="search" className="s-input" aria-label="Chercher une marque" placeholder="Chercher une marque" value={brandText} onChange={(e) => setBrandText(e.target.value)} />
          )}
          {brands.slice(0, allBrands || brandText ? 60 : 6).map((b) => (
            <Check
              key={b.slug}
              label={b.name}
              count={b.count}
              checked={f.marques.includes(b.slug)}
              onChange={() => set({ marque: f.marques.includes(b.slug) ? f.marques.filter((x) => x !== b.slug) : [...f.marques, b.slug] })}
            />
          ))}
          {!allBrands && !brandText && brands.length > 6 && (
            <button type="button" className="s-textbtn" onClick={() => setAllBrands(true)}>
              Voir les {brands.length} marques
            </button>
          )}
        </Group>
      )}
      <Group title="Prix">
        <PriceFields key={`${f.min}-${f.max}`} min={f.min} max={f.max} onApply={(min, max) => set({ min, max })} />
      </Group>
      <Group title="Note des clients">
        {(['4', '3'] as const).map((n) => (
          <Check
            key={n}
            type="radio"
            name="note"
            label={
              <span className="s-stars">
                {Array.from({ length: Number(n) }, (_, i) => (
                  <Star key={i} size={15} />
                ))}{' '}
                et plus
              </span>
            }
            count={n === '4' ? d.facets.rating4 : d.facets.rating3}
            checked={f.note === n}
            onChange={() => set({ note: n })}
          />
        ))}
      </Group>
      <Group title="Vendeur">
        <Check label="Boutique vérifiée" count={d.facets.verified} checked={f.verifiee} onChange={() => flip('verifiee')} />
      </Group>
      {d.facets.colors.length > 0 && (
        <Group title="Couleur">
          <div className="s-colors">
            {d.facets.colors.map((c) => (
              <button
                key={c.name}
                type="button"
                aria-pressed={fold(f.couleur) === fold(c.name)}
                aria-label={`${c.name}, ${plural(c.count, 'article')}`}
                title={c.name}
                onClick={() => set({ couleur: fold(f.couleur) === fold(c.name) ? null : c.name })}
              >
                <i style={{ background: c.hex }} />
              </button>
            ))}
          </div>
        </Group>
      )}
      <Group title="Offres">
        <Check label="En promotion" count={d.facets.promo} checked={f.promo} onChange={() => flip('promo')} />
        <Check label="Disponibles seulement" count={d.facets.stock} checked={f.dispo} onChange={() => flip('dispo')} />
      </Group>
    </div>
  )
  const pages = d ? Math.ceil(d.total / d.size) : 0
  const path = d?.category?.path ?? []

  return (
    <>
      <Crumbs
        items={[
          { label: 'Accueil', to: '/' },
          ...path.map((p, i) => ({ label: p.name, to: title === catName && i === path.length - 1 ? undefined : `/produits/${p.slug}` })),
          ...(title === catName && path.length ? [] : [{ label: f.q ? 'Recherche' : title }]),
        ]}
      />
      <div className="s-results">
        <aside className="s-box s-only-wide" aria-label="Filtres">
          <h2 className="s-h3">Filtrer</h2>
          {filters}
        </aside>
        <div className="s-results__main">
          <div className="s-box s-results__bar">
            <h1>
              {f.q && found != null ? `${plural(found, 'résultat')} pour ${title}` : title} {!f.q && found != null && <small>{plural(found, 'article')}</small>}
            </h1>
            <button type="button" className="s-btn s-btn--line s-only-phone" onClick={() => setOpen(true)}>
              <SiteIcon name="filter" />
              Filtrer
              {tags.length > 0 && <i className="s-badge">{tags.length}</i>}
            </button>
            <label>
              <span className="s-only-wide">Trier</span>
              <select className="s-input" aria-label="Trier" value={f.tri} onChange={(e) => set({ tri: e.target.value === 'relevance' ? null : e.target.value })}>
                {Object.entries(SORTS).map(([k, l]) => (
                  <option key={k} value={k}>
                    {l}
                  </option>
                ))}
              </select>
            </label>
          </div>
          {tags.length > 0 && (
            <div className="s-tags">
              {tags.map(([label, off]) => (
                <button key={label} type="button" aria-label={`Retirer le filtre ${label}`} onClick={off}>
                  {label}
                  <span aria-hidden="true">×</span>
                </button>
              ))}
              <button type="button" className="s-textbtn" onClick={clear}>
                Tout effacer
              </button>
            </div>
          )}
          {q.isPending && <Loading cards={10} />}
          {q.isError && <Failed error={q.error} retry={() => void q.refetch()} />}
          {d && (
            <div aria-busy={q.isPlaceholderData} className={q.isPlaceholderData ? 'is-old' : undefined}>
              {d.items.length > 0 ? (
                <Cards items={d.items} small />
              ) : (
                <Empty icon="search" title="Aucun article ne correspond" text={tags.length ? 'Retirez un filtre pour voir plus d’articles.' : 'Vérifiez l’orthographe ou essayez un mot plus simple.'}>
                  {tags.length > 0 ? (
                    <button type="button" className="s-btn" onClick={clear}>
                      Tout effacer
                    </button>
                  ) : (
                    <Link to="/produits" className="s-btn">
                      Voir les produits
                    </Link>
                  )}
                </Empty>
              )}
            </div>
          )}
          {pages > 1 && <Pages page={f.page} pages={pages} go={(p) => set({ page: p === 1 ? null : String(p) }, true)} />}
        </div>
      </div>
      <Seen />
      {open && (
        <Dialog title="Filtrer" onClose={() => setOpen(false)}>
          {filters}
          <div className="s-dialog__foot">
            <button type="button" className="s-btn" onClick={() => setOpen(false)}>
              Voir {found != null ? plural(found, 'article') : 'les articles'}
            </button>
          </div>
        </Dialog>
      )}
    </>
  )
}

function PriceFields({ min, max, onApply }: { min: string; max: string; onApply: (min: string, max: string) => void }) {
  const [a, setA] = useState(min)
  const [b, setB] = useState(max)
  const clean = (s: string) => s.replace(/\D/g, '').slice(0, 9)
  return (
    <form
      className="s-prices"
      onSubmit={(e) => {
        e.preventDefault()
        // Bornes inversées : remises dans l'ordre.
        const swap = a && b && Number(a) > Number(b)
        onApply(swap ? b : a, swap ? a : b)
      }}
    >
      <label>
        De
        <input className="s-input" inputMode="numeric" value={a} onChange={(e) => setA(clean(e.target.value))} />
      </label>
      <label>
        À
        <input className="s-input" inputMode="numeric" value={b} onChange={(e) => setB(clean(e.target.value))} />
      </label>
      <button type="submit" className="s-btn s-btn--line">
        OK
      </button>
    </form>
  )
}

function Pages({ page, pages, go }: { page: number; pages: number; go: (p: number) => void }) {
  return (
    <nav aria-label="Pages" className="s-pages">
      {pageList(page, pages).map((p, i) =>
        p === null ? (
          <span key={`x${i}`}>…</span>
        ) : (
          <button key={p} type="button" aria-current={p === page ? 'page' : undefined} aria-label={`Page ${p}`} onClick={() => go(p)}>
            {p}
          </button>
        ),
      )}
      {page < pages && (
        <button type="button" onClick={() => go(page + 1)}>
          Suivant
        </button>
      )}
    </nav>
  )
}
