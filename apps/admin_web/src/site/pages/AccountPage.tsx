import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { Link, Navigate, NavLink, useNavigate, useParams, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { LEGAL_PATHS } from '../../features/legal/legalPaths'
import { initialsOf } from '../../ui/format'
import { type Address, deleteAddress, getCards, getNotices, type Loyalty, rpc, saveAddress, saveProfile, SiteError } from '../api'
import { cities, setting, useAddresses, useOrders, useProfile, useSite } from '../context'
import { dateOnly, dateTime, groupOrders, isDone, isToPay, localPhone, money, type OrderRow, overallStatus, plural, stepIndex, toE164 } from '../format'
import { Cards, Dialog, Empty, Failed, Loading, Notice, Photo, Section } from '../parts'
import { SiteIcon, type SiteIconName } from '../SiteIcon'
import { SellTile } from '../SiteLayout'
import { usePageTitle } from '../usePageTitle'
import { clientStage, getMyReturns } from '../../returns/api'
import { StatusBadge } from './OrderPage'
import { PreferencesPage } from './PreferencesPage'

const PAGES = {
  commandes: 'Mes commandes',
  favoris: 'Mes favoris',
  retours: 'Retours et échanges',
  points: 'Mes points',
  adresses: 'Mes adresses',
  notifications: 'Notifications',
  profil: 'Mon profil',
  preferences: 'Mes préférences',
} as const
type Page = keyof typeof PAGES
const ICONS: Record<Page, SiteIconName> = { commandes: 'box', favoris: 'heart', retours: 'ret', points: 'star', adresses: 'pin', notifications: 'bell', profil: 'user', preferences: 'gear' }

export function AccountPage() {
  const { page } = useParams()
  const { session, member, menu } = useSite()
  const { signOut, loading } = useSession()
  const navigate = useNavigate()
  const current = page && page in PAGES ? (page as Page) : undefined
  usePageTitle(current ? PAGES[current] : 'Mon compte')
  if (loading) return <Loading cards={2} />
  if (page && !current) return <Navigate to="/compte" replace />
  // Sans compte : les commandes passées sur cet appareil restent visibles, le reste demande un compte.
  if (!member) return <GuestAccount withOrders={Boolean(session)} />
  const list = (Object.keys(PAGES) as Page[]).filter((p) => p !== 'preferences' && (p !== 'points' || menu.loyalty))
  const out = () => void signOut().then(() => navigate('/'))
  return (
    <div className={current ? 's-acc s-acc--sub' : 's-acc'}>
      <aside className="s-acc__side">
        <nav aria-label="Mon compte" className="s-box s-acc__nav">
          <NavLink to="/compte" end>
            <SiteIcon name="home" />
            Mon compte
          </NavLink>
          {list.map((p) => (
            <NavLink key={p} to={`/compte/${p}`}>
              <SiteIcon name={ICONS[p]} />
              {PAGES[p]}
              <SiteIcon name="chev" size={16} />
            </NavLink>
          ))}
          <button type="button" onClick={out}>
            <SiteIcon name="logout" />
            Se déconnecter
          </button>
        </nav>
        <SellTile />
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
        {current === 'adresses' && <Addresses />}
        {current === 'notifications' && <Notices />}
        {current === 'profil' && <ProfileForm />}
        {current === 'preferences' && <PreferencesPage />}
      </div>
    </div>
  )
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
  const { notify, menu } = useSite()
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
  return (
    <div className="s-orders">
      {rows.map((o) => {
        const status = overallStatus(o.statuses)
        const done = isDone(status)
        return (
          <article key={o.id}>
            <span className="s-orders__pics">
              {o.thumbs.map((t) => (
                <span key={t}>
                  <Photo path={t} />
                </span>
              ))}
            </span>
            <div>
              <b>{o.number}</b>
              <span>{o.shops}</span>
              <small>{dateTime(o.created_at)}</small>
            </div>
            <div className="s-orders__end">
              <StatusBadge status={status} />
              <b>{money(o.total)}</b>
            </div>
            <div className="s-line__acts">
              <Link to={`/commande/${o.id}`} className="s-textbtn">
                Voir la commande
              </Link>
              {done && o.parts.some((p) => !p.reviewed) && (
                <Link to={`/commande/${o.id}`} className="s-textbtn">
                  Donner mon avis
                </Link>
              )}
              {done && setting(menu, 'returns.enabled', true) && (
                <Link to={`/commande/${o.id}`} className="s-textbtn">
                  Demander un retour
                </Link>
              )}
              {(done || status === 'cancelled') && (
                <button type="button" className="s-textbtn" disabled={again.isPending} onClick={() => again.mutate(o)}>
                  Racheter
                </button>
              )}
            </div>
          </article>
        )
      })}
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

function Overview() {
  const { session, menu, city, favorites } = useSite()
  const profile = useProfile().data
  const orders = useOrders()
  const loyalty = useLoyalty(menu.loyalty).data
  const rows = groupOrders(orders.data ?? [])
  const ids = [...favorites]
  const favs = useQuery({ queryKey: ['site', 'cards', ids, city], queryFn: () => getCards(ids, city), enabled: ids.length > 0 })
  const cheaper = (favs.data ?? []).filter((c) => c.on_promo && c.in_stock).slice(0, 4)
  const name = [profile?.first_name, profile?.last_name].filter(Boolean).join(' ')
  const worth = loyalty?.config.mode === 'value' ? loyalty.balance * loyalty.config.point_value : 0
  return (
    <>
      <section className="s-hello">
        <span className="s-avatar s-avatar--big">{initialsOf(name || session?.user.email)}</span>
        <div>
          <h1>Bonjour{profile?.first_name && `, ${profile.first_name}`}</h1>
          <span>{session?.user.email}</span>
        </div>
        {loyalty?.enabled && (
          <Link to="/compte/points">
            <span>
              Mes points
              <b>{loyalty.balance}</b>
              {worth > 0 && <small>soit {money(worth)}</small>}
            </span>
            <u>Voir</u>
          </Link>
        )}
      </section>
      <nav aria-label="Commandes par état" className="s-states">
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
        <Link to="/compte/retours">
          <SiteIcon name="ret" size={24} />
          Retours
        </Link>
      </nav>
      <Section title="Dernières commandes" icon="box" to="/compte/commandes" more="Toutes mes commandes">
        {orders.isPending && <p>Chargement…</p>}
        {orders.isSuccess && !rows.length && <p className="s-muted">Vous n’avez pas encore commandé.</p>}
        <OrderRows rows={rows.slice(0, 3)} />
      </Section>
      {cheaper.length > 0 && (
        <Section title="Mes favoris en baisse de prix" icon="heart" to="/compte/favoris" more="Tous mes favoris">
          <Cards items={cheaper} />
        </Section>
      )}
    </>
  )
}

function Orders() {
  const orders = useOrders()
  const [params] = useSearchParams()
  const navigate = useNavigate()
  const raw = params.get('etat') ?? ''
  const state = raw in FILTERS ? (raw as FilterKey) : null
  const rows = groupOrders(orders.data ?? [])
  const shown = state ? rows.filter(FILTERS[state][2]) : rows
  return (
    <Section title="Mes commandes" icon="box">
      <div className="s-chips">
        <button type="button" className="s-chip" aria-pressed={!state} onClick={() => void navigate('/compte/commandes')}>
          Toutes {rows.length}
        </button>
        {(Object.keys(FILTERS) as FilterKey[]).map((k) => (
          <button key={k} type="button" className="s-chip" aria-pressed={state === k} onClick={() => void navigate(`/compte/commandes?etat=${k}`)}>
            {FILTERS[k][0]} {rows.filter(FILTERS[k][2]).length}
          </button>
        ))}
      </div>
      {orders.isPending && <p>Chargement…</p>}
      {orders.isError && <Failed error={orders.error} retry={() => void orders.refetch()} />}
      {orders.isSuccess && !shown.length && <p className="s-muted">Aucune commande ici.</p>}
      <OrderRows rows={shown} />
    </Section>
  )
}

function Favorites() {
  const { favorites, city } = useSite()
  const ids = [...favorites]
  const q = useQuery({ queryKey: ['site', 'cards', ids, city], queryFn: () => getCards(ids, city), enabled: ids.length > 0 })
  return (
    <Section title="Mes favoris" icon="heart">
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
            <button type="button" className="s-textbtn" onClick={() => setEditing(a)}>
              Modifier
            </button>
            <button type="button" className="s-textbtn" onClick={() => remove.mutate(a.id)}>
              Retirer
            </button>
          </span>
        </div>
      ))}
      <button type="button" className="s-btn s-btn--line" onClick={() => setEditing({})}>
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
              <select name="city" defaultValue={editing.city ?? city}>
                {[...new Set([...(editing.city ? [editing.city] : []), ...cities(menu)])].map((c) => (
                  <option key={c}>{c}</option>
                ))}
              </select>
            </label>
            <label className="s-field">
              Quartier et repère
              <input name="place" maxLength={200} placeholder="Gounghin, près de la pharmacie" defaultValue={[editing.district, editing.landmark].filter(Boolean).join(', ')} />
            </label>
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
          {(n.data?.order_id || n.data?.route?.startsWith('/ma-boutique')) && (
            <Link to={n.data.route?.startsWith('/ma-boutique') ? n.data.route : n.data.return_id ? `/compte/retours/${n.data.return_id}` : `/commande/${n.data.order_id}`} className="s-textbtn">
              Voir
            </Link>
          )}
        </div>
      ))}
    </Section>
  )
}

