import { LoadError } from '../../ui/LoadError'
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useMemo, useState } from 'react'
import { type ExportSpec, exportName } from '../../lib/exporter'
import { ExportMenu } from '../../ui/ExportMenu'
import { DataList, Drawer, type FilterValue, IconAction, ListBar, SelectionBar } from '../../ui/list/List'
import { facet, groupRows } from '../../ui/list/spec'
import { useSelection } from '../../ui/list/useSelection'
import { Link } from 'react-router'
import { ShopSheet } from './ShopSheet'
import { useSession } from '../../app/session-context'
import { dateTime, money } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { publicUrl } from '../catalog/api'
import { Avatar, Card, Chip, Pill } from '../../ui/ui'
import {
  commissionLabel,
  fetchShopProducts,
  fetchShops,
  parseRate,
  removeShopBanner,
  setCommission,
  setShopCarrier,
  setShopCod,
  setShopSuspended,
  type Shop,
  type ShopFilter,
  SHOPS_PAGE_SIZE,
  withdrawProduct,
} from './shopsApi'

const FILTERS: { id: ShopFilter; label: string }[] = [
  { id: 'all', label: 'Toutes' },
  { id: 'open', label: 'Ouvertes' },
  { id: 'badge_pending', label: 'Vérification demandée' },
  { id: 'suspended', label: 'Suspendues' },
  { id: 'closed', label: 'Fermées' },
]

export function ShopState({ shop }: { shop: Pick<Shop, 'status' | 'open_reports' | 'debt_blocked'> }) {
  if (shop.status === 'suspended' && shop.debt_blocked) return <Pill tone="bad">Bloquée</Pill>
  if (shop.status === 'suspended') return <Pill tone="bad">Suspendue</Pill>
  if (shop.status === 'closed') return <Pill tone="mute">Fermée</Pill>
  if (shop.open_reports > 0) return <Pill tone="warn">Signalée</Pill>
  return <Pill tone="ok">Ouverte</Pill>
}

const GROUPS = [
  { id: 'none', label: 'Aucun' },
  { id: 'city', label: 'Ville' },
  { id: 'type', label: 'Type' },
  { id: 'status', label: 'État' },
] as const
const SORTS = [
  { id: 'new', label: 'Plus récentes' },
  { id: 'name', label: 'Nom' },
  { id: 'online', label: 'Articles en ligne' },
  { id: 'debt', label: 'Somme due' },
] as const
const STATUS_NAMES: Record<Shop['status'], string> = { open: 'Ouverte', suspended: 'Suspendue', closed: 'Fermée' }
const typeOf = (s: Shop) => (s.seller_type === 'company' ? 'Entreprise' : 'Particulier')
const GROUP_BY: Record<string, ((s: Shop) => { id: string; label: string }) | null> = {
  none: null,
  city: (s) => ({ id: s.city, label: s.city }),
  type: (s) => ({ id: s.seller_type, label: typeOf(s) }),
  status: (s) => ({ id: s.status, label: STATUS_NAMES[s.status] }),
}
const SORT_BY: Record<string, (a: Shop, b: Shop) => number> = {
  name: (a, b) => a.name.localeCompare(b.name, 'fr'),
  online: (a, b) => b.products_online - a.products_online,
  debt: (a, b) => (b.debt_fcfa ?? 0) - (a.debt_fcfa ?? 0),
}
const idOf = (s: Shop) => s.id
const plural = (n: number) => `${n} boutique${n > 1 ? 's' : ''}`
const NONE: Shop[] = []

