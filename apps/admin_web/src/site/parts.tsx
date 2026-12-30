import { Fragment, type ReactNode, useEffect, useId, useRef, useState } from 'react'
import { usePeekHold } from '../features/peek/usePeekHold'
import { Link } from 'react-router'
import { initialsOf } from '../ui/format'
import { type Brand, type Card, type Category, imageUrl, type ShopCardData } from './api'
import { searchPath, useSite } from './context'
import { arrivalDay, decimal, discountPercent, money, plural } from './format'
import { SiteIcon, type SiteIconName } from './SiteIcon'

const DRAWINGS = import.meta.glob<string>('./rayons/*.svg', { eager: true, query: '?url', import: 'default' })

/** Image d'un rayon : celle de la console si elle existe, sinon le dessin d'origine, sinon une étiquette. */
export function RayonImage({ rayon, size = 68 }: { rayon: Pick<Category, 'slug'> & { image_path?: string | null }; size?: number }) {
  const src = rayon.image_path ? imageUrl(rayon.image_path) : DRAWINGS[`./rayons/${rayon.slug}.svg`]
  return src ? (
    <img src={src} alt="" width={size} height={size} className="s-rayon-img" />
  ) : (
    <span className="s-rayon-img s-rayon-img--none" style={{ width: size, height: size }}>
      <SiteIcon name="tag" size={size * 0.45} />
    </span>
  )
}

/** Types de produits : vignettes pour ceux qui ont une image, textes courts pour les autres. */
export function TypeLinks({ types, page }: { types: Category[]; page?: boolean }) {
  const link = (s: Category, picture: boolean) => (
    <Link key={s.id} to={`/produits/${s.slug}`}>
      {picture && <RayonImage rayon={s} size={page ? 70 : 56} />}
      {s.name}
    </Link>
  )
  const pictures = types.filter((s) => s.image_path)
  const texts = types.filter((s) => !s.image_path)
  return (
    <nav aria-label="Types de produits" className="s-types">
      {pictures.length > 0 && <div className={page ? 's-subs s-subs--page' : 's-subs'}>{pictures.map((s) => link(s, true))}</div>}
      {texts.length > 0 && <div className="s-subs s-subs--text">{texts.map((s) => link(s, false))}</div>}
    </nav>
  )
}

export function Photo({ path, alt = '', eager }: { path: string | null | undefined; alt?: string; eager?: boolean }) {
  return path ? (
    <img src={imageUrl(path)} alt={alt} loading={eager ? 'eager' : 'lazy'} decoding="async" className="s-photo" />
  ) : (
    <span className="s-photo s-photo--none" role={alt ? 'img' : undefined} aria-label={alt || undefined}>
      <SiteIcon name="img" size={32} />
    </span>
  )
}

const STAR = 'M12 3l2.7 5.6 6.1.8-4.5 4.3 1.1 6.1L12 17l-5.4 2.8 1.1-6.1L3.2 9.4l6.1-.8z'
export function Star({ on = true, size = 14 }: { on?: boolean; size?: number }) {
  return (
    <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" className="s-star">
      <path d={STAR} fill={on ? '#D97706' : 'none'} stroke="#D97706" strokeWidth={on ? 0 : 1.8} />
    </svg>
  )
}
export function Stars({ value, size = 16 }: { value: number; size?: number }) {
  return (
    <span className="s-stars" role="img" aria-label={`${decimal(value)} sur 5`}>
      {[1, 2, 3, 4, 5].map((n) => (
        <Star key={n} on={n <= Math.round(value)} size={size} />
      ))}
    </span>
  )
}
export function Rating({ value, count, big }: { value: number | null; count: number; big?: boolean }) {
  if (value == null || count === 0) return <span className="s-rate s-muted">Pas encore d’avis</span>
  return (
    <span className={big ? 's-rate s-rate--big' : 's-rate'} aria-label={`${decimal(value)} sur 5, ${plural(count, 'avis', 'avis')}`}>
      <Star /> <b>{decimal(value)}</b> ({count})
    </span>
  )
}

