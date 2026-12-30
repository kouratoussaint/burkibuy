import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { BannerArt } from '../../banners/BannerArt'
import { BannerEditor, BannerGallery, type FindProducts } from '../../banners/BannerEditor'
import { COLORS, type Design, fromLocalInput, heading, readDesign, TEMPLATES, type Template, SELLER_TEMPLATES, toLocalInput, toSave } from '../../banners/design'
import { search } from '../../site/api'
import { ConfirmDialog } from '../../ui/list/List'
import { RichText, RichTextEditor } from '../../ui/RichText'
import { dateTime } from '../../ui/format'
import { Icon } from '../../ui/Icon'
import { Pill } from '../../ui/ui'
import { listCategories, publicUrl } from '../catalog/api'
import { fetchShops } from '../shops/shopsApi'
import { SearchTrendsCard } from './SearchTrendsCard'
import { type Banner, type BannerInput, deleteBanner, fetchBanners, LINK_LABELS, saveBanner, uploadBannerImage } from './v2Api'

const EMPTY: BannerInput = {
  title: '',
  subtitle: null,
  image_path: null,
  background: '#306E35',
  link_kind: 'promo',
  link_value: null,
  starts_at: null,
  ends_at: null,
  design: null,
  position: 0,
  active: true,
}
const GROUPS = { tous: 'Tous', vendre: 'Vendre', informer: 'Informer', fetes: 'Fêtes' } as const
const LINK_START: Partial<Record<Template, BannerInput['link_kind']>> = { promo: 'promo', star: 'product', shop: 'shop', category: 'category', notice: 'none' }

const findProducts: FindProducts = async (q, shop) =>
  (await search({ city: 'Ouagadougou', size: '30', tri: 'new', ...(q ? { q } : {}), ...(shop ? { shop } : {}) })).items.map((x) => ({ id: x.id, slug: x.slug, name: x.name, thumb: x.thumb, price: x.price }))

type Editing = { id?: string; input: BannerInput; design: Design | null }