/** Boutiques (lot 2) : tris, filtres, sélection ; cliquer une ligne ouvre la boutique par-dessus la liste. */
export function ShopsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('shops.read')
  const [input, setInput] = useState(() => new URLSearchParams(window.location.search).get('q') ?? '')
  const [search, setSearch] = useState(input.trim())
  const [filter, setFilter] = useState<ShopFilter>('all')
  const [page, setPage] = useState(0)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  useEffect(() => {
    const t = setTimeout(() => {
      setSearch(input.trim())
      setPage(0)
    }, 350)
    return () => clearTimeout(t)
  }, [input])
  const q = useQuery({
    queryKey: ['shops', 'list', search, filter, page],
    queryFn: () => fetchShops(search, filter, page),
    enabled: allowed,
    placeholderData: keepPreviousData,
  })
  const [group, setGroup] = useState('none')
  const [sort, setSort] = useState('new')
  const [chosen, setChosen] = useState<FilterValue>({})
  const items = q.data?.items ?? NONE
  const rows = useMemo(() => {
    const keep = (k: string, v: string) => (chosen[k]?.length ? chosen[k].includes(v) : true)
    const list = items.filter((s) => keep('city', s.city) && keep('type', s.seller_type) && keep('verified', s.verified ? 'yes' : 'no'))
    if (sort !== 'new') list.sort(SORT_BY[sort])
    return list
  }, [items, chosen, sort])
  const groups = useMemo(() => groupRows(rows, GROUP_BY[group] ?? null), [rows, group])
  const sel = useSelection(rows, idOf)
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande le droit « Consulter les boutiques des vendeurs ».
      </p>
    )
  }
  const current = selectedId ? items.find((s) => s.id === selectedId) : undefined
  const general = q.data?.general_rate ?? null
  const spec = (list: Shop[]): ExportSpec<Shop> => ({
    title: 'Boutiques',
    subtitle: plural(list.length),
    filename: exportName('boutiques'),
    totals: true,
    rows: list,
    columns: [
      { header: 'Boutique', value: (s) => s.name, width: 24 },
      { header: 'Propriétaire', value: (s) => s.owner_name ?? '', width: 22 },
      { header: 'Type', value: (s) => typeOf(s), width: 13 },
      { header: 'Ville', value: (s) => s.city, width: 16 },
      { header: 'WhatsApp', value: (s) => s.whatsapp ?? '', width: 16 },
      { header: 'Vérifiée', value: (s) => (s.verified ? 'Oui' : 'Non'), width: 10 },
      { header: 'État', value: (s) => STATUS_NAMES[s.status], width: 12 },
      { header: 'Articles en ligne', value: (s) => s.products_online, width: 14 },
      { header: 'Commission', value: (s) => commissionLabel(s, general), width: 14 },
      { header: 'Doit (FCFA)', value: (s) => s.debt_fcfa ?? 0, money: true, width: 13 },
    ],
  })
  return (
    <div className="v3-page ls-page">
      <div className="ls-top">
        {FILTERS.map((f) => (
          <Chip
            key={f.id}
            active={filter === f.id}
            count={q.data?.counts[f.id]}
            onClick={() => {
              setFilter(f.id)
              setPage(0)
              sel.clear()
            }}
          >
            {f.label}
          </Chip>
        ))}
        <span className="v3-grow" />
        <ExportMenu
          compact
          load={async () => {
            const all: Shop[] = []
            for (let pg = 0; pg < 40; pg++) {
              const part = await fetchShops(search, filter, pg)
              all.push(...part.items)
              if (part.items.length < SHOPS_PAGE_SIZE) break
            }
            return spec(all)
          }}
        />
      </div>
      <ListBar
        search={{ placeholder: 'Boutique, vendeur, ville, WhatsApp…', label: 'Rechercher une boutique', value: input, onChange: setInput }}
        group={{ value: group, options: GROUPS, onChange: setGroup }}
        sort={{ value: sort, options: SORTS, onChange: setSort }}
        filters={{
          value: chosen,
          onChange: setChosen,
          sections: [
            { id: 'city', label: 'Ville', options: facet(items, (s) => ({ id: s.city, label: s.city })) },
            { id: 'type', label: 'Type', options: facet(items, (s) => ({ id: s.seller_type, label: typeOf(s) })) },
            { id: 'verified', label: 'Vérification', options: facet(items, (s) => ({ id: s.verified ? 'yes' : 'no', label: s.verified ? 'Vérifiée' : 'Sans badge' })) },
          ],
        }}
        total={q.data && plural(rows.length)}
        result={`Voir ${plural(rows.length)}`}
        onSelectAll={rows.length ? sel.toggleAll : undefined}
      />
      {q.error && <LoadError error={q.error} retry={() => void q.refetch()} what="les boutiques" />}
      {q.isPending && <p className="ls-empty">Chargement…</p>}
      {q.data && rows.length === 0 && <p className="ls-empty">Aucune boutique ne correspond.</p>}
      <DataList
        label="Boutiques"
        groups={groups}
        grouped={group !== 'none'}
        expandAll={Boolean(search)}
        idOf={idOf}
        nameOf={(s) => s.name}
        selection={sel}
        currentId={selectedId}
        onOpen={(s) => setSelectedId(s.id)}
        groupInfo={(g) => ({ count: plural(g.rows.length) })}
        actionsWidth="92px"
        columns={[
          {
            id: 'name',
            head: 'Boutique',
            width: 'minmax(0, 1.5fr)',
            cell: (s) => (
              <span className="ls-thumbed">
                <Avatar name={s.name} size={36} />
                <span>
                  <b>{s.name}</b>
                  <small>{s.is_platform ? 'Boutique de la plateforme' : (s.owner_name ?? 'Propriétaire sans nom')}</small>
                </span>
              </span>
            ),
          },
          {
            id: 'type',
            head: 'Type et ville',
            width: 'minmax(0, 1fr)',
            cell: (s) => (
              <>
                {typeOf(s)}
                <small>{s.city}</small>
              </>
            ),
          },
          {
            id: 'badge',
            head: 'Vérification',
            width: '120px',
            cell: (s) => (s.verified ? <Pill tone="ok">Vérifiée</Pill> : s.badge_pending ? <Pill tone="warn">Demandée</Pill> : <span className="mm-muted">Sans badge</span>),
          },
          { id: 'online', head: 'En ligne', width: '72px', num: true, cell: (s) => s.products_online },
          { id: 'rate', head: 'Commission', width: '120px', cell: (s) => commissionLabel(s, general) },
          { id: 'state', head: 'État', width: '110px', cell: (s) => <ShopState shop={s} /> },
        ]}
        actions={(s) => (
          <>
            {s.whatsapp && <IconAction kind="chat" label="Écrire à" name={s.name} href={`https://wa.me/${s.whatsapp.replace(/\D/g, '')}`} />}
            <IconAction kind="view" name={s.name} onClick={() => setSelectedId(s.id)} />
          </>
        )}
      />
      {(page > 0 || items.length === SHOPS_PAGE_SIZE) && (
        <nav className="mm-pagination" aria-label="Pagination">
          <button type="button" className="v3-btn" disabled={page === 0} onClick={() => setPage(page - 1)}>
            Précédent
          </button>
          <span>Page {page + 1}</span>
          <button type="button" className="v3-btn" disabled={items.length < SHOPS_PAGE_SIZE} onClick={() => setPage(page + 1)}>
            Suivant
          </button>
        </nav>
      )}
      <SelectionBar count={sel.picked.length} label={plural(sel.picked.length)} onClear={sel.clear} spec={() => spec(sel.picked)} />
      {current && (
        <Drawer wide title="Boutique" onClose={() => setSelectedId(null)}>
          <ShopPanel key={current.id} shop={current} general={general} />
        </Drawer>
      )}
    </div>
  )
}