/** Note et ventes d'un article : étoiles vides sans avis ; [reviews] : avec le nombre d'avis ; ventes null = masquées (réglage). */
export function Score({ rating, reviews, sold, big }: { rating: number | null; reviews?: number; sold: number | null; big?: boolean }) {
  return (
    <span className={big ? 's-rate s-rate--big' : 's-rate'}>
      {rating == null ? (
        <span className="s-stars" role="img" aria-label="Pas encore noté">
          {[1, 2, 3, 4, 5].map((n) => (
            <Star key={n} on={false} size={big ? 17 : 11} />
          ))}
        </span>
      ) : (
        <>
          {big ? <Stars value={rating} size={17} /> : <Star />}
          <b>{decimal(rating)}</b>
        </>
      )}
      {big && <span>{reviews ? plural(reviews, 'avis', 'avis') : 'Aucun avis'}</span>}
      {!big && reviews ? <span>({reviews})</span> : null}
      {sold != null && <span className="s-sold">{plural(sold, 'vendu')}</span>}
    </span>
  )
}

/**
 * Carte d'un article, peu haute (demande du 25/12/2026 à 22:19) : photo 4/3 avec le cœur et le panier dessus,
 * marque et nom ensemble, prix sur une ligne, note, ventes et livraison sur la même ligne ; livraison du jour et
 * « Épuisé » sur la photo. [rank] : place au classement.
 */
/** [plain] : accueil, sans cœur ni panier sur la photo (B59) ni nombre d'avis (B61). */
export function ProductCard({ card, rank, plain }: { card: Card; rank?: number; plain?: boolean }) {
  const { favorites, toggleFavorite, quickAdd, adding } = useSite()
  const off = discountPercent(card.price, card.regular)
  const fav = favorites.has(card.id)
  const day = arrivalDay(card.lead_hours)
  const when = day.charAt(0).toUpperCase() + day.slice(1)
  const sold = card.ends_at ? card.sold_percent : null
  const hold = usePeekHold('product', card.id)
  return (
    <article className="s-card" onContextMenu={hold.onContextMenu}>
      {hold.card}
      <div className="s-card__pic">
        <Photo path={card.thumb} />
        {rank ? <span className="s-rank">{rank}</span> : off > 0 && <span className="s-off">−{off} %</span>}
        {!plain && (
        <button
          type="button"
          className="s-round s-card__fav"
          aria-pressed={fav}
          aria-label={fav ? `Retirer ${card.name} des favoris` : `Ajouter ${card.name} aux favoris`}
          onClick={() => toggleFavorite(card)}
        >
          <span className={fav ? 'is-on' : undefined}>
            <SiteIcon name="heart" size={18} />
          </span>
        </button>
        )}
        {!plain && card.in_stock && (
          <button
            type="button"
            className="s-round s-card__add"
            disabled={adding === card.id}
            aria-label={card.variant_id ? `Ajouter ${card.name} au panier` : `Choisir les options de ${card.name}`}
            onClick={() => quickAdd(card)}
          >
            <span>
              <SiteIcon name="cart" size={18} />
            </span>
          </button>
        )}
        {!card.in_stock ? (
          <span className="s-onpic s-ship--out">Épuisé</span>
        ) : (
          card.today && (
            <span className="s-onpic s-ship--today">
              <span className="s-hidden">Livré </span>
              <SiteIcon name="truck" size={14} />
              {when}
            </span>
          )
        )}
        {sold != null && <i className="s-soldbar" style={{ width: `${sold}%` }} />}
      </div>
      <Link to={`/article/${card.slug}`} className="s-card__name">
        {card.brand && <b>{card.brand} </b>}
        {card.name}
      </Link>
      <div className="s-card__price">
        {card.varies && <span className="s-muted">Dès </span>}
        <b className={off > 0 ? 'is-promo' : undefined}>{money(card.price)}</b>
        {off > 0 && <s>{money(card.regular)}</s>}
      </div>
      <div className="s-card__meta">
        <Score rating={card.rating} reviews={plain ? undefined : card.reviews} sold={card.sold} />
        {sold != null && sold > 75 ? (
          <span className="s-soldtext">Bientôt épuisé</span>
        ) : (
          card.in_stock &&
          !card.today && (
            <span className="s-ship">
              <span className="s-hidden">Livré </span>
              <SiteIcon name="truck" size={14} />
              {when}
            </span>
          )
        )}
      </div>
    </article>
  )
}

