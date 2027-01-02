import { type FormEvent, Suspense, useEffect, useRef, useState } from 'react'
import { Link, NavLink, Outlet, ScrollRestoration, useLocation, useNavigate, useSearchParams } from 'react-router'
import logoUrl from '../assets/brand/logo.png'
import { useSignOut } from '../app/SignOutDialog'
import { PaymentLogo } from '../components/PaymentLogo'
import { LEGAL_PATHS } from '../features/legal/legalPaths'
import { initialsOf } from '../ui/format'
import { OFFICIAL_SHOP, childrenOf, cities, identity, mobileMoney, rootCategories, searchPath, setting, useProfile, useSite, whatsappUrl } from './context'
import { localPhone, money } from './format'
import { MaintenancePage, NoticeBar } from './NoticeBar'
import { maintenance, quickLabel } from './rules'
import { BrandTile, Dialog, Loading, RayonImage } from './parts'
import { PromoLabel } from './PromoLabel'
import { RayonIcon, SiteIcon, type SiteIconName } from './SiteIcon'
import { SiteProvider } from './SiteProvider'
import { useMyShop } from '../boutique/api'
import './site.css'

export function SiteLayout() {
  return (
    <SiteProvider>
      <Shell />
    </SiteProvider>
  )
}

function Shell() {
  const { pathname } = useLocation()
  const { menu, staff } = useSite()
  // L'équipe garde le site pour vérifier son travail ; les autres voient la page de maintenance.
  const closed = staff ? null : maintenance(menu.settings)
  if (closed) return <MaintenancePage {...closed} />
  return (
    <div className="site">
      <a href="#contenu" className="s-skip">
        Aller au contenu
      </a>
      <NoticeBar />
      <Header key={pathname} />
      <main id="contenu" className="s-main">
        <Suspense fallback={<Loading />}>
          <Outlet />
        </Suspense>
      </main>
      <Footer />
      <BottomNav />
      <ScrollRestoration />
    </div>
  )
}

/** Raccourcis : liens de la barre blanche (et des pastilles sur téléphone). */
function useShortcuts(): { icon: SiteIconName; label: string; to: string; hot?: boolean }[] {
  const { menu, city } = useSite()
  const budget = setting(menu, 'site.budget_price', 5000)
  const quick = quickLabel(menu.settings, city)
  return [
    { icon: 'bolt', label: 'Promo', to: searchPath({ promo: true }), hot: true },
    { icon: 'spark', label: 'Nouveautés', to: searchPath({ tri: 'new' }) },
    { icon: 'rise', label: 'Meilleures ventes', to: searchPath({ tri: 'best' }) },
    ...(menu.brands.length ? [{ icon: 'tag' as const, label: 'Marques', to: '/marques' }] : []),
    { icon: 'shop', label: 'Boutiques', to: '/boutiques' },
    { icon: 'wallet', label: `Moins de ${money(budget)}`, to: searchPath({ max: budget }) },
    ...(quick ? [{ icon: 'truck' as const, label: quick, to: searchPath({ rapide: true }) }] : []),
  ]
}

function SearchForm({ compact }: { compact?: boolean }) {
  const { menu } = useSite()
  const [params] = useSearchParams()
  const { pathname } = useLocation()
  const navigate = useNavigate()
  const here = pathname === '/recherche'
  const [q, setQ] = useState(here ? (params.get('q') ?? '') : '')
  const [cat, setCat] = useState(here ? (params.get('produits') ?? '') : '')
  const submit = (e: FormEvent) => {
    e.preventDefault()
    if (q.trim() || cat) void navigate(searchPath({ q: q.trim(), produits: cat }))
  }
  const id = compact ? 's-q-m' : 's-q'
  return (
    <form role="search" className="s-search" onSubmit={submit}>
      {!compact && (
        <select aria-label="Produits" value={cat} onChange={(e) => setCat(e.target.value)}>
          <option value="">Tous les produits</option>
          {rootCategories(menu).map((c) => (
            <option key={c.id} value={c.slug}>
              {c.name}
            </option>
          ))}
        </select>
      )}
      <label htmlFor={id} className="s-hidden">
        Rechercher
      </label>
      <input id={id} type="search" enterKeyHint="search" maxLength={100} placeholder="Article, marque ou boutique" value={q} onChange={(e) => setQ(e.target.value)} />
      <button type="submit" aria-label="Rechercher">
        <SiteIcon name="search" size={23} stroke={2.2} />
      </button>
    </form>
  )
}

