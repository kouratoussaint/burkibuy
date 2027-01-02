import { getInbox } from '../features/questions/questionsApi'
import { useQuery } from '@tanstack/react-query'
import { Fragment, Suspense, useEffect, useRef, useState } from 'react'
import { Link, Navigate, NavLink, Outlet, ScrollRestoration, useLocation, useNavigate, useOutletContext } from 'react-router'
import { useSession } from '../app/session-context'
import { useSignOut } from '../app/SignOutDialog'
import { rememberSpace } from '../app/space'
import logoUrl from '../assets/brand/logo.png'
import { supabase } from '../lib/supabase'
import { useProfile, useSite, whatsappUrl } from '../site/context'
import { dateTime } from '../site/format'
import { Dialog, Failed, Loading, Notice } from '../site/parts'
import '../site/site.css'
import { SiteIcon, type SiteIconName } from '../site/SiteIcon'
import { SiteProvider } from '../site/SiteProvider'
import { initialsOf } from '../ui/format'
import { type MyShop, useMyShop, useOrderCounts, useReturnsToAnswer } from './api'
import { openState, useOptions } from './options'
import './boutique.css'
import { Logo } from './parts'

/** « Ma boutique » : l'espace du vendeur (maquettes WEB-V-… validées le 25/12/2026). */
export function BoutiqueLayout() {
  const { session, loading } = useSession()
  const { pathname, search } = useLocation()
  const shop = useMyShop()
  const member = Boolean(session && !session.user.is_anonymous)
  if (loading) return null
  if (!member) return <Navigate to={`/connexion?suite=${encodeURIComponent(pathname + search)}`} replace />
  return (
    <SiteProvider>
      {shop.data === null ? (
        <Navigate to="/ma-boutique/ouvrir" replace />
      ) : (
        <div className="site b-app">
          <a href="#contenu" className="s-skip">
            Aller au contenu
          </a>
          {shop.data ? <Shell shop={shop.data} /> : <main className="b-main">{shop.isError ? <Failed error={shop.error} retry={() => void shop.refetch()} /> : <Loading cards={4} />}</main>}
          <ScrollRestoration />
        </div>
      )}
    </SiteProvider>
  )
}
/** Boutique du vendeur connecté, fournie par le cadre à chacune de ses pages. */
export const useShop = () => useOutletContext<MyShop>()

type NavItem = { to: string; icon: SiteIconName; label: string; short?: string; group?: string; option?: 'promos' | 'codes' }
const NAV: NavItem[] = [
  { to: '/ma-boutique', icon: 'home', label: 'Vue d’ensemble', short: 'Boutique' },
  { to: '/ma-boutique/statistiques', icon: 'chart', label: 'Statistiques' },
  { to: '/ma-boutique/articles', icon: 'tag', label: 'Mes articles', short: 'Articles', group: 'Vendre' },
  { to: '/ma-boutique/promotions', icon: 'percent', label: 'Promotions', group: 'Vendre', option: 'promos' },
  { to: '/ma-boutique/codes', icon: 'ticket', label: 'Codes de réduction', group: 'Vendre', option: 'codes' },
  { to: '/ma-boutique/banniere', icon: 'img', label: 'Ma bannière', group: 'Vendre' },
  { to: '/ma-boutique/commandes', icon: 'box', label: 'Commandes', short: 'Commandes', group: 'Clients' },
  { to: '/ma-boutique/retours', icon: 'ret', label: 'Retours', group: 'Clients' },
  { to: '/ma-boutique/avis', icon: 'star', label: 'Avis', group: 'Clients' },
  { to: '/ma-boutique/questions', icon: 'help', label: 'Questions', group: 'Clients' },
  { to: '/ma-boutique/clients', icon: 'users', label: 'Mes clients', group: 'Clients' },
  { to: '/ma-boutique/argent', icon: 'wallet', label: 'Mon argent', short: 'Argent', group: 'Gérer' },
  { to: '/ma-boutique/partager', icon: 'share', label: 'Partager', group: 'Gérer' },
  { to: '/ma-boutique/badge', icon: 'verified', label: 'Boutique vérifiée', group: 'Gérer' },
  { to: '/ma-boutique/reglages', icon: 'gear', label: 'Réglages', group: 'Gérer' },
  { to: '/ma-boutique/aide', icon: 'help', label: 'Aide', group: 'Gérer' },
]