function Line({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="sh-line">
      <dt>{label}</dt>
      <dd>{children}</dd>
    </div>
  )
}

function ShopPanel({ shop, general }: { shop: Shop; general: number | null }) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const [asking, setAsking] = useState(false)
  const [reason, setReason] = useState('')
  const [showProducts, setShowProducts] = useState(false)
  const suspend = useMutation({
    mutationFn: (suspended: boolean) => setShopSuspended(shop.id, suspended, suspended ? reason.trim() : undefined),
    onSuccess: () => {
      setAsking(false)
      return queryClient.invalidateQueries({ queryKey: ['shops'] })
    },
  })
  const canManage = permissions.has('shops.manage') && !shop.is_platform && shop.status !== 'closed'
  return (
    <Card accent className="sh-panel">
      <div className="v3-person">
        <Avatar name={shop.name} size={48} />
        <span className="v3-grow">
          <b>{shop.name}</b>
          <small className="mm-muted">Ouverte le {dateTime(shop.created_at)}</small>
        </span>
        <div>
          <ShopState shop={shop} />
        </div>
      </div>
      {/* Lot C3 : propriétaire (même sans nom), chiffres, ruptures, relevés et historique. */}
      {!shop.is_platform && <ShopSheet shop={shop} />}
      <dl className="sh-lines">
        {shop.is_platform && shop.whatsapp && <Line label="WhatsApp">{shop.whatsapp}</Line>}
        <Line label="Adresse">{[shop.district, shop.city].filter(Boolean).join(', ')}</Line>
        <Line label="Retrait sur place">{shop.pickup_enabled ? 'Oui' : 'Non'}</Line>
        {(shop.debt_fcfa ?? 0) > 0 && <Line label="Doit à BurkiBuy">{money(shop.debt_fcfa)}</Line>}
        {shop.suspended_reason && <Line label="Motif de la suspension">{shop.suspended_reason}</Line>}
      </dl>
      {shop.badge_pending && permissions.has('shops.verify') && (
        <Link to="/badges" className="sh-alert">
          <Icon name="shield" />
          <span className="v3-grow">Vérification demandée, documents à contrôler</span>
          <Icon name="chev" />
        </Link>
      )}
      {shop.open_reports > 0 && (
        <Link to="/signalements" className="sh-alert">
          <Icon name="bell" />
          <span className="v3-grow">
            {shop.open_reports} signalement{shop.open_reports > 1 ? 's' : ''} à traiter
          </span>
          <Icon name="chev" />
        </Link>
      )}
      {shop.banner_path && <BannerBlock shop={shop} path={shop.banner_path} canManage={permissions.has('shops.manage')} />}
      {!shop.is_platform && shop.status !== 'closed' && <Commission shop={shop} general={general} />}
      {!shop.is_platform && shop.status !== 'closed' && <CarrierChoice shop={shop} canManage={canManage} />}
      {shop.status !== 'closed' && <CodChoice shop={shop} canManage={permissions.has('shops.manage')} />}
      {shop.products_online > 0 && (
        <button type="button" className="v3-link sh-left" aria-expanded={showProducts} onClick={() => setShowProducts(!showProducts)}>
          {showProducts ? 'Masquer les articles' : shop.products_online > 1 ? `Voir les ${shop.products_online} articles en ligne` : 'Voir l’article en ligne'}
        </button>
      )}
      {showProducts && <ShopProducts shop={shop} canWithdraw={permissions.has('shops.manage')} />}
      {suspend.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {suspend.error.message}
        </p>
      )}
      {canManage && shop.status === 'suspended' && (
        <button type="button" className="v3-btn v3-btn--primary" disabled={suspend.isPending} onClick={() => suspend.mutate(false)}>
          Rouvrir la boutique
        </button>
      )}
      {canManage && shop.status === 'open' && !asking && (
        <button type="button" className="v3-btn sh-danger" onClick={() => setAsking(true)}>
          Suspendre
        </button>
      )}
      {canManage && shop.status === 'open' && asking && (
        <div className="mm-stack">
          <label className="mm-field">
            <span>Motif de la suspension (envoyé au vendeur)</span>
            <textarea className="mm-input" rows={2} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />
          </label>
          <p className="mm-muted">Ses articles ne seront plus visibles des clients jusqu’à la réouverture.</p>
          <div className="v3-row v3-row--2">
            <button type="button" className="v3-btn" onClick={() => setAsking(false)}>
              Annuler
            </button>
            <button
              type="button"
              className="v3-btn sh-danger"
              disabled={!reason.trim() || suspend.isPending}
              onClick={() => suspend.mutate(true)}
            >
              Suspendre la boutique
            </button>
          </div>
        </div>
      )}
    </Card>
  )
}

