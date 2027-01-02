import { keepReferral, MyOffersSection, useMyOffers } from '../Offers'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useState, useEffect } from 'react'
import { Link, Navigate, useNavigate, useParams, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { useSignOut } from '../../app/SignOutDialog'
import { useMyShop, useOrderCounts } from '../../boutique/api'
import { supabase } from '../../lib/supabase'
import { initialsOf } from '../../ui/format'
import { NO_PLACE, type Place, toPlace } from '../../ui/place/place'
import { PlaceFields } from '../../ui/place/PlaceFields'
import { type Address, deleteAddress, getCards, getNotices, type Loyalty, rpc, saveAddress, SiteError } from '../api'
import { OFFICIAL_SHOP, cities, setting, useAddresses, useOrders, useProfile, useSite } from '../context'
import { dateOnly, dateTime, groupOrders, isDone, isToPay, localPhone, money, type OrderRow, overallStatus, plural, stepIndex } from '../format'
import { Cards, Dialog, Empty, Failed, Loading, Notice, Photo, Section } from '../parts'
import { SiteIcon, type SiteIconName } from '../SiteIcon'
import { usePageTitle } from '../usePageTitle'
import { clientStage, getMyReturns } from '../../returns/api'
import { StatusBadge } from './OrderPage'
import { AccountSettings } from './AccountSettings'

const PAGES = {
  commandes: 'Mes commandes',
  retours: 'Retours et échanges',
  favoris: 'Favoris',
  points: 'Mes points',
  offres: 'Bons et parrainage',
  adresses: 'Mes adresses',
  reglages: 'Réglages',
  notifications: 'Notifications',
} as const
type Page = keyof typeof PAGES
const ICONS: Record<Page, SiteIconName> = { commandes: 'box', retours: 'ret', favoris: 'heart', points: 'star', offres: 'gift', adresses: 'pin', reglages: 'gear', notifications: 'bell' }

/** Anciennes pages réunies dans « Réglages » (maquette CB-10). */
const MOVED: Record<string, string> = { profil: '/compte/reglages', preferences: '/compte/reglages' }

/** Compte (maquettes CP-8 et CB-9) : les espaces de travail d'abord, puis les achats, puis les réglages. */
export function AccountPage() {
  const { page } = useParams()
  const { session, member, menu, staff, admin } = useSite()
  const { loading } = useSession()
  const [params] = useSearchParams()
  const sponsor = params.get('code')
  useEffect(() => void keepReferral(sponsor), [sponsor])
  const offers = useMyOffers().data
  const navigate = useNavigate()
  const out = useSignOut(() => navigate('/'))
  const shop = useMyShop().data
  const current = page && page in PAGES ? (page as Page) : undefined
  usePageTitle(current ? PAGES[current] : 'Mon compte')
  if (loading) return <Loading cards={2} />
  if (page && !current) return <Navigate to={MOVED[page] ?? '/compte'} replace />
  // Sans compte : les commandes passées sur cet appareil restent visibles, le reste demande un compte.
  if (!member) return <GuestAccount withOrders={Boolean(session)} />
  const entry = (p: Page, badge?: ReactNode) => (
    <Link to={`/compte/${p}`} className={p === (current ?? 'commandes') ? 'active' : undefined} aria-current={p === current ? 'page' : undefined}>
      <SiteIcon name={ICONS[p]} />
      {PAGES[p]}
      {badge}
      <SiteIcon name="chev" size={16} />
    </Link>
  )
  return (
    <div className={current ? 's-acc s-acc--sub' : 's-acc'}>
      {out.dialog}
      <aside className="s-acc__side">
        <nav aria-label="Mon compte" className="s-box s-acc__nav">
          {shop && (
            <Link to="/ma-boutique">
              <SiteIcon name="shop" />
              Ma boutique
              <ShopBadge />
              <SiteIcon name="chev" size={16} />
            </Link>
          )}
          {shop === null && admin && (
            <Link to={OFFICIAL_SHOP}>
              <SiteIcon name="shop" />
              Ma boutique
              <SiteIcon name="chev" size={16} />
            </Link>
          )}
          {staff && (
            <Link to="/console">
              <SiteIcon name="shield" />
              Console d’administration
              <TeamBadge />
              <SiteIcon name="chev" size={16} />
            </Link>
          )}
          {(shop || staff) && <hr />}
          {entry('commandes')}
          {entry('retours')}
          {entry('favoris')}
          {menu.loyalty && entry('points')}
          {offers && (offers.vouchers.length > 0 || offers.referral || offers.visits) && entry('offres')}
          {entry('adresses')}
          <hr />
          {entry('reglages')}
          {entry('notifications', <UnreadBadge />)}
          <hr />
          <button type="button" className="s-acc__out" onClick={out.ask}>
            <SiteIcon name="logout" />
            Se déconnecter
          </button>
        </nav>
      </aside>
      <div className="s-acc__main">
        {current && (
          <Link to="/compte" className="s-only-phone s-back">
            <SiteIcon name="back" size={18} />
            Mon compte
          </Link>
        )}
        {current === undefined && <Overview />}
        {current === 'commandes' && <Orders />}
        {current === 'favoris' && <Favorites />}
        {current === 'retours' && <Returns />}
        {current === 'points' && <Points />}
        {current === 'offres' && <MyOffersSection />}
        {current === 'adresses' && <Addresses />}
        {current === 'notifications' && <Notices />}
        {current === 'reglages' && <AccountSettings />}
      </div>
    </div>
  )
}

const Count = ({ n, label }: { n: number | undefined; label: string }) =>
  n ? (
    <i className="s-num" aria-label={`${n} ${label}`}>
      {n > 99 ? '99+' : n}
    </i>
  ) : null

const ShopBadge = () => <Count n={useOrderCounts().data?.counts.to_confirm} label="à confirmer" />

/** Mêmes sujets que « À traiter » dans la console Android. */
const TODO = ['unassigned', 'late_sellers', 'my_deliveries', 'to_confirm', 'sellers_to_confirm', 'proofs', 'payouts_to_send', 'to_prepare', 'ready', 'awaiting_payment', 'low_stock']
function TeamBadge() {
  const { session } = useSite()
  const n = useQuery({
    queryKey: ['site', 'team-todo', session?.user.id],
    queryFn: async () => {
      const [o, h] = await Promise.all([rpc<Record<string, unknown>>('console_overview'), rpc<Record<string, unknown>>('console_header')])
      return TODO.reduce((a, k) => a + Number(o[k] ?? 0), Number(h['returns_open'] ?? 0))
    },
    staleTime: 60_000,
  }).data
  return <Count n={n} label="à traiter" />
}

function UnreadBadge() {
  const { session } = useSite()
  const id = session?.user.id
  const n = useQuery({
    queryKey: ['site', 'notices', id, 'unread'],
    queryFn: async () => {
      const { count } = await supabase.from('notifications').select('id', { count: 'exact', head: true }).eq('user_id', id!).is('read_at', null)
      return count ?? 0
    },
    enabled: Boolean(id),
  }).data
  return <Count n={n} label="à lire" />
}

function GuestAccount({ withOrders }: { withOrders: boolean }) {
  const orders = useOrders()
  const rows = groupOrders(orders.data ?? [])
  return (
    <>
      <Empty icon="user" title="Votre compte BurkiBuy" text="Commandes, favoris, adresses et retours, sur tous vos appareils.">
        <Link to="/connexion?suite=/compte" className="s-btn">
          Se connecter
        </Link>
        <Link to="/connexion?creer=1&suite=/compte" className="s-btn s-btn--line">
          Créer un compte
        </Link>
        <Link to="/suivi" className="s-textbtn">
          Retrouver ma commande
        </Link>
      </Empty>
      {withOrders && rows.length > 0 && (
        <Section title="Commandes passées sans compte" icon="box">
          <OrderRows rows={rows} />
        </Section>
      )}
    </>
  )
}

function OrderRows({ rows }: { rows: OrderRow[] }) {
  const { notify } = useSite()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const again = useMutation({
    mutationFn: async (o: OrderRow) => {
      let added = 0
      let skipped = 0
      for (const p of o.parts) {
        const r = await rpc<{ added: number; skipped: number }>('reorder', { p_order_id: p.id })
        added += r.added
        skipped += r.skipped
      }
      if (!added) throw new SiteError('Ces articles ne sont plus en vente.')
      return skipped
    },
    onSuccess: async (skipped) => {
      await queryClient.invalidateQueries({ queryKey: ['site', 'cart'] })
      if (skipped) notify(`${plural(skipped, 'article')} indisponible${skipped > 1 ? 's' : ''}, le reste est dans votre panier.`)
      void navigate('/panier')
    },
    onError: (e) => notify(e.message),
  })
  /** Une seule action par commande, la plus utile maintenant ; le reste est dans la commande. */
  const action = (o: OrderRow) => {
    const status = overallStatus(o.statuses)
    const done = isDone(status)
    const to = `/commande/${o.id}`
    if (isToPay(o)) return <Link to={to}>Payer</Link>
    if (done && o.parts.some((p) => !p.reviewed)) return <Link to={to}>Donner mon avis</Link>
    if (done || status === 'cancelled') {
      return (
        <button type="button" disabled={again.isPending} onClick={() => again.mutate(o)}>
          Racheter
        </button>
      )
    }
    return <Link to={to}>Suivre</Link>
  }
  return (
    <div className="s-olist">
      {rows.map((o) => (
        <article key={o.id}>
          <Link to={`/commande/${o.id}`} className="s-olist__who">
            <b>{o.shops}</b>
            <small>
              {o.number}, le {dateTime(o.created_at)}
            </small>
          </Link>
          <StatusBadge status={overallStatus(o.statuses)} />
          <b className="s-olist__sum">{money(o.total)}</b>
          <span className="s-olist__act">{action(o)}</span>
        </article>
      ))}
    </div>
  )
}

const useLoyalty = (on: boolean) => useQuery({ queryKey: ['site', 'loyalty'], queryFn: () => rpc<Loyalty>('my_loyalty'), enabled: on })
const FILTERS = {
  payer: ['À payer', 'wallet', isToPay],
  preparation: ['En préparation', 'box', (o: OrderRow) => o.parts.some((p) => [0, 1].includes(stepIndex(p.status) ?? 9))],
  livraison: ['En livraison', 'truck', (o: OrderRow) => o.parts.some((p) => stepIndex(p.status) === 2)],
  noter: ['À noter', 'star', (o: OrderRow) => o.parts.some((p) => isDone(p.status) && !p.reviewed)],
} as const satisfies Record<string, readonly [string, SiteIconName, (o: OrderRow) => boolean]>
type FilterKey = keyof typeof FILTERS

/** Page d'accueil du compte : identité et points, puis les commandes (sur téléphone, leurs étapes et le menu). */
function Overview() {
  const { session, menu } = useSite()
  const profile = useProfile().data
  const orders = useOrders()
  const loyalty = useLoyalty(menu.loyalty).data
  const rows = groupOrders(orders.data ?? [])
  const name = [profile?.last_name, profile?.first_name].filter(Boolean).join(' ')
  const worth = loyalty?.config.mode === 'value' ? loyalty.balance * loyalty.config.point_value : 0
  return (
    <>
      <section className="s-me">
        <span className="s-avatar s-avatar--big">{initialsOf(name || session?.user.email)}</span>
        <div>
          <h1>{name || 'Mon compte'}</h1>
          <span>{profile?.whatsapp_e164 ? `+226 ${localPhone(profile.whatsapp_e164)}` : session?.user.email}</span>
        </div>
        {loyalty?.enabled && loyalty.balance > 0 && (
          <Link to="/compte/points" className="s-textbtn">
            {plural(loyalty.balance, 'point')}
            {worth > 0 && `, soit ${money(worth)}`}
          </Link>
        )}
      </section>
      <nav aria-label="Commandes par état" className="s-states s-states--phone">
        {(Object.keys(FILTERS) as FilterKey[]).map((k) => {
          const [label, icon, test] = FILTERS[k]
          const n = rows.filter(test).length
          return (
            <Link key={k} to={`/compte/commandes?etat=${k}`}>
              <span className="s-count-icon">
                <SiteIcon name={icon} size={24} />
                {n > 0 && <i>{n}</i>}
              </span>
              {label}
            </Link>
          )
        })}
      </nav>
      <div className="s-only-wide">
        <Orders home />
      </div>
    </>
  )
}

function Orders({ home = false }: { home?: boolean }) {
  const orders = useOrders()
  const [params] = useSearchParams()
  const navigate = useNavigate()
  const raw = params.get('etat') ?? ''
  const state = raw in FILTERS ? (raw as FilterKey) : null
  const rows = groupOrders(orders.data ?? [])
  const shown = state ? rows.filter(FILTERS[state][2]) : rows
  const tab = (key: FilterKey | null, label: string, n: number) => (
    <button key={label} type="button" aria-pressed={state === key} onClick={() => void navigate(key ? `/compte/commandes?etat=${key}` : '/compte/commandes')}>
      {label}
      {n > 0 && <i className="s-num">{n}</i>}
    </button>
  )
  return (
    <section className="s-box" aria-label="Mes commandes">
      {!home && <h1 className="s-title s-title--in">Mes commandes</h1>}
      <div className="s-otabs">
        {tab(null, 'Toutes', 0)}
        {(Object.keys(FILTERS) as FilterKey[]).map((k) => tab(k, FILTERS[k][0], rows.filter(FILTERS[k][2]).length))}
      </div>
      {orders.isPending && <p>Chargement…</p>}
      {orders.isError && <Failed error={orders.error} retry={() => void orders.refetch()} />}
      {orders.isSuccess && !shown.length && <p className="s-muted">{rows.length ? 'Aucune commande ici.' : 'Vous n’avez pas encore commandé.'}</p>}
      <OrderRows rows={shown} />
    </section>
  )
}

function Favorites() {
  const { favorites, city } = useSite()
  const ids = [...favorites]
  const q = useQuery({ queryKey: ['site', 'cards', ids, city], queryFn: () => getCards(ids, city), enabled: ids.length > 0 })
  return (
    <Section title="Favoris" icon="heart">
      {ids.length === 0 ? (
        <Empty icon="heart" title="Pas encore de favori" text="Touchez le cœur d’un article pour le garder ici.">
          <Link to="/" className="s-btn">
            Voir les articles
          </Link>
        </Empty>
      ) : q.isPending ? (
        <Loading cards={4} />
      ) : (
        <>
          <Cards items={(q.data ?? []).filter((c) => favorites.has(c.id))} />
          {q.data && q.data.length < ids.length && <p className="s-muted">{plural(ids.length - q.data.length, 'favori')} en pause ou plus en vente.</p>}
        </>
      )}
    </Section>
  )
}

function Returns() {
  const q = useQuery({ queryKey: ['site', 'returns', 'all'], queryFn: () => getMyReturns() })
  return (
    <Section title="Retours et échanges" icon="ret">
      <p className="s-muted">Une demande se fait depuis une commande livrée.</p>
      {q.isError && <Failed error={q.error} retry={() => void q.refetch()} />}
      {q.data?.length === 0 && <p>Aucune demande pour le moment.</p>}
      {q.data?.map((r) => {
        const s = clientStage(r)
        return (
          <Link key={r.id} to={`/compte/retours/${r.id}`} className="s-row s-row--link">
            <span className="s-line__pic s-line__pic--small">
              <Photo path={r.item.thumb} />
            </span>
            <span>
              <b>{r.item.name}</b>
              <small>
                {r.order_number}, {r.shop.name}, {dateOnly(r.created_at)}
              </small>
            </span>
            <span className={`s-status s-status--${s.tone}`}>{s.label}</span>
          </Link>
        )
      })}
      <Link to="/compte/commandes" className="s-btn s-btn--line">
        Mes commandes
      </Link>
    </Section>
  )
}

function Points() {
  const { menu } = useSite()
  const q = useLoyalty(menu.loyalty)
  if (!menu.loyalty) return <Navigate to="/compte" replace />
  if (q.isPending) return <Loading cards={1} />
  if (q.isError) return <Failed error={q.error} retry={() => void q.refetch()} />
  const l = q.data
  return (
    <Section title="Mes points" icon="star">
      <p className="s-big">
        {l.balance} <small>points{l.config.mode === 'value' && l.balance > 0 && `, soit ${money(l.balance * l.config.point_value)}`}</small>
      </p>
      <p className="s-muted">Vos points s’utilisent pour l’instant dans l’application Android, au moment de commander.</p>
      {l.pending.length > 0 && <h3>En attente de livraison</h3>}
      {l.pending.map((p) => (
        <div className="s-row" key={p.number}>
          <span>{p.number}</span>
          <b>+{p.points}</b>
        </div>
      ))}
      {l.history.length > 0 && <h3>Historique</h3>}
      {l.history.map((h, i) => (
        <div className="s-row" key={i}>
          <span>
            {h.label ?? 'Points'}
            <small>{dateOnly(h.created_at)}</small>
          </span>
          <b>{h.points > 0 ? `+${h.points}` : h.points}</b>
        </div>
      ))}
    </Section>
  )
}

function Addresses() {
  const { menu, session, city } = useSite()
  const queryClient = useQueryClient()
  const q = useAddresses()
  const [editing, setEditing] = useState<Partial<Address> | null>(null)
  const [spot, setSpot] = useState<Place>(NO_PLACE)
  const [town, setTown] = useState(city)
  const edit = (a: Partial<Address>) => {
    setSpot(toPlace(a))
    setTown(a.city ?? city)
    setEditing(a)
  }
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['site', 'addresses'] })
  const remove = useMutation({ mutationFn: deleteAddress, onSettled: refresh })
  const main = useMutation({ mutationFn: (id: string) => rpc('set_default_address', { p_address_id: id }), onSettled: refresh })
  const save = useMutation({
    mutationFn: async (f: FormData) => {
      const place = String(f.get('place') ?? '').trim()
      if (!place) throw new SiteError('Indiquez votre quartier et un repère.')
      await saveAddress(session!.user.id, {
        id: editing?.id,
        label: String(f.get('label') ?? ''),
        city: String(f.get('city') ?? ''),
        place,
        makeDefault: !q.data?.length,
        spot,
      })
    },
    onSuccess: async () => {
      setEditing(null)
      await refresh()
    },
  })
  const error = remove.error ?? main.error
  return (
    <Section title="Mes adresses" icon="pin">
      {error && <Notice>{error.message}</Notice>}
      {q.data?.length === 0 && <p className="s-muted">Aucune adresse enregistrée.</p>}
      {q.data?.map((a) => (
        <div key={a.id} className="s-row">
          <span>
            <b>
              {a.label}, {a.city} {a.is_default && <i className="s-badge">Principale</i>}
            </b>
            <small>{[a.district, a.landmark].filter(Boolean).join(', ')}</small>
          </span>
          <span className="s-line__acts">
            {!a.is_default && (
              <button type="button" className="s-textbtn" onClick={() => main.mutate(a.id)}>
                Principale
              </button>
            )}
            <button type="button" className="s-textbtn" onClick={() => edit(a)}>
              Modifier
            </button>
            <button type="button" className="s-textbtn" onClick={() => remove.mutate(a.id)}>
              Retirer
            </button>
          </span>
        </div>
      ))}
      <button type="button" className="s-btn s-btn--line" onClick={() => edit({})}>
        Nouvelle adresse
      </button>
      {editing && (
        <Dialog title={editing.id ? 'Modifier l’adresse' : 'Nouvelle adresse'} onClose={() => setEditing(null)}>
          <form
            className="s-stack"
            onSubmit={(e) => {
              e.preventDefault()
              save.mutate(new FormData(e.currentTarget))
            }}
          >
            <label className="s-field">
              Nom
              <input name="label" maxLength={40} placeholder="Maison, bureau" defaultValue={editing.label ?? ''} />
            </label>
            <label className="s-field">
              Ville
              <select name="city" value={town} onChange={(e) => setTown(e.target.value)}>
                {[...new Set([...(editing.city ? [editing.city] : []), ...cities(menu)])].map((c) => (
                  <option key={c}>{c}</option>
                ))}
              </select>
            </label>
            <label className="s-field">
              Quartier et repère
              <input name="place" maxLength={200} placeholder="Gounghin, près de la pharmacie" defaultValue={[editing.district, editing.landmark].filter(Boolean).join(', ')} />
            </label>
            <PlaceFields
              value={spot}
              city={town}
              position={setting(menu, 'addresses.position', false)}
              voice={setting(menu, 'addresses.voice', false)}
              onChange={setSpot}
            />
            {save.isError && <Notice>{save.error.message}</Notice>}
            <button type="submit" className="s-btn" disabled={save.isPending}>
              Enregistrer
            </button>
          </form>
        </Dialog>
      )}
    </Section>
  )
}

