import { BannerArt } from '../../banners/BannerArt'
import { type Design, readDesign } from '../../banners/design'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useState } from 'react'
import { Link } from 'react-router'
import { useSession } from '../../app/session-context'
import { Icon } from '../../ui/Icon'
import { LoadError } from '../../ui/LoadError'
import { SettingRow, Toggle, UnitInput } from '../../ui/SettingRow'
import { dateOnly, dateTime, money } from '../../ui/format'
import { ConfirmDialog, IconAction } from '../../ui/list/List'
import { Block, Info, type Tab, Tabs, Window } from '../../ui/list/Window'
import { Chip, Pill } from '../../ui/ui'
import { listProducts, type ProductFilter, publicUrl } from '../catalog/api'
import { listOrders, STATUS_LABELS, statusTone } from '../orders/ordersApi'
import { listReviews, stars } from '../reviews/reviewsApi'
import { historyLine } from './shopHistory'
import { ShopState } from './ShopState'
import {
  commissionLabel,
  fetchShopSheet,
  parseRate,
  rateLabel,
  remindShop,
  removeShopBanner,
  setCommission,
  setShopCarrier,
  setShopCod,
  setShopSuspended,
  SHEET_PERIODS,
  type SheetPeriod,
  type Shop,
  type ShopSheet,
  withdrawProduct,
} from './shopsApi'
import { StatementList } from './statements'

type TabId = 'resume' | 'articles' | 'commandes' | 'argent' | 'avis' | 'historique' | 'reglages'
const plural = (n: number, one: string, many: string) => `${n} ${n > 1 ? many : one}`
const waLink = (phone: string) => `https://wa.me/${phone.replace(/\D/g, '')}`
const ago = (iso: string, now: number) => {
  const min = Math.max(0, Math.round((now - Date.parse(iso)) / 60_000))
  return min < 60 ? `${min} min` : min < 1440 ? `${Math.floor(min / 60)} h` : plural(Math.floor(min / 1440), 'jour', 'jours')
}
const duration = (min: number) => (min < 60 ? `${min} min` : `${Math.floor(min / 60)} h${min % 60 ? ` ${min % 60}` : ''}`)

function ErrorLine({ error }: { error: Error | null }) {
  return error ? (
    <p className="mm-banner mm-banner--error" role="alert">
      {error.message}
    </p>
  ) : null
}