function CityPicker({ onClose }: { onClose: () => void }) {
  const { menu, city, setCity } = useSite()
  return (
    <Dialog title="Où livrer ?" onClose={onClose}>
      <label className="s-field">
        Ville
        <select
          value={city}
          onChange={(e) => {
            setCity(e.target.value)
            onClose()
          }}
        >
          {cities(menu).map((c) => (
            <option key={c}>{c}</option>
          ))}
        </select>
      </label>
      <p className="s-muted">Les délais et les frais affichés suivent cette ville.</p>
    </Dialog>
  )
}

/** Lien « Vendre » : ouvrir sa boutique, ou y aller quand on en a déjà une ([mine] remplace alors le texte). */
export function SellButton({ className, children, mine }: { className?: string; children: React.ReactNode; mine?: React.ReactNode }) {
  const { menu } = useSite()
  const shop = useMyShop().data
  if (shop) {
    return (
      <Link to="/ma-boutique" className={className}>
        {mine ?? 'Ma boutique'}
      </Link>
    )
  }
  if (!setting(menu, 'marketplace.open_enabled', true)) return null
  return (
    <Link to="/ma-boutique/ouvrir" className={className}>
      {children}
    </Link>
  )
}
/** Grande tuile jaune « Vendez sur BurkiBuy » ; pour un vendeur, le raccourci vers sa boutique. */
export function SellTile({ size = 50 }: { size?: number }) {
  const shop = useMyShop().data
  const tile = (title: string, note: string, action: string) => (
    <>
      <span>
        <b>{title}</b>
        {note}
        <u>{action}</u>
      </span>
      <SiteIcon name="shop" size={size} stroke={1.4} />
    </>
  )
  return (
    <SellButton className="s-side s-side--yellow" mine={shop && tile('Ma boutique', shop.name, 'Gérer ma boutique')}>
      {tile('Vendez sur BurkiBuy', 'Ouverture gratuite', 'Ouvrir ma boutique')}
    </SellButton>
  )
}

function MegaMenu() {
  const { menu } = useSite()
  const roots = rootCategories(menu)
  const [on, setOn] = useState(roots[0]?.id)
  const current = roots.find((c) => c.id === on) ?? roots[0]
  if (!current) return null
  const subs = childrenOf(menu, current.id)
  const brands = menu.brands.filter((b) => b.categories.includes(current.id)).slice(0, 6)
  return (
    <div className="s-mega" id="s-mega">
      <nav aria-label="Produits" className="s-mega__list">
        {roots.map((c) => (
          <Link
            key={c.id}
            to={`/produits/${c.slug}`}
            className={c.id === current.id ? 'is-on' : undefined}
            onMouseEnter={() => setOn(c.id)}
            onFocus={() => setOn(c.id)}
          >
            <RayonIcon slug={c.slug} />
            <span>{c.name}</span>
            <SiteIcon name="chev" size={14} />
          </Link>
        ))}
      </nav>
      <div className="s-mega__subs">
        {subs.length > 0 ? (
          subs.map((s) => (
            <div key={s.id}>
              <Link to={`/produits/${s.slug}`} className="s-mega__title">
                {s.name}
              </Link>
              {childrenOf(menu, s.id).map((x) => (
                <Link key={x.id} to={`/produits/${x.slug}`}>
                  {x.name}
                </Link>
              ))}
            </div>
          ))
        ) : (
          <Link to={`/produits/${current.slug}`} className="s-mega__empty">
            <RayonImage rayon={current} size={120} />
            <b>{current.name}</b>
            <span>Voir les produits</span>
          </Link>
        )}
      </div>
      <div className="s-mega__side">
        {brands.length > 0 && (
          <>
            <b className="s-mega__title">Marques</b>
            <div className="s-mega__brands">
              {brands.map((b) => (
                <BrandTile key={b.slug} brand={b} count={false} />
              ))}
            </div>
          </>
        )}
        <Link to={searchPath({ produits: current.slug, promo: true })} className="s-mega__promo">
          <span>
            <b>Promotions</b>
            {current.name}
          </span>
          <RayonImage rayon={current} size={64} />
        </Link>
      </div>
    </div>
  )
}