function Notices() {
  const { session } = useSite()
  const queryClient = useQueryClient()
  const q = useQuery({ queryKey: ['site', 'notices', session?.user.id], queryFn: () => getNotices(session!.user.id) })
  const read = useMutation({
    mutationFn: () => rpc('mark_notifications_read'),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['site', 'notices'] }),
  })
  return (
    <Section title="Notifications" icon="bell">
      {q.data?.length === 0 && <p className="s-muted">Rien de nouveau.</p>}
      {q.data?.some((n) => !n.read_at) && (
        <button type="button" className="s-textbtn" disabled={read.isPending} onClick={() => read.mutate()}>
          Tout marquer comme lu
        </button>
      )}
      {q.data?.map((n) => (
        <div key={n.id} className={n.read_at ? 's-row' : 's-row is-new'}>
          <span>
            <b>{n.title}</b>
            <span>{n.body}</span>
            <small>{dateTime(n.created_at)}</small>
          </span>
          {n.data?.route && /^\/(offre-du-jour|boutique|decouvrir|panier|profil\/(offres|points))/.test(n.data.route) ? (
            <NoticeLink route={n.data.route} />
          ) : (n.data?.order_id || n.data?.route?.startsWith('/ma-boutique')) && (
            <Link to={n.data.route?.startsWith('/ma-boutique') ? n.data.route.replace('/ma-boutique/article/', '/ma-boutique/articles/') : n.data.return_id ? `/compte/retours/${n.data.return_id}` : `/commande/${n.data.order_id}`} className="s-textbtn">
              Voir
            </Link>
          )}
        </div>
      ))}
    </Section>
  )
}

/** Écran de l'application ouvert par une notification : sa page sur le site. */
function NoticeLink({ route }: { route: string }) {
  const { city } = useSite()
  const navigate = useNavigate()
  const [path = '', query] = route.split('?')
  const open = async () => {
    const send = new URLSearchParams(query).get('rdv')
    if (send) void rpc('daily_opened', { p_id: send }).catch(() => undefined)
    const product = /^\/boutique\/produit\/([^/]+)/.exec(path)?.[1]
    if (product) {
      const [card] = await getCards([product], city).catch(() => [])
      return navigate(card ? `/article/${card.slug}${path.endsWith('/questions') ? '#questions' : ''}` : '/recherche')
    }
    const article = new URLSearchParams(query).get('article')
    if (path === '/offre-du-jour' && article) return navigate(`${path}?article=${article}`)
    return navigate(path === '/decouvrir/nouveautes' ? '/recherche?tri=new' : path === '/decouvrir/promo' ? '/recherche?promo=1' : path.startsWith('/profil/') ? path.replace('/profil', '/compte') : path)
  }
  return (
    <button type="button" className="s-textbtn" onClick={() => void open()}>
      Voir
    </button>
  )
}