/** Grille d'articles ; sur téléphone, [row] la fait défiler sur le côté. */
export function Cards({ items, ranked, row, small, plain }: { items: Card[]; ranked?: boolean; row?: boolean; small?: boolean; plain?: boolean }) {
  return (
    <div className={`s-grid${row ? ' s-grid--row' : ''}${small ? ' s-grid--small' : ''}`}>
      {items.map((c, i) => (
        <ProductCard key={c.id} card={c} rank={ranked ? i + 1 : undefined} plain={plain} />
      ))}
    </div>
  )
}

export function Section({
  title,
  icon,
  to,
  more = 'Tout voir',
  children,
  id,
}: {
  title: string
  icon?: SiteIconName
  to?: string
  more?: string
  children: ReactNode
  id?: string
}) {
  return (
    <section className="s-box" id={id}>
      <div className="s-box__head">
        {icon && <SiteIcon name={icon} size={22} />}
        <h2>{title}</h2>
        {to && (
          <Link to={to} className="s-more">
            {more}
            <SiteIcon name="chev" size={16} />
          </Link>
        )}
      </div>
      {children}
    </section>
  )
}

export function BrandLogo({ brand }: { brand: Pick<Brand, 'name' | 'logo_path'> }) {
  return brand.logo_path ? <img src={imageUrl(brand.logo_path)} alt={brand.name} className="s-brand__logo" loading="lazy" /> : <b>{brand.name}</b>
}
export function BrandTile({ brand, count = true }: { brand: Brand; count?: boolean }) {
  return (
    <Link to={searchPath({ marque: brand.slug })} className="s-brand">
      <BrandLogo brand={brand} />
      {count && <span>{plural(brand.count, 'article')}</span>}
    </Link>
  )
}

export function ShopLogo({ shop, size = 48 }: { shop: { name: string; logo_path: string | null }; size?: number }) {
  return shop.logo_path ? (
    <img src={imageUrl(shop.logo_path)} alt="" width={size} height={size} className="s-logo" />
  ) : (
    <span className="s-logo" style={{ width: size, height: size, fontSize: size * 0.34 }} aria-hidden="true">
      {shop.name === 'BurkiBuy' ? 'BB' : initialsOf(shop.name)}
    </span>
  )
}
export const Verified = () => (
  <span className="s-verified">
    <SiteIcon name="verified" size={17} stroke={2} label="Boutique vérifiée" />
  </span>
)
export function ShopTile({ shop }: { shop: ShopCardData }) {
  const hold = usePeekHold('shop', shop.id)
  return (
    <>
    {hold.card}
    <Link to={`/boutique/${shop.id}`} className="s-shop" onContextMenu={hold.onContextMenu}>
      <span className="s-shop__top">
        <ShopLogo shop={shop} />
        <span>
          <b>
            {shop.name} {shop.verified && <Verified />}
          </b>
          <small>
            {shop.city}, {plural(shop.products, 'article')}
          </small>
        </span>
      </span>
      <span className="s-shop__pics">
        {shop.thumbs.map((t) => (
          <span key={t}>
            <Photo path={t} />
          </span>
        ))}
      </span>
      <span className="s-shop__foot">
        <Rating value={shop.rating} count={shop.reviews} />
        <b>Voir la boutique</b>
      </span>
    </Link>
    </>
  )
}