/** Une boutique, en fenêtre par-dessus la liste (lot 3, maquettes L3-4 à L3-6). */
export function ShopWindow({ shop, general, onClose }: { shop: Shop; general: number | null; onClose: () => void }) {
  const { permissions } = useSession()
  const [tab, setTab] = useState<TabId>('resume')
  const [period, setPeriod] = useState<SheetPeriod>('30d')
  const q = useQuery({
    queryKey: ['shops', 'sheet', shop.id, period],
    queryFn: () => fetchShopSheet(shop.id, period),
    // Autre période de la même boutique : la fiche reste affichée pendant le chargement (jamais celle d'une autre boutique).
    placeholderData: (prev, prevQuery) => (prevQuery?.queryKey[2] === shop.id ? prev : undefined),
  })
  const s = q.data
  const tabs: Tab<TabId>[] = [
    { id: 'resume', label: 'Résumé' },
    { id: 'articles', label: 'Articles', count: s?.counts?.products ?? shop.products_online },
    ...(permissions.has('orders.read') ? [{ id: 'commandes' as const, label: 'Commandes', count: s?.counts?.orders }] : []),
    ...(shop.is_platform ? [] : [{ id: 'argent' as const, label: 'Argent' }]),
    ...(permissions.has('catalog.manage') ? [{ id: 'avis' as const, label: 'Avis', count: s?.counts?.reviews }] : []),
    { id: 'historique', label: 'Historique' },
    ...(shop.status === 'closed' ? [] : [{ id: 'reglages' as const, label: 'Réglages' }]),
  ]
  const owner = shop.is_platform ? 'Boutique de la plateforme' : (shop.owner_name ?? 'Propriétaire sans nom')
  return (
    <Window
      title={`Boutique ${shop.name}`}
      onClose={onClose}
      head={
        <>
          {shop.logo_path ? (
            <img className="wn-head__logo" src={publicUrl(shop.logo_path)} alt="" />
          ) : (
            <span className="wn-head__logo pm-ib pm-ib--ok" aria-hidden="true">
              <Icon name="shop" size={28} />
            </span>
          )}
          <div className="wn-head__text">
            <h2>
              {shop.name}
              {shop.verified && <Pill tone="ok">Vérifiée</Pill>}
              <ShopState shop={shop} />
              {s?.paused_until && <Pill tone="warn">En pause jusqu’au {dateTime(s.paused_until)}</Pill>}
            </h2>
            <span>
              {owner}, {shop.city}, ouverte le {dateOnly(shop.created_at)}
            </span>
          </div>
        </>
      }
      actions={
        <>
          {shop.status === 'open' && <IconAction kind="view" label="Voir la page de la boutique" href={`/boutique/${shop.id}`} />}
          {shop.whatsapp && <IconAction kind="chat" label="Écrire au vendeur" href={waLink(shop.whatsapp)} />}
        </>
      }
      top={<Tabs label="Boutique" tabs={tabs} value={tab} onChange={setTab} />}
    >
      {q.isError && <LoadError what="la fiche de la boutique" error={q.error} retry={() => void q.refetch()} />}
      {tab === 'articles' ? (
        <ShopGoods shop={shop} />
      ) : tab === 'commandes' ? (
        <ShopOrders shopId={shop.id} />
      ) : tab === 'avis' ? (
        <ShopReviews shopId={shop.id} />
      ) : tab === 'reglages' ? (
        <ShopSettings shop={shop} general={general} bannerAt={s?.banner_at ?? null} design={readDesign(s?.banner_view)} />
      ) : !s ? (
        !q.isError && <p className="mm-muted">Chargement de la fiche…</p>
      ) : tab === 'argent' ? (
        <ShopMoney shop={shop} s={s} />
      ) : tab === 'historique' ? (
        <ShopHistory s={s} />
      ) : (
        <Summary shop={shop} s={s} general={general} period={period} setPeriod={setPeriod} open={setTab} />
      )}
    </Window>
  )
}

function Fig({ label, value, sub }: { label: string; value: ReactNode; sub: ReactNode }) {
  return (
    <div className="wn-fig">
      <small>{label}</small>
      <b>{value}</b>
      <small>{sub}</small>
    </div>
  )
}