function useCloseOutside(open: boolean, close: () => void) {
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!open) return
    const onDown = (e: MouseEvent) => {
      if (!ref.current?.contains(e.target as Node)) close()
    }
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') close()
    }
    document.addEventListener('mousedown', onDown)
    document.addEventListener('keydown', onKey)
    return () => {
      document.removeEventListener('mousedown', onDown)
      document.removeEventListener('keydown', onKey)
    }
  })
  return ref
}

/** Menu du compte selon le profil : visiteur, client ou équipe (maquette WEB-MenuSelonProfil). */
function AccountMenu() {
  const { session, member, staff, admin } = useSite()
  const profile = useProfile().data
  const shop = useMyShop().data
  const navigate = useNavigate()
  const out = useSignOut(() => navigate('/'))
  const [open, setOpen] = useState(false)
  const ref = useCloseOutside(open, () => setOpen(false))
  const name = [profile?.first_name, profile?.last_name].filter(Boolean).join(' ')
  return (
    <div className="s-account" ref={ref}>
      {out.dialog}
      <button type="button" className="s-hbtn" aria-expanded={open} onClick={() => setOpen((o) => !o)}>
        <SiteIcon name="user" size={26} />
        <span>
          <small>{member ? `Bonjour${profile?.first_name ? `, ${profile.first_name}` : ''}` : 'Se connecter'}</small>
          <b>Mon compte</b>
        </span>
        <SiteIcon name="down" size={16} />
      </button>
      {open && (
        <div className="s-menu">
          {member ? (
            <>
              <div className="s-menu__who">
                <span className="s-avatar">{initialsOf(name || session?.user.email)}</span>
                <span>
                  <b>{name || 'Mon compte'}</b>
                  <small>{session?.user.email}</small>
                </span>
              </div>
              {(staff || shop) && (
                <div className="s-menu__spaces">
                  <small>Changer d’espace</small>
                  {shop && (
                    <Link to="/ma-boutique" className="s-menu__space">
                      <SiteIcon name="shop" />
                      <span>
                        <b>Ma boutique</b>
                        <small>{shop.name}</small>
                      </span>
                    </Link>
                  )}
                  {shop === null && admin && (
                    <Link to={OFFICIAL_SHOP} className="s-menu__space">
                      <SiteIcon name="shop" />
                      <span>
                        <b>Ma boutique</b>
                        <small>BurkiBuy</small>
                      </span>
                    </Link>
                  )}
                  {staff && (
                    <Link to="/console" className="s-menu__space">
                      <SiteIcon name="gear" />
                      <b>Console d’administration</b>
                    </Link>
                  )}
                </div>
              )}
            </>
          ) : (
            <div className="s-menu__in">
              <Link to="/connexion" className="s-btn">
                Se connecter
              </Link>
              <Link to="/connexion?creer=1" className="s-btn s-btn--line">
                Créer un compte
              </Link>
            </div>
          )}
          {(
            [
              ...(member ? ([['home', 'Mon compte', '/compte'], ['box', 'Mes commandes', '/compte/commandes'], ['heart', 'Mes favoris', '/compte/favoris']] as const) : []),
              ...(member ? [] : ([['box', 'Retrouver ma commande', '/suivi']] as const)),
            ] as const
          ).map(([icon, label, to]) => (
            <Link key={to} to={to} className="s-menu__link">
              <SiteIcon name={icon} />
              {label}
            </Link>
          ))}
          {member && (
            <button
              type="button"
              className="s-menu__link"
              onClick={() => {
                setOpen(false)
                out.ask()
              }}
            >
              <SiteIcon name="logout" />
              Se déconnecter
            </button>
          )}
        </div>
      )}
    </div>
  )
}

