import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router'
import { BannerArt } from '../../banners/BannerArt'
import { readDesign } from '../../banners/design'
import { openState, openSummary, shortLink } from '../../boutique/options'
import { RichText } from '../../ui/RichText'
import { imageUrl, rpc, search, type ShopPageData } from '../api'
import { setting, useSite, whatsappUrl } from '../context'
import { SORTS, type Sort } from '../filters'
import { arrivalDay, dateOnly, dateTime, decimal, plural } from '../format'
import { arrivalHours } from '../rules'
import { Cards, Dialog, Empty, Failed, Loading, ShopLogo, Star, Verified } from '../parts'
import { ReviewItem } from '../ReviewItem'
import { SiteIcon } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'
import { ReportDialog } from './ProductPage'

const PROMO = 'promotions'

/**
 * Boutique vue par le client, épurée (maquettes B5, B97) : bannière, en-tête court, catégories principales à gauche
 * (en ligne sur un téléphone), articles tout de suite. Avis et présentation s'ouvrent depuis l'en-tête.
 */
export function ShopPage() {
  const { id = '' } = useParams()
  const { menu, city, notify, needAccount } = useSite()
  const [params, setParams] = useSearchParams()
  const chosen = params.get('produits') ?? ''
  const text = params.get('q') ?? ''
  const page = Number(params.get('page')) || 1
  const raw = params.get('tri') ?? ''
  const sort: Sort = raw in SORTS ? (raw as Sort) : 'new'
  const [open, setOpen] = useState<'avis' | 'infos' | 'signaler' | null>(null)
  const shop = useQuery({ queryKey: ['site', 'shop', id], queryFn: () => rpc<ShopPageData | null>('site_shop', { p_id: id }), enabled: /^[0-9a-f-]{36}$/.test(id) })
  const promos = useQuery({ queryKey: ['site', 'shop', id, 'promo', city], queryFn: () => search({ shop: id, city, promo: true, size: '1' }) })
  const filters = {
    sort,
    page: String(page),
    ...(chosen === PROMO ? { promo: true } : chosen ? { category: chosen } : {}),
    ...(text ? { q: text } : {}),
  }
  const list = useQuery({
    queryKey: ['site', 'shop', id, 'list', city, filters],
    queryFn: () => search({ shop: id, city, ...filters }),
    placeholderData: keepPreviousData,
  })
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const alert = useMutation({
    mutationFn: () => rpc('alert_shop_reopening', { p_shop_id: id }),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['site', 'shop', id], exact: true }),
    onError: (e) => notify(e.message),
  })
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
  const go = (patch: Record<string, string>) => {
    const next = new URLSearchParams()
    for (const [k, v] of Object.entries({ produits: chosen, q: text, tri: raw, ...patch })) if (v) next.set(k, v)
    setParams(next)
  }
  const promoCount = promos.data?.total ?? 0
  const type = s.rayons.find((r) => r.slug === chosen && r.slug !== r.parent)
  const group = s.groups.find((g) => g.slug === (type?.parent ?? chosen))
  const types = group ? s.rayons.filter((r) => r.parent === group.slug) : []
  const several = types.length > 1
  const tabs = [
    { slug: '', name: 'Tout', count: s.products },
    ...(promoCount > 0 ? [{ slug: PROMO, name: 'Promotions', count: promoCount }] : []),
    ...s.groups,
  ]
  const title = text ? `« ${text} »` : chosen === PROMO ? 'Promotions' : (type?.name ?? group?.name ?? 'Tous les articles')
  const design = readDesign(s.banner_view)
  const canOpen = design?.link === 'newest' || (design?.link === 'promo' && promoCount > 0) || (design?.link === 'product' && Boolean(design.products?.[0]?.slug))
  const openBanner = () => {
    if (design?.link === 'product') void navigate(`/article/${design.products![0]!.slug}`)
    else go(design?.link === 'promo' ? { produits: PROMO, q: '', page: '' } : { produits: '', q: '', tri: '', page: '' })
  }
  const hours = openState(s.opening, s.closed_days)
  const link = s.slug ? shortLink(s.slug) : location.href
  const share = async () => {
    try {
      if (navigator.share) await navigator.share({ title: s.name, url: link })
      else {
        await navigator.clipboard.writeText(link)
        notify('Lien copié.')
      }
    } catch {
      // Partage fermé par la personne.
    }
  }
  const pages = list.data ? Math.ceil(list.data.total / list.data.size) : 0
  // Une nouvelle recherche porte sur toute la boutique ; une catégorie efface la recherche.
  const category = (slug: string, name: ReactNode, count: number, active: boolean, sub = false) => (
    <button key={(sub ? 't-' : '') + slug} type="button" className={sub ? 's-shopcat s-shopcat--sub' : 's-shopcat'} aria-pressed={active} onClick={() => go({ produits: slug, q: '', page: '' })}>
      <span>{name}</span>
      <small>{count}</small>
    </button>
  )
  return (
    <>
      <section className="s-shophead">
        {design ? (
          <button type="button" className="s-shopdesign" disabled={!canOpen} onClick={openBanner}>
            <BannerArt design={design} />
          </button>
        ) : (
          s.banner && <img className="s-shopbanner" src={imageUrl(s.banner)} alt={`Bannière de ${s.name}`} width={1200} height={400} />
        )}
        <div className="s-shophead__line">
          <ShopLogo shop={s} size={72} />
          <div className="s-shophead__text">
            <h1>
              {s.name} {s.verified && <Verified />}
            </h1>
            <div className="s-shophead__facts">
              {s.rating != null && s.reviews > 0 && (
                <button type="button" className="s-shoprate" onClick={() => setOpen('avis')} aria-label={`${decimal(s.rating)} sur 5, lire les ${plural(s.reviews, 'avis', 'avis')}`}>
                  <Star size={16} /> <b>{decimal(s.rating)}</b> <u>{plural(s.reviews, 'avis', 'avis')}</u>
                </button>
              )}
              {setting(menu, 'orders.delivery_enabled', true) && (
                <span>
                  <SiteIcon name="truck" size={18} />
                  Livré {arrivalDay(arrivalHours(menu.settings, city, s.city))} à {city}
                </span>
              )}
              {s.pickup ? (
                <span>
                  <SiteIcon name="pin" size={18} />
                  Retrait à {[s.district, s.city].filter(Boolean).join(', ')}
                </span>
              ) : (
                <span>
                  <SiteIcon name="pin" size={18} />
                  {s.city}
                </span>
              )}
              {hours && !s.paused_until && (
                <span className={hours.open ? 's-open' : undefined}>
                  <SiteIcon name="clock" size={18} />
                  {hours.label}
                </span>
              )}
              {setting(menu, 'returns.enabled', true) && (
                <span>
                  <SiteIcon name="ret" size={18} />
                  Retour pendant {s.return_days} jours
                </span>
              )}
            </div>
          </div>
          <div className="s-actions">
            <button type="button" className="s-btn s-btn--soft" onClick={() => setOpen('infos')}>
              <SiteIcon name="shop" size={18} />À propos
            </button>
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
        {s.paused_until && (
          <div className="s-paused" role="status">
            <SiteIcon name="pause" size={24} />
            <span>
              <b>En pause jusqu’au {dateTime(s.paused_until)}</b>
              {s.pause_message ?? 'Vous pouvez regarder les articles, les commandes reprennent au retour.'}
            </span>
            <button type="button" className="s-btn s-btn--dark" disabled={s.alerted || alert.isPending} onClick={() => needAccount('Pour être prévenu') && alert.mutate()}>
              <SiteIcon name={s.alerted ? 'check' : 'bell'} size={18} />
              {s.alerted ? 'Vous serez prévenu' : 'Me prévenir à la réouverture'}
            </button>
          </div>
        )}
      </section>
      <div className={tabs.length > 2 ? 's-shopbody' : 's-shopbody s-shopbody--one'}>
        {tabs.length > 2 && (
          <nav className="s-shopcats" aria-label="Catégories de la boutique">
            {tabs.map((t) => {
              const on = !text && (t.slug === '' ? !chosen : t.slug === (group?.slug ?? chosen))
              return [
                category(t.slug, t.name, t.count, on && !type),
                ...(on && several ? types.map((r) => category(r.slug, r.name, r.count, r.slug === type?.slug, true)) : []),
              ]
            })}
          </nav>
        )}
        <div className="s-shopmain">
          {several && !text && (
            <div className="s-shoptypes" role="group" aria-label={`Types : ${group!.name}`}>
              {[{ slug: group!.slug, name: 'Tous', count: group!.count }, ...types].map((r) => (
                <button key={r.slug} type="button" className="s-chip" aria-pressed={r.slug === (type?.slug ?? group!.slug)} onClick={() => go({ produits: r.slug, page: '' })}>
                  {r.name} {r.count}
                </button>
              ))}
            </div>
          )}
          <div className="s-shopbar">
            <h2 className={text ? undefined : 's-shopbar__cat'}>{title}</h2>
            <span className="s-muted">{list.data ? plural(list.data.total, 'article') : ''}</span>
            <form
              role="search"
              onSubmit={(e) => {
                e.preventDefault()
                go({ q: String(new FormData(e.currentTarget).get('q') ?? '').trim(), produits: '', page: '' })
              }}
            >
              <SiteIcon name="search" size={19} />
              <input type="search" name="q" className="s-input" aria-label={`Chercher dans ${s.name}`} placeholder={`Chercher dans ${s.name}`} defaultValue={text} key={text} />
            </form>
            <select className="s-input" aria-label="Trier les articles" value={sort} onChange={(e) => go({ tri: e.target.value === 'new' ? '' : e.target.value, page: '' })}>
              {(Object.keys(SORTS) as Sort[])
                .filter((k) => k !== 'relevance')
                .map((k) => (
                  <option key={k} value={k}>
                    {SORTS[k]}
                  </option>
                ))}
            </select>
          </div>
          {list.isError ? (
            <Failed error={list.error} retry={() => void list.refetch()} />
          ) : !list.data ? (
            <Loading cards={8} />
          ) : list.data.items.length ? (
            <div className={list.isPlaceholderData ? 'is-old' : undefined}>
              <Cards items={list.data.items} />
            </div>
          ) : (
            <p className="s-muted">{s.products ? 'Aucun article ne correspond.' : 'Pas encore d’article en vente.'}</p>
          )}
          {pages > 1 && (
            <nav aria-label="Pages" className="s-pages">
              {page > 1 && (
                <button type="button" onClick={() => go({ page: String(page - 1) })}>
                  Précédent
                </button>
              )}
              <span>
                {page} / {pages}
              </span>
              {page < pages && (
                <button type="button" onClick={() => go({ page: String(page + 1) })}>
                  Suivant
                </button>
              )}
            </nav>
          )}
        </div>
      </div>
      {open === 'avis' && (
        <Dialog title="Avis des clients" onClose={() => setOpen(null)}>
          {s.avis.map((r) => (
            <ReviewItem
              key={r.id}
              r={r}
              meta={
                <>
                  <Link to={`/article/${r.slug}`}>{r.product}</Link>, {dateOnly(r.created_at)}
                </>
              }
            />
          ))}
        </Dialog>
      )}
      {open === 'infos' && (
        <Dialog title={`À propos de ${s.name}`} onClose={() => setOpen(null)}>
          {s.description ? <RichText source={s.description} /> : <p className="s-muted">La boutique n’a pas encore de présentation.</p>}
          {s.opening && (
            <p>
              <b>Horaires</b>
              <br />
              {openSummary(s.opening)}
            </p>
          )}
          <p className="s-muted">
            {[s.district, s.city].filter(Boolean).join(', ')}. {s.verified ? 'Boutique vérifiée, sur' : 'Sur'} BurkiBuy depuis le {dateOnly(s.created_at)}.
          </p>
          {!s.is_platform && setting(menu, 'marketplace.reports_enabled', true) && (
            <button type="button" className="s-textbtn s-textbtn--muted" onClick={() => setOpen(needAccount('Signalez un problème') ? 'signaler' : null)}>
              Signaler cette boutique
            </button>
          )}
        </Dialog>
      )}
      {open === 'signaler' && <ReportDialog shopId={s.id} onClose={() => setOpen(null)} />}
    </>
  )
}