function Summary({ shop, s, general, period, setPeriod, open }: { shop: Shop; s: ShopSheet; general: number | null; period: SheetPeriod; setPeriod: (p: SheetPeriod) => void; open: (t: TabId) => void }) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const [now] = useState(() => Date.now())
  const f = s.figures
  const remind = useMutation({ mutationFn: () => remindShop(shop.id), onSuccess: () => queryClient.invalidateQueries({ queryKey: ['shops', 'sheet', shop.id] }) })
  const late = s.to_confirm?.count ?? 0
  return (
    <>
      <div className="v3-row v3-row--wrap" role="group" aria-label="Période">
        {(Object.keys(SHEET_PERIODS) as SheetPeriod[]).map((p) => (
          <Chip key={p} active={period === p} onClick={() => setPeriod(p)}>
            {SHEET_PERIODS[p]}
          </Chip>
        ))}
      </div>
      <div className="wn-figs">
        <Fig label={`Ventes, ${SHEET_PERIODS[period].toLowerCase()}`} value={money(f.sales_fcfa)} sub={plural(f.orders, 'commande livrée', 'commandes livrées')} />
        {!shop.is_platform && <Fig label="Commission" value={money(f.commission_fcfa)} sub={commissionLabel(shop, general)} />}
        {!shop.is_platform && s.money && (
          <Fig label="Disponible" value={money(s.money.available_fcfa)} sub={s.money.requested_fcfa > 0 ? `${money(s.money.requested_fcfa)} en retrait` : `${money(s.money.pending_fcfa)} en attente`} />
        )}
        <Fig label="Note" value={f.rating == null ? 'Aucune' : `${String(f.rating).replace('.', ',')} sur 5`} sub={`${f.reviews} avis`} />
      </div>
      {s.payout && (
        <div className="wn-alert">
          <Icon name="send" size={20} />
          <span className="v3-grow">
            Un retrait de {money(s.payout.amount_fcfa)} attend, à envoyer avant le {dateTime(s.payout.due_at)}.
          </span>
          {permissions.has('shops.payouts') && (
            <Link className="v3-link" to="/retraits">
              Traiter
            </Link>
          )}
        </div>
      )}
      {late > 0 && !shop.is_platform && (
        <div className="wn-alert">
          <Icon name="box" size={20} />
          <span className="v3-grow">
            {plural(late, 'commande à confirmer', 'commandes à confirmer')}
            {s.to_confirm?.oldest && ` depuis ${ago(s.to_confirm.oldest, now)}`}.
          </span>
          {permissions.has('shops.manage') && (
            <button type="button" className="v3-link" disabled={remind.isPending || remind.isSuccess} onClick={() => remind.mutate()}>
              {remind.isSuccess ? 'Rappel envoyé' : 'Relancer'}
            </button>
          )}
        </div>
      )}
      <ErrorLine error={remind.error} />
      {shop.badge_pending && permissions.has('shops.verify') && (
        <div className="wn-alert">
          <Icon name="shield" size={20} />
          <span className="v3-grow">Vérification demandée, documents à contrôler.</span>
          <Link className="v3-link" to="/badges">
            Contrôler
          </Link>
        </div>
      )}
      {shop.open_reports > 0 && (
        <div className="wn-alert">
          <Icon name="flag" size={20} />
          <span className="v3-grow">{plural(shop.open_reports, 'signalement à traiter', 'signalements à traiter')}.</span>
          <Link className="v3-link" to="/signalements">
            Voir
          </Link>
        </div>
      )}
      {shop.suspended_reason && (
        <div className="wn-alert wn-alert--bad">
          <Icon name="lock" size={20} />
          <span className="v3-grow">Motif de la suspension : {shop.suspended_reason}</span>
        </div>
      )}
      <div className="wn-cols">
        <div>
          <Block
            title="Meilleures ventes"
            right={
              <button type="button" className="v3-link" onClick={() => open('articles')}>
                Tous les articles
              </button>
            }
          >
            <ul className="wn-list">
              {(s.top ?? []).map((p) => (
                <li key={p.id} className="wn-line">
                  {p.thumb ? <img src={publicUrl(p.thumb)} alt="" loading="lazy" /> : null}
                  <span className="v3-grow">{p.name}</span>
                  <span className="mm-muted">{plural(p.sold, 'vendu', 'vendus')}</span>
                  <b className="wn-amount">{money(p.price_fcfa)}</b>
                </li>
              ))}
              {!s.top?.length && <li className="wn-line mm-muted">Aucune vente pour l’instant.</li>}
            </ul>
          </Block>
          {s.stockouts.length > 0 && (
            <Block title="Ruptures de stock" right={<Pill tone="bad">{String(s.stockouts.length)}</Pill>}>
              <ul className="wn-list">
                {s.stockouts.map((p) => (
                  <li key={p.id} className="wn-line">
                    <span className="v3-grow">{p.name}</span>
                    <Pill tone="bad">Stock 0</Pill>
                  </li>
                ))}
              </ul>
            </Block>
          )}
        </div>
        <Block title={shop.is_platform ? 'Boutique' : 'Vendeur'}>
          {s.owner &&
            (s.owner.incomplete ? (
              <Info icon="user" hint={[s.owner.email, s.owner.phone].filter(Boolean).join(', ') || 'Aucun contact'}>
                Propriétaire : nom pas encore donné
              </Info>
            ) : (
              <Info icon="user" hint={shop.seller_type === 'company' ? 'Entreprise' : 'Particulier'}>
                {s.owner.name}
              </Info>
            ))}
          {shop.whatsapp && (
            <Info icon="phone" hint="WhatsApp">
              {shop.whatsapp}
            </Info>
          )}
          <Info icon="pin" hint={shop.pickup_enabled ? 'Retrait sur place accepté' : 'Pas de retrait sur place'}>
            {[shop.district, shop.city].filter(Boolean).join(', ')}
          </Info>
          <Info icon="truck" hint={shop.cod_enabled ? 'Paiement à la livraison accepté' : 'Paiement à la commande'}>
            {shop.is_platform || shop.carrier === 'platform' ? 'BurkiBuy livre ses commandes' : shop.carrier === 'seller' ? 'Livre ses commandes' : 'Livraison : règle générale'}
          </Info>
          {s.confirm_minutes != null && (
            <Info icon="clock" hint="En moyenne sur 30 jours">
              Confirme en {duration(s.confirm_minutes)}
            </Info>
          )}
          {(shop.debt_fcfa ?? 0) > 0 && (
            <Info icon="warn" hint="Commission des ventes payées en espèces">
              Doit {money(shop.debt_fcfa)} à BurkiBuy
            </Info>
          )}
          <Info icon="ret" hint={`Sur ${plural(f.orders_total, 'commande', 'commandes')}, ${SHEET_PERIODS[period].toLowerCase()}`}>
            {plural(f.cancelled, 'annulée', 'annulées')}, {plural(f.returns, 'retour', 'retours')}
          </Info>
        </Block>
      </div>
    </>
  )
}