function Header() {
  const { menu, city, cart, cartCount, favorites, member } = useSite()
  const shortcuts = useShortcuts()
  const { pathname, search } = useLocation()
  const [mega, setMega] = useState(false)
  const [picking, setPicking] = useState(false)
  const megaRef = useCloseOutside(mega, () => setMega(false))
  const who = identity(menu)
  const app = setting(menu, 'site.android_app', false) ? setting(menu, 'share.app_url', '') : ''
  const cityButton = (
    <button type="button" className="s-city" onClick={() => setPicking(true)}>
      <SiteIcon name="pin" size={16} />
      <span>
        Livrer à <b>{city}</b>
      </span>
      <SiteIcon name="down" size={14} />
    </button>
  )
  return (
    <header className="s-header">
      <div className="s-top">
        <div className="s-wrap">
          {cityButton}
          <SellButton
            mine={
              <>
                <SiteIcon name="shop" size={16} />
                Ma boutique
              </>
            }
          >
            <SiteIcon name="shop" size={16} />
            Vendre sur BurkiBuy
          </SellButton>
          {app && (
            <a href={app} target="_blank" rel="noreferrer">
              <SiteIcon name="mobile" size={16} />
              Application Android
            </a>
          )}
          <span className="s-grow" />
          <Link to="/suivi">
            <SiteIcon name="box" size={16} />
            Suivre ma commande
          </Link>
          <Link to="/aide">
            <SiteIcon name="help" size={16} />
            Aide
          </Link>
          <a href={`tel:${who.phone.replace(/\s/g, '')}`}>
            <SiteIcon name="phone" size={16} />
            {localPhone(who.phone)}
          </a>
        </div>
      </div>
      <div className="s-green">
        <div className="s-wrap">
          <div className="s-green__first">
            <Link to="/" aria-label="BurkiBuy, accueil" className="s-logo-link">
              <img src={logoUrl} alt="" height={42} />
            </Link>
            <span className="s-only-phone s-grow">{cityButton}</span>
            <Link to="/suivi" className="s-only-phone s-iconbtn s-iconbtn--light">
              <SiteIcon name="box" size={24} label="Suivre ma commande" />
            </Link>
          </div>
          <span className="s-only-wide s-search-slot">
            <SearchForm />
          </span>
          <span className="s-only-phone s-search-slot">
            <SearchForm compact />
          </span>
          <div className="s-hicons s-only-wide">
            <AccountMenu />
            <Link to="/compte/favoris" className="s-hbtn">
              <span className="s-count-icon">
                <SiteIcon name="heart" size={26} />
                {member && favorites.size > 0 && <i>{favorites.size}</i>}
              </span>
              <span>
                <small>Mes</small>
                <b>Favoris</b>
              </span>
            </Link>
            <Link to="/panier" className="s-hbtn">
              <span className="s-count-icon">
                <SiteIcon name="cart" size={26} />
                {cartCount > 0 && <i>{cartCount}</i>}
              </span>
              <span>
                <small>Panier</small>
                <b>{money(cart?.total_fcfa ?? 0)}</b>
              </span>
            </Link>
          </div>
        </div>
      </div>
      <div className="s-bar">
        <div className="s-wrap" ref={megaRef}>
          <button type="button" className="s-allbtn" aria-expanded={mega} aria-controls="s-mega" onClick={() => setMega((m) => !m)}>
            <SiteIcon name="menu" stroke={2.2} />
            <span>Tous les produits</span>
            <SiteIcon name="down" size={16} />
          </button>
          <nav aria-label="Raccourcis" className="s-links">
            {shortcuts.map((s) => (
              <Link
                key={s.label}
                to={s.to}
                className={s.hot ? 'is-hot' : undefined}
                aria-current={s.to === pathname || s.to === pathname + search ? 'page' : undefined}
              >
                {s.hot ? (
                  <PromoLabel size={17} />
                ) : (
                  <>
                    <SiteIcon name={s.icon} size={17} />
                    {s.label}
                  </>
                )}
              </Link>
            ))}
          </nav>
          {mega && <MegaMenu />}
        </div>
      </div>
      {picking && <CityPicker onClose={() => setPicking(false)} />}
    </header>
  )
}