/** Accueil et bannières : celles en ligne, puis huit modèles ou une image (maquettes L4-22 et L4-23). */
export function BannersPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('catalog.manage')
  const queryClient = useQueryClient()
  const [editing, setEditing] = useState<Editing | null>(null)
  const [picking, setPicking] = useState<keyof typeof GROUPS | null>(null)
  const [removing, setRemoving] = useState<Banner | null>(null)
  const banners = useQuery({ queryKey: ['banners'], queryFn: fetchBanners, enabled: allowed })
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['banners'] })
  const save = useMutation({
    mutationFn: (v: { id?: string; input: BannerInput }) => saveBanner(v.input, v.id),
    onSuccess: () => {
      setEditing(null)
      setPicking(null)
      return refresh()
    },
  })
  const swap = useMutation({
    mutationFn: async ([a, b]: [Banner, Banner]) => {
      await saveBanner({ ...toInput(a), position: b.position === a.position ? b.position + 1 : b.position }, a.id)
      await saveBanner({ ...toInput(b), position: a.position }, b.id)
    },
    onSettled: refresh,
  })
  const remove = useMutation({
    mutationFn: deleteBanner,
    onSuccess: () => {
      setRemoving(null)
      return refresh()
    },
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer le catalogue ».
      </p>
    )
  }
  const position = Math.max(0, ...(banners.data ?? []).map((b) => b.position)) + 1
  if (editing?.design) {
    return (
      <section className="mm-stack">
        <header className="mm-page-header">
          <h1>Bannière {TEMPLATES[editing.design.template].label}</h1>
        </header>
        <ModelEditor
          key={editing.design.template}
          editing={editing}
          design={editing.design}
          busy={save.isPending}
          error={save.error}
          onSave={(input) => save.mutate({ id: editing.id, input })}
          onBack={() => {
            save.reset()
            setEditing(null)
            setPicking('tous')
          }}
        />
      </section>
    )
  }
  if (picking && !editing) {
    const shown = (Object.keys(TEMPLATES) as Template[]).filter((t) => picking === 'tous' || TEMPLATES[t].group === picking)
    return (
      <section className="mm-stack">
        <header className="mm-page-header">
          <h1>Nouvelle bannière</h1>
          <span className="mm-row">
            <button type="button" className="mm-button mm-button--secondary" onClick={() => setPicking(null)}>
              Retour
            </button>
            <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing({ input: { ...EMPTY, position }, design: null })}>
              Partir d’une image
            </button>
          </span>
        </header>
        <div className="bn-chips" role="group" aria-label="Modèles">
          {(Object.keys(GROUPS) as (keyof typeof GROUPS)[]).map((g) => (
            <button key={g} type="button" aria-pressed={picking === g} onClick={() => setPicking(g)}>
              {GROUPS[g]}
            </button>
          ))}
        </div>
        <BannerGallery
          templates={shown}
          find={findProducts}
          source="burkibuy"
          note={(t) => SELLER_TEMPLATES.includes(t) && <Pill tone="ok">Aussi pour les vendeurs</Pill>}
          onPick={(design) => setEditing({ input: { ...EMPTY, position, link_kind: LINK_START[design.template] ?? 'newest' }, design })}
        />
      </section>
    )
  }
  const list = banners.data ?? []
  const error = banners.error ?? swap.error ?? (editing ? null : save.error)
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Accueil et bannières</h1>
        <button type="button" className="mm-button" onClick={() => setPicking('tous')}>
          Nouvelle bannière
        </button>
      </header>
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {banners.data?.length === 0 && <p className="mm-muted">Aucune bannière : l’accueil commence par les garanties.</p>}
      <div className="bn-gallery">
        {list.map((b, i) => {
          const design = readDesign(b.design_view ?? b.design)
          const over = b.ends_at != null && new Date(b.ends_at) <= new Date()
          const later = b.starts_at != null && new Date(b.starts_at) > new Date()
          return (
            <article key={b.id} className="mm-tile bn-item">
              {design ? (
                <BannerArt design={design} />
              ) : (
                <div className="bn-old" style={{ background: b.background }}>
                  {b.image_path && <img src={publicUrl(b.image_path)} alt="" />}
                </div>
              )}
              <div className="bn-item__line">
                <span>
                  <strong>{b.title}</strong>
                  {!design && b.subtitle && <RichText source={b.subtitle} className="mm-muted" />}
                  <small className="mm-muted">
                    Ouvre : {LINK_LABELS[b.link_kind]}
                    {later ? `. Dès le ${dateTime(b.starts_at)}` : ''}
                    {b.ends_at ? `. Fin le ${dateTime(b.ends_at)}` : ''}
                  </small>
                </span>
                <Pill tone={!b.active || over ? 'mute' : later ? 'info' : 'ok'}>{!b.active ? 'Masquée' : over ? 'Terminée' : later ? 'À venir' : 'En ligne'}</Pill>
              </div>
              <div className="bn-item__line">
                <label className="mm-checkbox">
                  <input type="checkbox" aria-label={`Afficher ${b.title}`} checked={b.active} disabled={save.isPending} onChange={(e) => save.mutate({ id: b.id, input: { ...toInput(b), active: e.target.checked } })} />
                  <span>Affichée</span>
                </label>
                <span className="mm-row">
                  <button type="button" className="mm-button mm-button--ghost" aria-label={`Monter ${b.title}`} disabled={i === 0 || swap.isPending} onClick={() => swap.mutate([b, list[i - 1]!])}>
                    <Icon name="up" size={18} />
                  </button>
                  <button type="button" className="mm-button mm-button--ghost" aria-label={`Descendre ${b.title}`} disabled={i === list.length - 1 || swap.isPending} onClick={() => swap.mutate([list[i + 1]!, b])}>
                    <Icon name="down" size={18} />
                  </button>
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing({ id: b.id, input: toInput(b), design })}>
                    Modifier
                  </button>
                  <button type="button" className="mm-button mm-button--ghost" aria-label={`Supprimer ${b.title}`} onClick={() => setRemoving(b)}>
                    <Icon name="trash" size={18} />
                  </button>
                </span>
              </div>
            </article>
          )
        })}
      </div>
      {removing && (
        <ConfirmDialog title="Supprimer cette bannière ?" confirm="Supprimer" busy={remove.isPending} error={remove.error} onConfirm={() => remove.mutate(removing.id)} onClose={() => setRemoving(null)}>
          <p>« {removing.title} » disparaît de l’accueil. Pour la garder, décochez plutôt « Affichée ».</p>
        </ConfirmDialog>
      )}
      {editing && <ImageForm editing={editing} setEditing={setEditing} busy={save.isPending} error={save.error} onSave={() => save.mutate(editing)} />}
      <SearchTrendsCard />
    </section>
  )
}