const GOODS: { id: ProductFilter; label: string }[] = [
  { id: 'all', label: 'Tous' },
  { id: 'published', label: 'En ligne' },
  { id: 'out', label: 'Rupture' },
  { id: 'draft', label: 'Brouillons' },
  { id: 'archived', label: 'Archivés' },
]

function ShopGoods({ shop }: { shop: Shop }) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const [search, setSearch] = useState('')
  const [status, setStatus] = useState<ProductFilter>('all')
  const [target, setTarget] = useState<{ id: string; name: string } | null>(null)
  const [reason, setReason] = useState('')
  const q = useQuery({
    queryKey: ['shops', 'products', shop.id, search.trim(), status],
    queryFn: () => listProducts({ shops: [shop.id], search: search.trim(), status, limit: 200 }),
    placeholderData: (prev) => prev,
  })
  const refresh = () => {
    void queryClient.invalidateQueries({ queryKey: ['catalog'] })
    return queryClient.invalidateQueries({ queryKey: ['shops'] })
  }
  const withdraw = useMutation({
    mutationFn: (id: string) => withdrawProduct(id, reason.trim()),
    onSuccess: () => {
      setTarget(null)
      setReason('')
      return refresh()
    },
  })
  const canWithdraw = permissions.has('shops.manage') && !shop.is_platform
  const items = q.data?.items ?? []
  return (
    <>
      <div className="wn-find">
        <label className="v3-input">
          <Icon name="search" />
          <input type="search" aria-label="Chercher dans cette boutique" placeholder="Chercher dans cette boutique" value={search} onChange={(e) => setSearch(e.target.value)} />
        </label>
        <div className="v3-row v3-row--wrap" role="group" aria-label="État des articles">
          {GOODS.map((g) => {
            const n = q.data?.counts[g.id]
            return g.id === 'archived' && !n ? null : (
              <Chip key={g.id} active={status === g.id} count={n} onClick={() => setStatus(g.id)}>
                {g.label}
              </Chip>
            )
          })}
        </div>
      </div>
      <ErrorLine error={q.error} />
      {q.isPending && <p className="mm-muted">Chargement…</p>}
      {q.data && items.length === 0 && <p className="ls-empty">Aucun article ici.</p>}
      <ul className="wn-goods">
        {items.map((p) => (
          <li key={p.id} className="wn-good">
            <span className="wn-good__img">{p.thumb ? <img src={publicUrl(p.thumb)} alt="" loading="lazy" /> : <Icon name="img" size={30} />}</span>
            <div className="wn-good__text">
              <b title={p.name}>{p.name}</b>
              <span className="wn-good__row">
                <b>{p.price_fcfa == null ? 'Sans prix' : money(p.price_fcfa)}</b>
                <small className="mm-muted">{p.available} en stock</small>
              </span>
              <span className="wn-good__row">
                {p.withdrawn ? (
                  <Pill tone="bad">Retiré</Pill>
                ) : p.status === 'archived' ? (
                  <Pill tone="mute">Archivé</Pill>
                ) : p.status === 'draft' ? (
                  <Pill tone="mute">Brouillon</Pill>
                ) : p.available <= 0 ? (
                  <Pill tone="bad">Rupture</Pill>
                ) : (
                  <Pill tone="ok">En ligne</Pill>
                )}
                {p.status === 'published' && p.slug && <IconAction kind="view" name={p.name} href={`/article/${p.slug}`} />}
                {canWithdraw && !p.withdrawn && p.status === 'published' && <IconAction kind="withdraw" name={p.name} onClick={() => setTarget({ id: p.id, name: p.name })} />}
              </span>
            </div>
          </li>
        ))}
      </ul>
      {(q.data?.total ?? 0) > items.length && <p className="mm-muted">Les {items.length} premiers sont affichés : cherchez un article par son nom.</p>}
      {target && (
        <ConfirmDialog
          title={`Retirer « ${target.name} » ?`}
          confirm="Retirer l’article"
          busy={withdraw.isPending}
          disabled={!reason.trim()}
          error={withdraw.error}
          onConfirm={() => withdraw.mutate(target.id)}
          onClose={() => setTarget(null)}
        >
          <p>Il n’est plus en vente, et le vendeur ne peut pas le remettre en ligne.</p>
          <label className="mm-field">
            <span>Motif du retrait (envoyé au vendeur)</span>
            <textarea className="mm-input" rows={3} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />
          </label>
        </ConfirmDialog>
      )}
    </>
  )
}