function Shell({ shop }: { shop: MyShop }) {
  const options = useOptions().data
  const nav = NAV.filter((n) => !(n.option && options && !options.enabled[n.option]) && !(n.to.endsWith('/banniere') && shop.banner_state === 'off'))
  const questions = useQuery({ queryKey: ['questions', false, 'todo'], queryFn: () => getInbox(false, 'todo') }).data?.counts?.todo ?? 0
  const badges: Record<string, number> = {
    '/ma-boutique/questions': questions,
    '/ma-boutique/commandes': useOrderCounts().data?.counts.to_confirm ?? 0,
    '/ma-boutique/retours': useReturnsToAnswer().data?.counts.to_answer ?? 0,
    '/ma-boutique/avis': options?.unanswered ?? 0,
  }
  const state = shop.debt_blocked ? ['Bloquée', 'bad'] : shop.status === 'suspended' ? ['Suspendue', 'bad'] : options?.paused_until ? ['En pause', 'bad'] : [openState(options?.opening, options?.closed_days)?.label ?? 'Ouverte', 'ok']
  const more = badges['/ma-boutique/retours']! + badges['/ma-boutique/avis']! + questions
  const [plus, setPlus] = useState(false)
  const { pathname } = useLocation()
  useEffect(() => rememberSpace('boutique'), [])
  // Une page à validation (article, commande) a sa propre barre d'action en bas de l'écran du téléphone.
  const own = /^\/ma-boutique\/(articles|commandes|retours)\/./.test(pathname)
  return (
    <>
      <Header />
      <div className="b-body">
        <nav aria-label="Ma boutique" className="b-nav">
          <div className="b-nav__who">
            <Logo path={shop.logo_path} name={shop.name} size={42} />
            <span>
              <b>{shop.name}</b>
              <small className={`is-${state[1]}`}>{state[0]}</small>
            </span>
          </div>
          {nav.map((n, i) => (
            <Fragment key={n.to}>
              {n.group && n.group !== nav[i - 1]?.group && <small className="b-nav__group">{n.group}</small>}
              <NavLink to={n.to} end={n.to === '/ma-boutique'}>
                <SiteIcon name={n.icon} size={21} />
                <span>{n.label}</span>
                {badges[n.to] ? <i>{badges[n.to]}</i> : null}
              </NavLink>
            </Fragment>
          ))}
          <span className="s-grow" />
          <SeeShop shop={shop} />
          <WriteUs shop={shop} />
        </nav>
        <main id="contenu" className={own ? 'b-main b-main--bar' : 'b-main'}>
          {shop.status === 'suspended' && !shop.debt_blocked && (
            <Notice>
              <b>Votre boutique est suspendue.</b> Motif : {shop.suspended_reason ?? 'non précisé'}. Vos articles ne sont plus visibles des clients.
            </Notice>
          )}
          {options?.paused_until && shop.status !== 'suspended' && !pathname.startsWith('/ma-boutique/reglages') && (
            <p className="s-notice s-notice--wait b-paused" role="status">
              <span>
                <b>Boutique en pause.</b> Retour le {dateTime(options.paused_until)}. Personne ne peut commander.
              </span>
              <Link to="/ma-boutique/reglages/horaires">Rouvrir</Link>
            </p>
          )}
          <Suspense fallback={<Loading cards={4} />}>
            <Outlet context={shop} />
          </Suspense>
        </main>
      </div>
      {!own && (
        <nav aria-label="Ma boutique" className="s-bottom">
          {nav.filter((n) => n.short).map((n) => (
            <NavLink key={n.to} to={n.to} end={n.to === '/ma-boutique'}>
              <span className="s-count-icon">
                <SiteIcon name={n.icon} size={24} />
                {badges[n.to] ? <i>{badges[n.to]}</i> : null}
              </span>
              {n.short}
            </NavLink>
          ))}
          <button type="button" onClick={() => setPlus(true)}>
            <span className="s-count-icon">
              <SiteIcon name="list" size={24} />
              {more ? <i>{more}</i> : null}
            </span>
            Plus
          </button>
        </nav>
      )}
      {plus && (
        <Dialog title={shop.name} onClose={() => setPlus(false)}>
          <div className="b-plus" onClick={() => setPlus(false)}>
            {nav.filter((n) => !n.short).map((n) => (
              <Link key={n.to} to={n.to}>
                <SiteIcon name={n.icon} size={21} />
                {n.label}
                {badges[n.to] ? <i>{badges[n.to]}</i> : null}
              </Link>
            ))}
            <SeeShop shop={shop} />
            <WriteUs shop={shop} />
          </div>
        </Dialog>
      )}
    </>
  )
}
const SeeShop = ({ shop }: { shop: MyShop }) => (
  <Link to={`/boutique/${shop.id}`}>
    <SiteIcon name="eye" size={21} />
    <span>Voir ma boutique</span>
  </Link>
)
function WriteUs({ shop }: { shop: MyShop }) {
  const { menu } = useSite()
  return (
    <a href={whatsappUrl(menu, `Bonjour BurkiBuy, je suis le vendeur de la boutique « ${shop.name} ».`)} target="_blank" rel="noreferrer">
      <SiteIcon name="chat" size={21} />
      <span>Écrire à BurkiBuy</span>
    </a>
  )
}