const toInput = ({ id: _id, design_view: _view, ...rest }: Banner): BannerInput => rest

function CategorySelect({ value, onChange }: { value: string | null; onChange: (id: string | null) => void }) {
  const q = useQuery({ queryKey: ['categories'], queryFn: listCategories })
  const all = q.data ?? []
  return (
    <select className="mm-select" aria-label="Catégorie" required value={value ?? ''} onChange={(e) => onChange(e.target.value || null)}>
      <option value="">Choisir…</option>
      {all
        .filter((c) => !c.parent_id)
        .flatMap((c) => [c, ...all.filter((x) => x.parent_id === c.id)])
        .map((c) => (
          <option key={c.id} value={c.id}>
            {c.parent_id ? '\u2003' : ''}
            {c.name}
          </option>
        ))}
    </select>
  )
}
const useOpenShops = (enabled: boolean) => useQuery({ queryKey: ['shops', 'banner'], queryFn: () => fetchShops('', 'open', 0), enabled })

function ModelEditor({ editing, design, busy, error, onSave, onBack }: { editing: Editing; design: Design; busy: boolean; error: Error | null; onSave: (input: BannerInput) => void; onBack: () => void }) {
  const [kind, setKind] = useState(editing.input.link_kind)
  const [category, setCategory] = useState(editing.input.link_kind === 'category' ? editing.input.link_value : null)
  const [starts, setStarts] = useState(editing.input.starts_at)
  const isShop = design.template === 'shop'
  const shops = useOpenShops(isShop)
  const value = (d: Design) => (kind === 'category' ? category : kind === 'product' ? (d.product_ids[0] ?? null) : kind === 'shop' ? (d.shop_id ?? null) : null)
  const links: BannerInput['link_kind'][] = ['promo', 'newest', 'shops', 'category', ...(design.template === 'delivery' || design.template === 'notice' ? [] : (['product'] as const)), ...(isShop ? (['shop'] as const) : []), 'none']
  return (
    <BannerEditor
      initial={design}
      find={findProducts}
      source="burkibuy"
      look="console"
      busy={busy}
      error={error}
      onBack={onBack}
      canSave={(d) => !['category', 'product', 'shop'].includes(kind) || Boolean(value(d))}
      onSave={(d) =>
        onSave({
          ...editing.input,
          // Titre, texte et fond gardés pour les anciennes versions de l'application.
          title: heading(d).slice(0, 60),
          subtitle: d.text?.trim() || null,
          image_path: null,
          background: COLORS[d.color].bg.toUpperCase(),
          link_kind: kind,
          link_value: value(d),
          starts_at: starts,
          ends_at: d.ends_at ?? null,
          design: toSave(d),
        })
      }
      extra={(d, set) => (
        <>
          {isShop && (
            <label>
              <span>Boutique</span>
              <select
                value={d.shop_id ?? ''}
                onChange={(e) => {
                  const s = shops.data?.items.find((x) => x.id === e.target.value)
                  set({ shop_id: s?.id ?? null, shop: s ? { id: s.id, name: s.name, logo_path: s.logo_path ?? null, rating: null, reviews: 0 } : null, products: [], product_ids: [] })
                }}
              >
                <option value="">Choisir…</option>
                {shops.data?.items.map((s) => (
                  <option key={s.id} value={s.id}>
                    {s.name}, {s.city}
                  </option>
                ))}
              </select>
            </label>
          )}
          <div className="bn-row">
            <label>
              <span>Ouvre</span>
              <select value={kind} onChange={(e) => setKind(e.target.value as BannerInput['link_kind'])}>
                {links.map((k) => (
                  <option key={k} value={k}>
                    {k === 'product' ? 'L’article choisi' : k === 'shop' ? 'La boutique' : LINK_LABELS[k]}
                  </option>
                ))}
              </select>
            </label>
            {kind === 'category' && (
              <label>
                <span>Catégorie</span>
                <CategorySelect value={category} onChange={setCategory} />
              </label>
            )}
            <label>
              <span>
                Début <small>vide : tout de suite</small>
              </span>
              <input type="datetime-local" aria-label="Début" value={toLocalInput(starts)} onChange={(e) => setStarts(fromLocalInput(e.target.value))} />
            </label>
          </div>
        </>
      )}
    />
  )
}