function ShopOrders({ shopId }: { shopId: string }) {
  const [search, setSearch] = useState('')
  const q = useQuery({ queryKey: ['shops', 'orders', shopId, search.trim()], queryFn: () => listOrders(null, search.trim(), 100, shopId), placeholderData: (prev) => prev })
  const items = q.data?.items ?? []
  return (
    <>
      <div className="wn-find">
        <label className="v3-input">
          <Icon name="search" />
          <input type="search" aria-label="Chercher une commande" placeholder="N° de commande ou client" value={search} onChange={(e) => setSearch(e.target.value)} />
        </label>
      </div>
      <ErrorLine error={q.error} />
      {q.isPending && <p className="mm-muted">Chargement…</p>}
      {q.data && items.length === 0 && <p className="ls-empty">Aucune commande.</p>}
      <div className="wn-list">
        {items.map((o) => (
          <Link key={o.id} to={`/commandes/${o.id}`} className="wn-line">
            <span className="v3-grow">
              <b>{o.customer_name ?? 'Client sans nom'}</b>
              <small>
                {o.number}, {dateTime(o.created_at)}
              </small>
            </span>
            <b className="wn-amount">{money(o.total_fcfa)}</b>
            <Pill tone={o.late ? 'bad' : statusTone(o.status)}>{o.late ? 'En retard' : STATUS_LABELS[o.status]}</Pill>
          </Link>
        ))}
      </div>
    </>
  )
}

const MOVES: Record<string, string> = { order: 'Vente', return: 'Retour', correction: 'Correction', settlement: 'Règlement reçu', payout: 'Retrait' }