const BANNER_REASONS = ['Image choquante ou interdite', 'Numéro ou paiement en dehors de BurkiBuy', 'Image copiée d’une autre marque']

/** Bannière de la boutique, retirée avec un motif envoyé au vendeur (maquette B5-10, B97). */
function BannerBlock({ shop, path, canManage }: { shop: Shop; path: string; canManage: boolean }) {
  const queryClient = useQueryClient()
  const [asking, setAsking] = useState(false)
  const [picked, setPicked] = useState('')
  const [other, setOther] = useState('')
  const reason = picked === 'autre' ? other.trim() : picked
  const remove = useMutation({
    mutationFn: () => removeShopBanner(shop.id, reason),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['shops'] }),
  })
  return (
    <fieldset className="sh-commission" data-testid="shop-banner">
      <legend>Bannière</legend>
      <img className="sh-banner" src={publicUrl(path)} alt={`Bannière de ${shop.name}`} />
      {canManage && !asking && (
        <button type="button" className="v3-btn sh-danger" onClick={() => setAsking(true)}>
          Retirer la bannière
        </button>
      )}
      {asking && (
        <div className="mm-stack">
          <p className="mm-muted">Elle disparaît tout de suite. Le vendeur reçoit le motif et peut en ajouter une autre.</p>
          {[...BANNER_REASONS, 'autre'].map((r) => (
            <label key={r} className="mm-checkbox">
              <input type="radio" name={`banner-${shop.id}`} checked={picked === r} onChange={() => setPicked(r)} />
              <span>{r === 'autre' ? 'Autre motif' : r}</span>
            </label>
          ))}
          {picked === 'autre' && (
            <label className="mm-field">
              <span>Motif (envoyé au vendeur)</span>
              <textarea className="mm-input" rows={2} maxLength={300} value={other} onChange={(e) => setOther(e.target.value)} />
            </label>
          )}
          {remove.isError && (
            <p className="mm-banner mm-banner--error" role="alert">
              {remove.error.message}
            </p>
          )}
          <div className="v3-row v3-row--2">
            <button type="button" className="v3-btn" onClick={() => setAsking(false)}>
              Annuler
            </button>
            <button type="button" className="v3-btn sh-danger" disabled={!reason || remove.isPending} onClick={() => remove.mutate()}>
              Retirer et prévenir le vendeur
            </button>
          </div>
        </div>
      )}
    </fieldset>
  )
}