/** Bannière faite d'une image envoyée par l'équipe. */
function ImageForm({ editing, setEditing, busy, error, onSave }: { editing: Editing; setEditing: (e: Editing | null) => void; busy: boolean; error: Error | null; onSave: () => void }) {
  const set = (p: Partial<BannerInput>) => setEditing({ ...editing, input: { ...editing.input, ...p } })
  const f = editing.input
  const upload = useMutation({ mutationFn: uploadBannerImage, onSuccess: (path) => set({ image_path: path }) })
  const [q, setQ] = useState('')
  const products = useQuery({ queryKey: ['banner', 'products', 'link', q], queryFn: () => findProducts(q), enabled: f.link_kind === 'product' })
  const shops = useOpenShops(f.link_kind === 'shop')
  return (
    <div className="mm-dialog-backdrop">
      <form
        className="mm-dialog mm-stack"
        aria-label="Bannière"
        onSubmit={(e) => {
          e.preventDefault()
          onSave()
        }}
      >
        <h2>{editing.id ? 'Modifier la bannière' : 'Bannière à partir d’une image'}</h2>
        {(error ?? upload.error) && (
          <p className="mm-banner mm-banner--error" role="alert">
            {(error ?? upload.error)!.message}
          </p>
        )}
        <label className="mm-field">
          Titre
          <input className="mm-input" required maxLength={60} value={f.title} onChange={(e) => set({ title: e.target.value })} />
        </label>
        <RichTextEditor label="Sous-titre" maxLength={120} rows={2} value={f.subtitle ?? ''} onChange={(v) => set({ subtitle: v || null })} />
        <label className="mm-field">
          Ouvre
          <select className="mm-select" value={f.link_kind} onChange={(e) => set({ link_kind: e.target.value as BannerInput['link_kind'], link_value: null })}>
            {Object.entries(LINK_LABELS).map(([k, l]) => (
              <option key={k} value={k}>
                {l}
              </option>
            ))}
          </select>
        </label>
        {f.link_kind === 'category' && (
          <label className="mm-field">
            Catégorie
            <CategorySelect value={f.link_value} onChange={(link_value) => set({ link_value })} />
          </label>
        )}
        {f.link_kind === 'shop' && (
          <label className="mm-field">
            Boutique
            <select className="mm-select" required value={f.link_value ?? ''} onChange={(e) => set({ link_value: e.target.value || null })}>
              <option value="">Choisir…</option>
              {shops.data?.items.map((s) => (
                <option key={s.id} value={s.id}>
                  {s.name}
                </option>
              ))}
            </select>
          </label>
        )}
        {f.link_kind === 'product' && (
          <label className="mm-field">
            Article
            <input className="mm-input" type="search" placeholder="Chercher un article" aria-label="Chercher un article" value={q} onChange={(e) => setQ(e.target.value)} />
            <select className="mm-select" required aria-label="Article" value={f.link_value ?? ''} onChange={(e) => set({ link_value: e.target.value || null })}>
              <option value="">Choisir…</option>
              {f.link_value && !products.data?.some((p) => p.id === f.link_value) && <option value={f.link_value}>Article déjà choisi</option>}
              {products.data?.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className="mm-field">
          Image (facultative)
          <input type="file" accept="image/png,image/jpeg" onChange={(e) => e.target.files?.[0] && upload.mutate(e.target.files[0])} />
        </label>
        {f.image_path && <img src={publicUrl(f.image_path)} alt="Image de la bannière" style={{ maxHeight: 120, objectFit: 'contain' }} />}
        <div className="mm-row">
          <button type="submit" className="mm-button" disabled={busy || upload.isPending}>
            Enregistrer
          </button>
          <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(null)}>
            Annuler
          </button>
        </div>
      </form>
    </div>
  )
}