function ShopMoney({ shop, s }: { shop: Shop; s: ShopSheet }) {
  const m = s.money
  return (
    <>
      {m && (
        <div className="wn-figs">
          <Fig label="Disponible" value={money(m.available_fcfa)} sub="Peut être retiré" />
          <Fig label="En attente" value={money(m.pending_fcfa)} sub="Pas encore libéré" />
          <Fig label="Retraits demandés" value={money(m.requested_fcfa)} sub="À envoyer" />
          <Fig label="Déjà retiré" value={money(m.paid_fcfa)} sub={m.debt_fcfa > 0 ? `Doit ${money(m.debt_fcfa)}` : 'Depuis l’ouverture'} />
        </div>
      )}
      <div className="wn-cols">
        <Block title="Mouvements">
          <ul className="wn-list">
            {(m?.moves ?? []).map((x, i) => (
              <li key={i} className="wn-line">
                <span className="v3-grow">
                  <b>{MOVES[x.kind] ?? 'Mouvement'}</b>
                  <small>{[x.number, dateTime(x.at)].filter(Boolean).join(', ')}</small>
                </span>
                <b className="wn-amount">
                  {x.amount_fcfa > 0 ? '+ ' : x.amount_fcfa < 0 ? '− ' : ''}
                  {money(Math.abs(x.amount_fcfa))}
                </b>
              </li>
            ))}
            {!m?.moves.length && <li className="wn-line mm-muted">Aucun mouvement.</li>}
          </ul>
        </Block>
        <Block title="Relevés mensuels">
          <StatementList
            months={s.statements}
            shopId={shop.id}
            renderButton={({ label, busy, onClick }) => (
              <button type="button" className="v3-btn v3-btn--sm" aria-label={label} disabled={busy} onClick={onClick}>
                <Icon name="download" size={14} />
                {busy ? 'Préparation…' : 'PDF'}
              </button>
            )}
            renderPending={() => (
              <Pill tone="warn" icon="hour">
                En cours
              </Pill>
            )}
          />
        </Block>
      </div>
    </>
  )
}

function ShopReviews({ shopId }: { shopId: string }) {
  const q = useQuery({ queryKey: ['reviews', 'shop', shopId], queryFn: () => listReviews(null, shopId) })
  return (
    <>
      <ErrorLine error={q.error} />
      {q.isPending && <p className="mm-muted">Chargement…</p>}
      {q.data?.length === 0 && <p className="ls-empty">Aucun avis.</p>}
      <ul className="wn-list">
        {(q.data ?? []).map((r) => (
          <li key={r.id} className="wn-line">
            <span className="v3-grow">
              <span className="ls-stars" role="img" aria-label={`${r.rating} sur 5`}>
                {stars(r.rating)}
              </span>{' '}
              <b>{r.product_name}</b> {r.status === 'hidden' && <Pill tone="mute">Masqué</Pill>}
              <span className="mm-block">{r.comment ?? <span className="mm-muted">Sans commentaire</span>}</span>
              <small>
                {r.author}, {dateTime(r.created_at)}
              </small>
              {r.reply && <span className="rv-answer">{r.reply}</span>}
            </span>
          </li>
        ))}
      </ul>
      {(q.data?.length ?? 0) > 0 && (
        <Link className="v3-link" to="/avis">
          Répondre ou masquer dans Avis
        </Link>
      )}
    </>
  )
}

function ShopHistory({ s }: { s: ShopSheet }) {
  return (
    <ul className="wn-list">
      {s.history.map((h, i) => {
        const l = historyLine(h)
        return (
          <li key={`${h.at}-${i}`} className="wn-line">
            <span className={`pm-ib pm-ib--${l.tone}`} style={{ width: 36, height: 36 }}>
              <Icon name={l.icon} size={19} />
            </span>
            <span className="v3-grow">
              <b>{l.title}</b>
              {l.detail && <small>{l.detail}</small>}
            </span>
            <span className="mm-muted">{dateTime(h.at)}</span>
          </li>
        )
      })}
    </ul>
  )
}

const BANNER_REASONS = ['Image choquante ou interdite', 'Numéro ou paiement en dehors de BurkiBuy', 'Image copiée d’une autre marque']
const CARRIERS = [
  [null, 'Règle générale', 'Comme les autres (règle générale)'],
  ['seller', 'La boutique', 'Ce vendeur livre ses commandes'],
  ['platform', 'BurkiBuy', 'BurkiBuy livre ses commandes'],
] as const