const YEAR = new Date().getFullYear()
function Footer() {
  const { menu } = useSite()
  const who = identity(menu)
  const app = setting(menu, 'site.android_app', false) ? setting(menu, 'share.app_url', '') : ''
  const col = (title: string, links: [string, string][], extra?: React.ReactNode) => (
    <div>
      <h2>{title}</h2>
      {extra}
      {links.map(([label, to]) =>
        to.startsWith('http') ? (
          <a key={label} href={to} target="_blank" rel="noreferrer">
            {label}
          </a>
        ) : (
          <Link key={label} to={to}>
            {label}
          </Link>
        ),
      )}
    </div>
  )
  return (
    <footer className="s-footer">
      <div className="s-wrap">
        <div className="s-footer__cols">
          <div className="s-footer__brand">
            <span className="s-logo-link">
              <img src={logoUrl} alt="BurkiBuy" height={40} />
            </span>
            <b>Achetez et vendez en toute sérénité.</b>
            <span>
              {who.city}
              <br />
              {localPhone(who.phone)}
              <br />
              {who.email}
            </span>
          </div>
          {col('Acheter', [
            ['Tous les produits', '/produits'],
            ['Promo', searchPath({ promo: true })],
            ...(menu.brands.length ? ([['Marques', '/marques']] as [string, string][]) : []),
            ['Boutiques', '/boutiques'],
            ['Suivre ma commande', '/suivi'],
          ])}
          {col('Vendre', [['Conditions des vendeurs', LEGAL_PATHS.vendeurs]], <SellButton>Ouvrir ma boutique</SellButton>)}
          {col('Aide', [
            ['Centre d’aide', '/aide'],
            ['Livraison et retrait', '/aide#livraison'],
            ['Retours et échanges', '/aide#retours'],
            ['Payer par mobile money', '/aide#paiement'],
            ['Écrire à BurkiBuy', whatsappUrl(menu, 'Bonjour BurkiBuy,')],
          ])}
          {col('BurkiBuy', [
            ['Conditions d’utilisation', LEGAL_PATHS.cgu],
            ['Confidentialité', LEGAL_PATHS.confidentialite],
            ['Supprimer mon compte', LEGAL_PATHS['suppression-compte']],
          ])}
        </div>
        <div className="s-footer__pay">
          <span>Paiement</span>
          {mobileMoney(menu).map((m) => (
            <b key={m.code} className="is-logo">
              <span aria-hidden="true">
                <PaymentLogo method={m.code} size={30} />
              </span>
              {m.label}
            </b>
          ))}
          <b className="is-cash">
            <SiteIcon name="cash" />
            Espèces à la livraison
          </b>
          {app && (
            <a href={app} target="_blank" rel="noreferrer" className="s-footer__app">
              <SiteIcon name="mobile" />
              Application Android
            </a>
          )}
        </div>
        <div className="s-footer__end">
          <span>© {YEAR} BurkiBuy</span>
          <span>Développé par FasoSoft</span>
        </div>
      </div>
    </footer>
  )
}

function BottomNav() {
  const { cartCount } = useSite()
  const items: [SiteIconName, string, string][] = [
    ['home', 'Accueil', '/'],
    ['grid', 'Produits', '/produits'],
    ['cart', 'Panier', '/panier'],
    ['heart', 'Favoris', '/compte/favoris'],
    ['user', 'Compte', '/compte'],
  ]
  return (
    <nav aria-label="Navigation" className="s-bottom">
      {items.map(([icon, label, to]) => (
        <NavLink key={to} to={to} end>
          <span className="s-count-icon">
            <SiteIcon name={icon} size={24} />
            {icon === 'cart' && cartCount > 0 && <i>{cartCount}</i>}
          </span>
          {label}
        </NavLink>
      ))}
    </nav>
  )
}