export function Crumbs({ items }: { items: { label: string; to?: string }[] }) {
  return (
    <nav aria-label="Vous êtes ici" className="s-crumbs">
      {items.map((c, i) => (
        <Fragment key={c.label + i}>
          {i > 0 && <span aria-hidden="true">/</span>}
          {c.to ? <Link to={c.to}>{c.label}</Link> : <span aria-current="page">{c.label}</span>}
        </Fragment>
      ))}
    </nav>
  )
}

/** Compte à rebours jusqu'à [until] ; rien quand il est passé. */
export function Countdown({ until }: { until: string }) {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 1000)
    return () => clearInterval(t)
  }, [])
  const s = Math.max(0, Math.floor((new Date(until).getTime() - now) / 1000))
  if (s === 0) return null
  const days = Math.floor(s / 86_400)
  const two = (n: number) => String(n).padStart(2, '0')
  return (
    <span className="s-count" role="timer">
      Finit dans {days > 0 && <b>{days} j</b>}
      <b>{two(Math.floor((s % 86_400) / 3600))}</b>:<b>{two(Math.floor((s % 3600) / 60))}</b>:<b>{two(s % 60)}</b>
    </span>
  )
}

export function Dialog({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
  const id = useId()
  const ref = useRef<HTMLDivElement>(null)
  const close = useRef(onClose)
  useEffect(() => {
    close.current = onClose
  })
  useEffect(() => {
    const before = document.activeElement as HTMLElement | null
    ref.current?.focus()
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') close.current()
    }
    document.addEventListener('keydown', onKey)
    return () => {
      document.removeEventListener('keydown', onKey)
      before?.focus?.()
    }
  }, [])
  return (
    <div className="s-dialog" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div role="dialog" aria-modal="true" aria-labelledby={id} tabIndex={-1} ref={ref} className="s-dialog__box">
        <div className="s-dialog__head">
          <h2 id={id}>{title}</h2>
          <button type="button" className="s-iconbtn" onClick={onClose}>
            <SiteIcon name="x" label="Fermer" />
          </button>
        </div>
        {children}
      </div>
    </div>
  )
}

export function Qty({ value, max, onChange, disabled, label }: { value: number; max?: number; onChange: (n: number) => void; disabled?: boolean; label: string }) {
  return (
    <span className="s-qty" role="group" aria-label={label}>
      <button type="button" aria-label="Moins" disabled={disabled || value <= 1} onClick={() => onChange(value - 1)}>
        <SiteIcon name="minus" size={16} />
      </button>
      <output>{value}</output>
      <button type="button" aria-label="Plus" disabled={disabled || (max != null && value >= max)} onClick={() => onChange(value + 1)}>
        <SiteIcon name="plus" size={16} />
      </button>
    </span>
  )
}

export function Notice({ kind = 'error', children }: { kind?: 'error' | 'ok' | 'wait' | 'info'; children: ReactNode }) {
  return (
    <p className={`s-notice s-notice--${kind}`} role={kind === 'error' ? 'alert' : 'status'}>
      {children}
    </p>
  )
}
export function Empty({ icon, title, text, children }: { icon: SiteIconName; title: string; text?: string; children?: ReactNode }) {
  return (
    <div className="s-empty">
      <span>
        <SiteIcon name={icon} size={30} />
      </span>
      <h2>{title}</h2>
      {text && <p>{text}</p>}
      {children}
    </div>
  )
}
export function Loading({ cards = 6 }: { cards?: number }) {
  return (
    <div className="s-grid" aria-busy="true" aria-label="Chargement">
      {Array.from({ length: cards }, (_, i) => (
        <div key={i} className="s-skeleton" />
      ))}
    </div>
  )
}
/** Erreur de chargement, avec un nouvel essai. */
export function Failed({ error, retry }: { error: Error; retry: () => void }) {
  return (
    <Empty icon="clock" title="Page indisponible" text={error.message}>
      <button type="button" className="s-btn" onClick={retry}>
        Réessayer
      </button>
    </Empty>
  )
}