function ShopSettings({ shop, general, bannerAt, design }: { shop: Shop; general: number | null; bannerAt: string | null; design: Design | null }) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['shops'] })
  const canManage = permissions.has('shops.manage')
  const cod = useMutation({ mutationFn: (on: boolean) => setShopCod(shop.id, on), onSuccess: refresh })
  const carrier = useMutation({ mutationFn: (c: Shop['carrier']) => setShopCarrier(shop.id, c), onSuccess: refresh })
  return (
    <>
      <Block title="Argent">
        {!shop.is_platform && <Commission shop={shop} general={general} />}
        <SettingRow label="Paiement à la livraison" hint={shop.cod_enabled ? 'Le client choisit : en recevant sa commande, ou maintenant' : 'Le client paie en commandant'}>
          {canManage ? (
            <Toggle label="Paiement à la livraison" checked={shop.cod_enabled} onChange={(v) => !cod.isPending && cod.mutate(v)} />
          ) : (
            <b>{shop.cod_enabled ? 'Accepté' : 'Coupé'}</b>
          )}
        </SettingRow>
      </Block>
      {!shop.is_platform && (
        <Block title="Livraison">
          <SettingRow label="Qui livre ?" hint="Vaut pour les prochaines commandes">
            <span className="wn-seg" role="radiogroup" aria-label="Qui livre ?">
              {CARRIERS.map(([value, label, full]) => (
                <label key={label}>
                  <input
                    type="radio"
                    name={`carrier-${shop.id}`}
                    aria-label={full}
                    disabled={!canManage || carrier.isPending}
                    checked={(shop.carrier ?? null) === value}
                    onChange={() => carrier.mutate(value)}
                  />
                  {label}
                </label>
              ))}
            </span>
          </SettingRow>
        </Block>
      )}
      <ErrorLine error={cod.error ?? carrier.error} />
      {(shop.banner_path || design) && <Banner shop={shop} design={design} at={bannerAt} canManage={canManage} />}
      {canManage && !shop.is_platform && <Suspend shop={shop} />}
    </>
  )
}

/** Taux général ou taux propre à la boutique ; droit « Régler la commission ». */
function Commission({ shop, general }: { shop: Shop; general: number | null }) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const [own, setOwn] = useState(shop.own_rate != null)
  const [rate, setRate] = useState(shop.own_rate != null ? String(shop.own_rate).replace('.', ',') : '')
  const value = own ? parseRate(rate) : null
  const save = useMutation({ mutationFn: () => setCommission(value, shop.id), onSuccess: () => queryClient.invalidateQueries({ queryKey: ['shops'] }) })
  if (!permissions.has('shops.commission'))
    return (
      <SettingRow label="Commission">
        <b>{commissionLabel(shop, general)}</b>
      </SettingRow>
    )
  const invalid = own && (value === null || Number.isNaN(value))
  return (
    <>
      <SettingRow label="Commission propre à cette boutique" hint={general == null ? 'Sinon, le taux général (à régler) s’applique' : `Sinon, le taux général de ${rateLabel(general)} s’applique`}>
        {own && <UnitInput label="Taux propre en pourcentage" unit="%" width={96} value={rate} onChange={setRate} />}
        <Toggle label="Taux propre à cette boutique" checked={own} onChange={setOwn} />
      </SettingRow>
      <ErrorLine error={save.error} />
      {value !== shop.own_rate && (
        <button type="button" className="v3-btn v3-btn--primary" disabled={invalid || save.isPending} onClick={() => save.mutate()}>
          Enregistrer la commission
        </button>
      )}
    </>
  )
}