/** Taux général ou taux propre à la boutique ; droit « Régler la commission ». */
function Commission({ shop, general }: { shop: Shop; general: number | null }) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const [own, setOwn] = useState(shop.own_rate != null)
  const [rate, setRate] = useState(shop.own_rate != null ? String(shop.own_rate).replace('.', ',') : '')
  const value = own ? parseRate(rate) : null
  const save = useMutation({
    mutationFn: () => setCommission(value, shop.id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['shops'] }),
  })
  if (!permissions.has('shops.commission')) {
    return (
      <dl className="sh-lines">
        <Line label="Commission">{commissionLabel(shop, general)}</Line>
      </dl>
    )
  }
  const invalid = own && (value === null || Number.isNaN(value))
  const changed = value !== shop.own_rate
  return (
    <fieldset className="sh-commission">
      <legend>Commission</legend>
      <label className="mm-checkbox">
        <input type="radio" name={`commission-${shop.id}`} checked={!own} onChange={() => setOwn(false)} />
        <span>{commissionLabel({ is_platform: false, own_rate: null }, general)}</span>
      </label>
      <div className="v3-row">
        <label className="mm-checkbox v3-grow">
          <input type="radio" name={`commission-${shop.id}`} checked={own} onChange={() => setOwn(true)} />
          <span>Taux propre à cette boutique</span>
        </label>
        <span className="set-num" style={{ width: 96 }}>
          <input
            inputMode="decimal"
            aria-label="Taux propre en pourcentage"
            value={rate}
            disabled={!own}
            onChange={(e) => setRate(e.target.value)}
          />
          <span className="set-num__unit">%</span>
        </span>
      </div>
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      {changed && (
        <button type="button" className="v3-btn v3-btn--dark" disabled={invalid || save.isPending} onClick={() => save.mutate()}>
          Enregistrer la commission
        </button>
      )}
    </fieldset>
  )
}

const CARRIERS = [
  [null, 'Comme les autres (règle générale)'],
  ['seller', 'Ce vendeur livre ses commandes'],
  ['platform', 'BurkiBuy livre ses commandes'],
] as const