function Header() {
  const { session, staff } = useSite()
  const navigate = useNavigate()
  const out = useSignOut(() => navigate('/'))
  const profile = useProfile().data
  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLDivElement>(null)
  const id = session?.user.id
  const unread = useQuery({
    queryKey: ['site', 'notices', id, 'unread'],
    queryFn: async () => {
      const { count } = await supabase.from('notifications').select('id', { count: 'exact', head: true }).eq('user_id', id!).is('read_at', null)
      return count ?? 0
    },
    enabled: Boolean(id),
    refetchInterval: 120_000,
  }).data
  useEffect(() => {
    if (!open) return
    const down = (e: MouseEvent) => !ref.current?.contains(e.target as Node) && setOpen(false)
    const key = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    document.addEventListener('mousedown', down)
    document.addEventListener('keydown', key)
    return () => {
      document.removeEventListener('mousedown', down)
      document.removeEventListener('keydown', key)
    }
  }, [open])
  const name = [profile?.first_name, profile?.last_name].filter(Boolean).join(' ')
  return (
    <header className="b-top">
      <Link to="/" aria-label="BurkiBuy, accueil" className="b-top__logo">
        <img src={logoUrl} alt="" height={38} />
      </Link>
      <b className="b-top__title">Ma boutique</b>
      <Link to="/" className="b-top__link" onClick={() => rememberSpace('site')}>
        <SiteIcon name="cart" />
        Acheter sur BurkiBuy
      </Link>
      <Link to="/compte/notifications" className="b-top__bell" aria-label={unread ? `Notifications, ${unread} à lire` : 'Notifications'}>
        <SiteIcon name="bell" size={24} />
        {unread ? <i>{unread > 99 ? '99+' : unread}</i> : null}
      </Link>
      {out.dialog}
      <div className="s-account" ref={ref}>
        <button type="button" className="b-top__me" aria-expanded={open} aria-label="Mon compte" onClick={() => setOpen((o) => !o)}>
          <span>{initialsOf(name || session?.user.email)}</span>
          <b>{profile?.first_name ?? 'Mon compte'}</b>
          <SiteIcon name="down" size={16} />
        </button>
        {open && (
          <div className="s-menu">
            <div className="s-menu__who">
              <span className="s-avatar">{initialsOf(name || session?.user.email)}</span>
              <span>
                <b>{name || 'Mon compte'}</b>
                <small>{session?.user.email}</small>
              </span>
            </div>
            <div className="s-menu__spaces">
              <small>Changer d’espace</small>
              <Link to="/" className="s-menu__space" onClick={() => rememberSpace('site')}>
                <SiteIcon name="cart" />
                <b>Acheter sur BurkiBuy</b>
              </Link>
              {staff && (
                <Link to="/console" className="s-menu__space">
                  <SiteIcon name="gear" />
                  <b>Console d’administration</b>
                </Link>
              )}
            </div>
            <Link to="/compte/commandes" className="s-menu__link">
              <SiteIcon name="box" />
              Mes achats
            </Link>
            <Link to="/compte/reglages" className="s-menu__link">
              <SiteIcon name="user" />
              Réglages du compte
            </Link>
            <button type="button" className="s-menu__link" onClick={() => {
                setOpen(false)
                out.ask()
              }}>
              <SiteIcon name="logout" />
              Se déconnecter
            </button>
          </div>
        )}
      </div>
    </header>
  )
}