function ProfileForm() {
  const { session, notify } = useSite()
  const queryClient = useQueryClient()
  const q = useProfile()
  const save = useMutation({
    mutationFn: async (f: FormData) => {
      const phone = toE164(String(f.get('phone') ?? ''))
      if (!phone) throw new SiteError('Numéro WhatsApp : saisissez les 8 chiffres.')
      const text = (k: string) => String(f.get(k) ?? '').trim() || null
      await saveProfile(session!.user.id, { first_name: text('first'), last_name: text('last'), whatsapp_e164: phone, gender: f.get('gender') === 'female' ? 'female' : f.get('gender') === 'male' ? 'male' : null })
    },
    onSuccess: async () => {
      notify('Profil enregistré.')
      await queryClient.invalidateQueries({ queryKey: ['site', 'profile'] })
    },
  })
  if (q.isPending) return <Loading cards={1} />
  return (
    <Section title="Mon profil" icon="user">
      <form
        className="s-stack s-narrow"
        onSubmit={(e) => {
          e.preventDefault()
          save.mutate(new FormData(e.currentTarget))
        }}
      >
        <label className="s-field">
          Nom
          <input name="last" autoComplete="family-name" maxLength={60} defaultValue={q.data?.last_name ?? ''} />
        </label>
        <label className="s-field">
          Prénom
          <input name="first" autoComplete="given-name" maxLength={60} defaultValue={q.data?.first_name ?? ''} />
        </label>
        <label className="s-field">
          Numéro WhatsApp
          <input name="phone" type="tel" autoComplete="tel-national" placeholder="70 00 00 00" defaultValue={localPhone(q.data?.whatsapp_e164)} />
        </label>
        <fieldset className="s-pays s-pays--three">
          <legend>Sexe (facultatif)</legend>
          {(
            [
              ['female', 'Femme'],
              ['male', 'Homme'],
              ['', 'Ne pas préciser'],
            ] as const
          ).map(([v, label]) => (
            <label key={v}>
              <input type="radio" name="gender" value={v} defaultChecked={(q.data?.gender ?? '') === v} />
              {label}
            </label>
          ))}
          <small className="s-muted">Sert seulement à nos statistiques, jamais montré aux vendeurs ni aux autres clients.</small>
        </fieldset>
        <p>
          <small className="s-muted">Adresse e-mail</small>
          <br />
          {session?.user.email}
        </p>
        {save.isError && <Notice>{save.error.message}</Notice>}
        <button type="submit" className="s-btn" disabled={save.isPending}>
          Enregistrer
        </button>
      </form>
      <Link to="/compte/preferences" className="s-row s-golink">
        <span>
          <b>Mes préférences</b>
          <small>Paiement, ville, adresse, notifications</small>
        </span>
        <SiteIcon name="chev" size={18} />
      </Link>
      <Link to={LEGAL_PATHS['suppression-compte']} className="s-textbtn s-textbtn--muted">
        Supprimer mon compte
      </Link>
    </Section>
  )
}