/** Paiement à la livraison de cette boutique (B79, maquette P-A-Boutique) ; vaut pour les prochaines commandes. */
function CodChoice({ shop, canManage }: { shop: Shop; canManage: boolean }) {
  const queryClient = useQueryClient()
  const save = useMutation({
    mutationFn: (enabled: boolean) => setShopCod(shop.id, enabled),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['shops'] }),
  })
  return (
    <fieldset className="sh-commission" disabled={!canManage || save.isPending} data-testid="shop-payment">
      <legend>Paiement</legend>
      <label className="mm-checkbox">
        <input type="checkbox" data-testid="shop-cod" checked={shop.cod_enabled} onChange={(e) => save.mutate(e.target.checked)} />
        <span>Paiement à la livraison</span>
      </label>
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      <small className="mm-muted">
        {shop.cod_enabled
          ? 'Les clients choisissent : à la livraison ou maintenant.'
          : 'Les clients paient à la commande ; la boutique reçoit la commande une fois le paiement vérifié.'}{' '}
        Vaut pour les prochaines commandes.
      </small>
    </fieldset>
  )
}

/** Qui livre cette boutique (B32) ; vaut pour les prochaines commandes. */
function CarrierChoice({ shop, canManage }: { shop: Shop; canManage: boolean }) {
  const queryClient = useQueryClient()
  const save = useMutation({
    mutationFn: (carrier: Shop['carrier']) => setShopCarrier(shop.id, carrier),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['shops'] }),
  })
  return (
    <fieldset className="sh-commission" disabled={!canManage || save.isPending}>
      <legend>Qui livre</legend>
      {CARRIERS.map(([value, label]) => (
        <label key={label} className="mm-checkbox">
          <input
            type="radio"
            name={`carrier-${shop.id}`}
            checked={(shop.carrier ?? null) === value}
            onChange={() => save.mutate(value)}
          />
          <span>{label}</span>
        </label>
      ))}
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      <small className="mm-muted">Vaut pour les prochaines commandes.</small>
    </fieldset>
  )
}

function ShopProducts({ shop, canWithdraw }: { shop: Shop; canWithdraw: boolean }) {
  const queryClient = useQueryClient()
  const [target, setTarget] = useState<string | null>(null)
  const [reason, setReason] = useState('')
  const q = useQuery({ queryKey: ['shops', 'products', shop.id], queryFn: () => fetchShopProducts(shop.id) })
  const withdraw = useMutation({
    mutationFn: (id: string) => withdrawProduct(id, reason.trim()),
    onSuccess: () => {
      setTarget(null)
      setReason('')
      return queryClient.invalidateQueries({ queryKey: ['shops'] })
    },
  })
  if (q.isPending) return <p>Chargement…</p>
  const error = q.error ?? withdraw.error
  return (
    <>
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      <ul className="sh-products">
        {(q.data ?? []).map((p) => (
          <li key={p.id}>
            <div className="v3-row">
              <span className="v3-grow">
                {p.name}
                <small className="mm-muted mm-block">{money(p.price_fcfa)}</small>
              </span>
              {canWithdraw && target !== p.id && (
                <button type="button" className="v3-link" onClick={() => setTarget(p.id)} aria-label={`Retirer ${p.name}`}>
                  Retirer
                </button>
              )}
            </div>
            {target === p.id && (
              <div className="mm-stack">
                <label className="mm-field">
                  <span>Motif du retrait (envoyé au vendeur)</span>
                  <input className="mm-input" maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />
                </label>
                <div className="v3-row v3-row--2">
                  <button type="button" className="v3-btn v3-btn--sm" onClick={() => setTarget(null)}>
                    Annuler
                  </button>
                  <button
                    type="button"
                    className="v3-btn v3-btn--sm sh-danger"
                    disabled={!reason.trim() || withdraw.isPending}
                    onClick={() => withdraw.mutate(p.id)}
                  >
                    Retirer l’article
                  </button>
                </div>
              </div>
            )}
          </li>
        ))}
      </ul>
    </>
  )
}