/** Bannière de la boutique, retirée avec un motif envoyé au vendeur (B97). */
function Banner({ shop, design, at, canManage }: { shop: Shop; design: Design | null; at: string | null; canManage: boolean }) {
  const queryClient = useQueryClient()
  const [asking, setAsking] = useState(false)
  const [picked, setPicked] = useState('')
  const [other, setOther] = useState('')
  const reason = picked === 'autre' ? other.trim() : picked
  const remove = useMutation({
    mutationFn: () => removeShopBanner(shop.id, reason),
    onSuccess: () => {
      setAsking(false)
      return queryClient.invalidateQueries({ queryKey: ['shops'] })
    },
  })
  return (
    <Block title="Page de la boutique">
      <SettingRow label="Bannière" hint={at ? `Ajoutée le ${dateTime(at)}` : 'Affichée en haut de sa page'}>
        {canManage && (
          <button type="button" className="v3-btn sh-danger" onClick={() => setAsking(true)}>
            Retirer la bannière
          </button>
        )}
      </SettingRow>
      {design ? <BannerArt design={design} /> : <img className="sh-banner" src={publicUrl(shop.banner_path!)} alt={`Bannière de ${shop.name}`} />}
      {asking && (
        <ConfirmDialog
          title="Retirer la bannière ?"
          confirm="Retirer et prévenir le vendeur"
          busy={remove.isPending}
          disabled={!reason}
          error={remove.error}
          onConfirm={() => remove.mutate()}
          onClose={() => setAsking(false)}
        >
          <p>Elle disparaît tout de suite. Le vendeur reçoit le motif et peut en ajouter une autre.</p>
          {[...BANNER_REASONS, 'autre'].map((r) => (
            <label key={r} className="mm-checkbox">
              <input type="radio" name={`banner-${shop.id}`} checked={picked === r} onChange={() => setPicked(r)} />
              <span>{r === 'autre' ? 'Autre motif' : r}</span>
            </label>
          ))}
          {picked === 'autre' && (
            <label className="mm-field">
              <span>Motif (envoyé au vendeur)</span>
              <textarea className="mm-input" rows={3} maxLength={300} value={other} onChange={(e) => setOther(e.target.value)} />
            </label>
          )}
        </ConfirmDialog>
      )}
    </Block>
  )
}

function Suspend({ shop }: { shop: Shop }) {
  const queryClient = useQueryClient()
  const [asking, setAsking] = useState(false)
  const [reason, setReason] = useState('')
  const suspended = shop.status === 'suspended'
  const save = useMutation({
    mutationFn: (on: boolean) => setShopSuspended(shop.id, on, on ? reason.trim() : undefined),
    onSuccess: () => {
      setAsking(false)
      return queryClient.invalidateQueries({ queryKey: ['shops'] })
    },
  })
  return (
    <div className="wn-danger">
      <span className="v3-grow">
        <b>{suspended ? 'Boutique suspendue' : 'Suspendre la boutique'}</b>
        <small>
          {suspended
            ? 'Rouverte, ses articles redeviennent visibles et le vendeur est prévenu.'
            : 'Ses articles ne sont plus en vente ; les commandes en cours continuent. Un motif est envoyé au vendeur.'}
        </small>
      </span>
      {suspended ? (
        <button type="button" className="v3-btn v3-btn--primary" disabled={save.isPending} onClick={() => save.mutate(false)}>
          Rouvrir la boutique
        </button>
      ) : (
        <button type="button" className="v3-btn sh-danger" onClick={() => setAsking(true)}>
          Suspendre
        </button>
      )}
      {!asking && <ErrorLine error={save.error} />}
      {asking && (
        <ConfirmDialog
          title={`Suspendre « ${shop.name} » ?`}
          confirm="Suspendre la boutique"
          busy={save.isPending}
          disabled={!reason.trim()}
          error={save.error}
          onConfirm={() => save.mutate(true)}
          onClose={() => setAsking(false)}
        >
          <p>Ses articles ne seront plus visibles des clients jusqu’à la réouverture.</p>
          <label className="mm-field">
            <span>Motif de la suspension (envoyé au vendeur)</span>
            <textarea className="mm-input" rows={3} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />
          </label>
        </ConfirmDialog>
      )}
    </div>
  )
}
