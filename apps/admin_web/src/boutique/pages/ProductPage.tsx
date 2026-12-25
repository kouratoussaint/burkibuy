import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { type DragEvent, useEffect, useRef, useState } from 'react'
import { useBlocker, useNavigate, useParams } from 'react-router'
import { closeNames, slugify } from '../../features/catalog/helpers'
import { AUTO_SIZES, dayToInstant, instantToDay, parseFcfa } from '../../features/catalog/api'
import { imageUrl, rpc, SiteError } from '../../site/api'
import { childrenOf, rootCategories, useSite } from '../../site/context'
import { discountPercent, money } from '../../site/format'
import { Failed, Loading, Notice } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { addPhoto, type BrandChoice, deletePhotos, getBrands, getMyProduct, KEY, type ProductDetail, setProductStatus, setStock, useMarketInfo } from '../api'
import { useShop } from '../BoutiqueLayout'
import { currentPrice, earnings, moved, rate } from '../logic'
import { Box, Confirm, Field, Head, Line, PickImage, Two } from '../parts'

/** Ajouter ou modifier un article (maquettes WEB-V-Article et WEB-M-V-Article). */
export function SellerProductPage() {
  const { id } = useParams()
  const query = useQuery({ queryKey: [KEY, 'product', id], queryFn: () => getMyProduct(id!), enabled: Boolean(id), staleTime: Infinity, gcTime: 0 })
  usePageTitle(id ? 'Modifier un article' : 'Ajouter un article')
  if (!id) return <Editor key="nouveau" product={null} />
  if (query.isPending) return <Loading cards={3} />
  if (query.isError) return <Failed error={query.error} retry={() => void query.refetch()} />
  return <Editor key={`${id}-${query.dataUpdatedAt}`} product={query.data} />
}

interface PhotoItem {
  key: string
  url: string
  id?: string
  file?: File
}
interface Color {
  name: string
  hex: string | null
  from?: string
}
const digits = (s: string, max: number) => (/^\d+$/.test(s.trim()) && Number(s) <= max ? Number(s) : null)

function Editor({ product: p }: { product: ProductDetail | null }) {
  const shop = useShop()
  const { menu, notify } = useSite()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const market = useMarketInfo().data
  const maxPhotos = market?.max_photos ?? 10

  const [name, setName] = useState(p?.name ?? '')
  const [description, setDescription] = useState(p?.description ?? '')
  const category = menu.categories.find((c) => c.id === p?.category_id)
  const [picked, setPicked] = useState<{ root: string; type: string } | null>(null)
  const root = picked?.root ?? (category?.parent_id ? (menu.categories.find((c) => c.id === category.parent_id)?.parent_id ?? category.parent_id) : (p?.category_id ?? ''))
  const type = picked?.type ?? (category?.parent_id ? category.id : '')
  const types = root ? childrenOf(menu, root, true) : []
  const [brand, setBrand] = useState(p?.brand ?? null)
  const [price, setPrice] = useState(p?.price_fcfa == null ? '' : String(p.price_fcfa))
  const [promo, setPromo] = useState(p?.promo_price_fcfa == null ? '' : String(p.promo_price_fcfa))
  const [start, setStart] = useState(instantToDay(p?.promo_starts_at ?? null, false))
  const [end, setEnd] = useState(instantToDay(p?.promo_ends_at ?? null, true))
  const [stock, setStockText] = useState(p ? String(Math.max(p.stock.available, 0)) : '')
  const [threshold, setThreshold] = useState(p ? String(p.stock.reorder_threshold) : '')
  const [photos, setPhotos] = useState<PhotoItem[]>(() => p?.photos.map((x) => ({ key: x.id, id: x.id, url: imageUrl(x.path) })) ?? [])
  const [colors, setColors] = useState<Color[]>(() => p?.colors.map((c) => ({ name: c.name, hex: c.hex, from: c.name })) ?? [])
  const [sizes, setSizes] = useState<string[]>(p?.sizes ?? [])
  const [sizePrices, setSizePrices] = useState<Record<string, string>>(() => Object.fromEntries(Object.entries(p?.size_prices ?? {}).map(([k, v]) => [k, String(v)])))
  const [dirty, setDirty] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [progress, setProgress] = useState<string | null>(null)
  const errorRef = useRef<HTMLDivElement>(null)
  const saved = useRef(false)

  const urls = useRef<string[]>([])
  useEffect(() => {
    const list = urls.current
    return () => list.forEach((u) => URL.revokeObjectURL(u))
  }, [])
  const edit = <T,>(set: (v: T) => void) => (v: T) => {
    setDirty(true)
    setError(null)
    set(v)
  }
  const blocker = useBlocker(({ currentLocation, nextLocation }) => dirty && !saved.current && currentLocation.pathname !== nextLocation.pathname)
  useEffect(() => {
    if (!dirty) return
    const warn = (e: BeforeUnloadEvent) => e.preventDefault()
    window.addEventListener('beforeunload', warn)
    return () => window.removeEventListener('beforeunload', warn)
  }, [dirty])

  const priceN = parseFcfa(price)
  const promoN = parseFcfa(promo)
  const shown = currentPrice({
    price_fcfa: Number.isNaN(priceN) ? null : priceN,
    promo_price_fcfa: Number.isNaN(promoN) ? null : promoN,
    promo_starts_at: dayToInstant(start, false),
    promo_ends_at: dayToInstant(end, true),
  })
  const { fee, gain } = earnings(shown.price ?? 0, shop.commission_rate)

  /** Première saisie à corriger, ou null. */
  function check(publish: boolean): string | null {
    if (!name.trim()) return 'Donnez un nom à votre article.'
    if (Number.isNaN(priceN)) return 'Prix de vente : des chiffres seulement.'
    if (Number.isNaN(promoN)) return 'Prix promo : des chiffres seulement.'
    if (publish && priceN == null && !Object.values(sizePrices).some((v) => parseFcfa(v))) return 'Indiquez un prix pour mettre l’article en vente.'
    if (promoN != null && (priceN == null || promoN >= priceN)) return 'Le prix promo doit être plus bas que le prix de vente.'
    if (start && end && end < start) return 'La promotion finit avant de commencer.'
    if (stock.trim() && digits(stock, 100_000) == null) return 'Quantité disponible : un nombre entre 0 et 100 000.'
    if (threshold.trim() && digits(threshold, 100_000) == null) return 'Alerte de stock : un nombre entre 0 et 100 000.'
    if (colors.some((c) => !c.name.trim())) return 'Donnez un nom à chaque couleur.'
    if (new Set(colors.map((c) => c.name.trim().toLowerCase())).size !== colors.length) return 'Deux couleurs portent le même nom.'
    if (sizes.some((s) => sizePrices[s]?.trim() && !parseFcfa(sizePrices[s]))) return 'Prix par taille : des chiffres seulement.'
    return null
  }

  const save = useMutation({
    mutationFn: async (target: 'published' | 'draft' | 'keep') => {
      const wrong = check(target === 'published' || (target === 'keep' && p?.status === 'published'))
      if (wrong) throw new SiteError(wrong)
      setProgress('Enregistrement…')
      // Marque proposée : créée seulement si l'article est enregistré.
      const brandId = brand && !brand.id ? (await rpc<BrandChoice>('propose_brand', { p_name: brand.name })).id : (brand?.id ?? null)
      const fields = {
        name: name.trim(),
        description: description.trim() || null,
        category_id: type || root || null,
        ...(brand?.name === p?.brand?.name ? {} : { brand_id: brandId }),
        price_fcfa: priceN,
        promo_price_fcfa: promoN,
        promo_starts_at: promoN == null ? null : dayToInstant(start, false),
        promo_ends_at: promoN == null ? null : dayToInstant(end, true),
      }
      const options = {
        p_colors: colors.map((c) => ({ name: c.name.trim(), hex: c.hex, ...(c.from ? { from: c.from } : {}) })),
        p_sizes: sizes,
        p_size_prices: Object.fromEntries(sizes.flatMap((s) => (parseFcfa(sizePrices[s] ?? '') ? [[s, parseFcfa(sizePrices[s]!)]] : []))),
      }
      let id = p?.id
      if (!p) {
        const r = await rpc<{ id: string }>('create_product_full', { p_product: { ...fields, shop_id: shop.id }, ...options, p_stock: digits(stock, 100_000) ?? 0, p_threshold: digits(threshold, 100_000) ?? 0 })
        id = r.id
      } else {
        // Une fiche en vente garde son état jusqu'au bout : on ne publie ou retire qu'à la fin.
        await rpc('save_shop_product', { p_product_id: p.id, p_changes: fields })
        await rpc('set_product_options', { p_product_id: p.id, ...options })
        const n = digits(stock, 100_000)
        if (n != null && n !== p.stock.available) await setStock(p.id, n)
        const t = digits(threshold, 100_000) ?? 0
        if (t !== p.stock.reorder_threshold) await rpc('stock_set_threshold', { p_product_id: p.id, p_threshold: t })
      }
      // L'article existe : une photo qui ne part pas ne fait pas perdre la saisie.
      let photoError: string | null = null
      try {
        const kept = new Set(photos.flatMap((x) => (x.id ? [x.id] : [])))
        const gone = (p?.photos ?? []).filter((x) => !kept.has(x.id)).map((x) => x.id)
        if (gone.length) await deletePhotos(id!, gone)
        const ids: string[] = []
        const fresh = photos.filter((x) => x.file).length
        let k = 0
        for (const [i, x] of photos.entries()) {
          if (x.file) {
            setProgress(`Photo ${++k} sur ${fresh}…`)
            ids.push(await addPhoto(id!, x.file, i + 1))
          } else ids.push(x.id!)
        }
        const before = (p?.photos ?? []).filter((x) => kept.has(x.id)).map((x) => x.id)
        if (ids.length > 1 && ids.join() !== before.join()) await rpc('admin_reorder_media', { p_product_id: id, p_ids: ids })
      } catch (e) {
        photoError = e instanceof Error ? e.message : 'Une photo n’a pas pu être envoyée.'
      }
      if (photoError && !p) return { id: id!, photoError, live: false }
      if (target !== 'keep' && target !== (p?.status ?? 'draft')) await setProductStatus(id!, target)
      return { id: id!, photoError, live: target === 'published' || (target === 'keep' && p?.status === 'published') }
    },
    onSuccess: async (r) => {
      saved.current = true
      setDirty(false)
      await queryClient.invalidateQueries({ queryKey: [KEY, 'products'] })
      await queryClient.invalidateQueries({ queryKey: [KEY, 'brands'] })
      await queryClient.invalidateQueries({ queryKey: ['site'] })
      if (r.photoError) {
        notify(`${r.photoError} ${r.live ? 'Le reste est enregistré.' : 'L’article est gardé en brouillon.'}`)
        await queryClient.invalidateQueries({ queryKey: [KEY, 'product', r.id] })
        void navigate(`/ma-boutique/articles/${r.id}`, { replace: true })
        return
      }
      notify(r.live ? `${name.trim()} est en vente.` : 'Article enregistré.')
      void navigate('/ma-boutique/articles')
    },
    onError: (e) => {
      setError(e.message)
      requestAnimationFrame(() => errorRef.current?.scrollIntoView?.({ block: 'center', behavior: 'smooth' }))
    },
    onSettled: () => setProgress(null),
  })
  const run = (target: 'published' | 'draft' | 'keep') => {
    setError(null)
    save.mutate(target)
  }

  const addFiles = (files: File[]) => {
    const images = files.filter((f) => ['image/jpeg', 'image/png', 'image/webp'].includes(f.type))
    if (images.length < files.length) notify('Choisissez des images JPEG, PNG ou WebP.')
    const room = maxPhotos > 0 ? maxPhotos - photos.length : images.length
    if (images.length > room) notify(`${maxPhotos} photos au plus.`)
    const next = images.slice(0, Math.max(room, 0)).map((file) => {
      const url = URL.createObjectURL(file)
      urls.current.push(url)
      return { key: crypto.randomUUID(), url, file }
    })
    if (next.length) edit(setPhotos)([...photos, ...next])
  }

  const live = p?.status === 'published'
  const busy = save.isPending
  const actions = (
    <div className="b-save">
      {live ? (
        <>
          <button type="button" className="s-btn s-btn--soft" disabled={busy} onClick={() => run('draft')}>
            Retirer de la vente
          </button>
          <button type="button" className="s-btn s-btn--yellow" disabled={busy} onClick={() => run('keep')}>
            {progress ?? 'Enregistrer'}
          </button>
        </>
      ) : (
        <>
          <button type="button" className="s-btn s-btn--soft" disabled={busy} onClick={() => run(p?.status === 'archived' ? 'keep' : 'draft')}>
            {p?.status === 'archived' ? 'Enregistrer' : 'Garder en brouillon'}
          </button>
          <button type="button" className="s-btn s-btn--yellow" disabled={busy || Boolean(p?.withdrawn_reason)} onClick={() => run('published')}>
            {progress ?? 'Publier'}
          </button>
        </>
      )}
    </div>
  )
  return (
    <>
      <Head title={p ? p.name : 'Ajouter un article'} sub={p ? (live ? 'En ligne' : p.status === 'archived' ? 'Archivé' : 'Brouillon') : 'En vente dès la publication'} back={{ to: '/ma-boutique/articles', label: 'Mes articles' }} />
      {p?.withdrawn_reason && (
        <Notice>
          <b>Article retiré par BurkiBuy.</b> Motif : {p.withdrawn_reason}
        </Notice>
      )}
      <Two
        main={
          <>
            <Photos photos={photos} max={maxPhotos} onAdd={addFiles} onChange={edit(setPhotos)} />
            <Box title="Informations">
              <div className="b-fields">
                <Field label="Nom de l’article" wide>
                  {(id) => <input id={id} value={name} maxLength={120} placeholder="Ex. Robe longue brodée" onChange={(e) => edit(setName)(e.target.value)} />}
                </Field>
                <Field label="Produits">
                  {(id) => (
                    <select id={id} value={root} onChange={(e) => edit(setPicked)({ root: e.target.value, type: '' })}>
                      <option value="">Choisir</option>
                      {rootCategories(menu).map((c) => (
                        <option key={c.id} value={c.id}>
                          {c.name}
                        </option>
                      ))}
                    </select>
                  )}
                </Field>
                {types.length > 0 && (
                  <Field label="Type">
                    {(id) => (
                      <select id={id} value={type} onChange={(e) => edit(setPicked)({ root, type: e.target.value })}>
                        <option value="">Choisir</option>
                        {types.map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.name}
                          </option>
                        ))}
                      </select>
                    )}
                  </Field>
                )}
                <BrandField brand={brand} onChange={edit(setBrand)} proposals={market?.brand_proposals ?? false} />
                <Field label="Description" wide>
                  {(id) => <textarea id={id} rows={5} maxLength={4000} value={description} placeholder="Matière, dimensions, conseils d’entretien…" onChange={(e) => edit(setDescription)(e.target.value)} />}
                </Field>
              </div>
            </Box>
            <Options colors={colors} setColors={edit(setColors)} sizes={sizes} setSizes={edit(setSizes)} prices={sizePrices} setPrices={edit(setSizePrices)} />
            <Box title="Stock">
              <div className="b-fields">
                <Field label="Quantité disponible">{(id) => <input id={id} inputMode="numeric" value={stock} placeholder="0" onChange={(e) => edit(setStockText)(e.target.value)} />}</Field>
                <Field label="Me prévenir à partir de">{(id) => <input id={id} inputMode="numeric" value={threshold} placeholder="0" onChange={(e) => edit(setThreshold)(e.target.value)} />}</Field>
              </div>
            </Box>
          </>
        }
        side={
          <>
            <Box title="Prix">
              <div className="b-fields">
                <Field label="Prix de vente" suffix="F">
                  {(id) => <input id={id} inputMode="numeric" value={price} placeholder="0" onChange={(e) => edit(setPrice)(e.target.value)} />}
                </Field>
                <Field label="Prix promo (facultatif)" suffix="F">
                  {(id) => <input id={id} inputMode="numeric" value={promo} onChange={(e) => edit(setPromo)(e.target.value)} />}
                </Field>
                {promo.trim() && (
                  <>
                    <Field label="Début">{(id) => <input id={id} type="date" value={start} onChange={(e) => edit(setStart)(e.target.value)} />}</Field>
                    <Field label="Fin">{(id) => <input id={id} type="date" value={end} onChange={(e) => edit(setEnd)(e.target.value)} />}</Field>
                  </>
                )}
              </div>
              {shown.price != null && shown.price > 0 && (
                <div className="b-gain">
                  <Line label="Le client paie" value={money(shown.price)} />
                  {shop.commission_rate != null && <Line label={`Commission BurkiBuy, ${rate(shop.commission_rate)}`} value={`−${money(fee)}`} />}
                  <Line label="Vous gagnez" value={money(gain)} strong />
                </div>
              )}
            </Box>
            <Box title="Ce que voit le client" className="b-preview">
              <article className="s-card" aria-label="Aperçu">
                <div className="s-card__pic">
                  {photos[0] ? <img src={photos[0].url} alt="" /> : <span className="s-nopic" />}
                  {shown.old && shown.price != null && <span className="s-off">−{discountPercent(shown.price, shown.old)} %</span>}
                </div>
                <span className="s-card__brand">{brand && !brand.pending ? brand.name : shop.name}</span>
                <span className="s-card__name">{name.trim() || 'Nom de l’article'}</span>
                <div className="s-card__price">
                  <b className={shown.old ? 'is-promo' : undefined}>{shown.price == null ? 'Prix' : money(shown.price)}</b>
                  {shown.old && <s>{money(shown.old)}</s>}
                </div>
              </article>
            </Box>
            <div ref={errorRef}>{error && <Notice>{error}</Notice>}</div>
            {actions}
          </>
        }
      />
      {blocker.state === 'blocked' && (
        <Confirm title="Quitter sans enregistrer ?" text="Ce que vous avez saisi sera perdu." action="Quitter" danger onClose={() => blocker.reset()} onYes={() => blocker.proceed()} />
      )}
    </>
  )
}

/** Marque : choisie dans la liste, ou proposée quand elle n'y est pas. */
function BrandField({ brand, onChange, proposals }: { brand: BrandChoice | null; onChange: (b: BrandChoice | null) => void; proposals: boolean }) {
  const brands = useQuery({ queryKey: [KEY, 'brands'], queryFn: getBrands, staleTime: 300_000 })
  const [text, setText] = useState('')
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const all = brands.data ?? []
  const typed = text.trim().replace(/\s+/g, ' ')
  const key = slugify(typed)
  const starts = all.filter((b) => slugify(b.name).startsWith(key))
  const found = [...new Set([...starts, ...all.filter((b) => slugify(b.name).includes(key)), ...closeNames(typed, all)])].slice(0, 8)
  const known = all.some((b) => slugify(b.name) === key)
  const choose = (b: BrandChoice) => {
    onChange(b)
    setText('')
    setOpen(false)
  }
  if (!brand && brands.isSuccess && all.length === 0 && !proposals) return null
  return (
    <div className="b-field b-brand" ref={box} onBlur={(e) => !box.current?.contains(e.relatedTarget) && setOpen(false)}>
      <label htmlFor="b-brand">Marque (facultatif)</label>
      {brand ? (
        <div className="b-chips">
          <span className="b-chip">
            {brand.name}
            <button type="button" id="b-brand" aria-label={`Retirer la marque ${brand.name}`} onClick={() => onChange(null)}>
              <SiteIcon name="x" size={15} />
            </button>
          </span>
        </div>
      ) : (
        <span>
          <input
            id="b-brand"
            autoComplete="off"
            maxLength={60}
            placeholder="Ex. Faso Danfani"
            value={text}
            aria-expanded={open}
            aria-controls="b-brands"
            onFocus={() => setOpen(true)}
            onChange={(e) => {
              setText(e.target.value)
              setOpen(true)
            }}
            onKeyDown={(e) => {
              if (e.key === 'Escape') setOpen(false)
              if (e.key !== 'Enter') return
              e.preventDefault()
              const same = all.find((b) => slugify(b.name) === key)
              if (typed && same) choose(same)
            }}
          />
          {open && (found.length > 0 || typed) && (
            <span className="b-options" id="b-brands">
              {found.map((b) => (
                <button key={b.id} type="button" onClick={() => choose(b)}>
                  {b.name}
                  {b.pending && <small>En attente</small>}
                </button>
              ))}
              {key && !known && proposals && (
                <button type="button" className="b-options__new" onClick={() => choose({ name: typed, pending: true })}>
                  <SiteIcon name="plus" size={17} />
                  Proposer « {typed} »
                </button>
              )}
              {found.length === 0 && !proposals && <small>Cette marque n’est pas dans la liste.</small>}
            </span>
          )}
        </span>
      )}
      {brand?.pending && <small>BurkiBuy vérifie cette marque. En attendant, votre article se vend normalement.</small>}
    </div>
  )
}

function Photos({ photos, max, onAdd, onChange }: { photos: PhotoItem[]; max: number; onAdd: (f: File[]) => void; onChange: (p: PhotoItem[]) => void }) {
  const [from, setFrom] = useState<number | null>(null)
  const drop = (e: DragEvent, to: number) => {
    e.preventDefault()
    e.stopPropagation()
    if (e.dataTransfer.files.length) onAdd([...e.dataTransfer.files])
    else if (from != null) onChange(moved(photos, from, to))
    setFrom(null)
  }
  return (
    <Box title="Photos">
      <div className="b-photos" onDragOver={(e) => e.preventDefault()} onDrop={(e) => drop(e, photos.length - 1)}>
        {photos.map((x, i) => (
          <div
            key={x.key}
            className={`b-photo${i === 0 ? ' is-main' : ''}${from === i ? ' is-moving' : ''}`}
            draggable
            onDragStart={(e) => {
              e.dataTransfer.effectAllowed = 'move'
              setFrom(i)
            }}
            onDragEnd={() => setFrom(null)}
            onDragOver={(e) => e.preventDefault()}
            onDrop={(e) => drop(e, i)}
          >
            <img src={x.url} alt={`Photo ${i + 1}`} draggable={false} />
            {i === 0 && <span className="b-photo__main">Principale</span>}
            <button type="button" className="b-photo__x" aria-label={`Retirer la photo ${i + 1}`} onClick={() => onChange(photos.filter((_, k) => k !== i))}>
              <SiteIcon name="x" size={16} />
            </button>
            {i > 0 && (
              <button type="button" className="b-photo__up" aria-label={`Avancer la photo ${i + 1}`} onClick={() => onChange(moved(photos, i, i - 1))}>
                <SiteIcon name="back" size={16} />
              </button>
            )}
          </div>
        ))}
        {(max === 0 || photos.length < max) && (
          <PickImage multiple className="b-photo b-photo--add" label="Ajouter des photos" onPick={onAdd}>
            <SiteIcon name="upload" size={26} />
            Ajouter
          </PickImage>
        )}
      </div>
      <small>
        {max > 0 ? `${max} photos au plus. ` : ''}La première est la principale. Glissez-les, ou touchez la flèche, pour changer l’ordre.
      </small>
    </Box>
  )
}

const PALETTE: [string, string][] = [
  ['Noir', '#111827'],
  ['Blanc', '#FFFFFF'],
  ['Gris', '#9CA3AF'],
  ['Rouge', '#B91C1C'],
  ['Bleu', '#2F53C3'],
  ['Vert', '#306E35'],
  ['Jaune', '#EDC307'],
  ['Orange', '#EA7317'],
  ['Marron', '#7C4A21'],
  ['Beige', '#E7D8B9'],
  ['Rose', '#F08AB4'],
  ['Violet', '#6D28D9'],
]
function Options({ colors, setColors, sizes, setSizes, prices, setPrices }: { colors: Color[]; setColors: (c: Color[]) => void; sizes: string[]; setSizes: (s: string[]) => void; prices: Record<string, string>; setPrices: (p: Record<string, string>) => void }) {
  const { notify } = useSite()
  const [adding, setAdding] = useState<'color' | 'size' | null>(null)
  const [text, setText] = useState('')
  const [hex, setHex] = useState('#306E35')
  const has = (n: string) => colors.some((c) => c.name.toLowerCase() === n.toLowerCase())
  const addColor = (name: string, h: string) => {
    const n = name.trim()
    if (!n) return
    if (has(n)) return notify('Cette couleur est déjà dans la liste.')
    if (colors.length >= 20) return notify('20 couleurs au plus.')
    setColors([...colors, { name: n, hex: h.toUpperCase() }])
    setText('')
    setAdding(null)
  }
  const addSize = () => {
    const s = text.trim().toUpperCase()
    if (!s) return
    if (!sizes.includes(s)) {
      if (sizes.length >= 30) return notify('30 tailles au plus.')
      setSizes([...sizes, s])
    }
    setText('')
  }
  const listed = [...AUTO_SIZES.slice(0, 5), ...sizes.filter((s) => !(AUTO_SIZES.slice(0, 5) as readonly string[]).includes(s))]
  const order = (l: string[]) => [...listed.filter((s) => l.includes(s))]
  return (
    <Box title="Couleurs et tailles">
      <span className="b-label">Couleurs</span>
      <div className="b-chips">
        {colors.map((c, i) => (
          <span key={c.from ?? c.name} className="b-chip">
            <i style={{ background: c.hex ?? 'transparent' }} />
            {c.name}
            <button type="button" aria-label={`Retirer ${c.name}`} onClick={() => setColors(colors.filter((_, k) => k !== i))}>
              <SiteIcon name="x" size={15} />
            </button>
          </span>
        ))}
        <button type="button" className="b-chip b-chip--add" aria-expanded={adding === 'color'} onClick={() => setAdding(adding === 'color' ? null : 'color')}>
          <SiteIcon name="plus" size={17} />
          Couleur
        </button>
      </div>
      {adding === 'color' && (
        <div className="b-adder">
          <div className="b-chips">
            {PALETTE.filter(([n]) => !has(n)).map(([n, h]) => (
              <button key={n} type="button" className="b-chip" onClick={() => addColor(n, h)}>
                <i style={{ background: h }} />
                {n}
              </button>
            ))}
          </div>
          <form
            className="b-inline"
            onSubmit={(e) => {
              e.preventDefault()
              addColor(text, hex)
            }}
          >
            <input type="color" aria-label="Teinte" value={hex} onChange={(e) => setHex(e.target.value)} />
            <input className="s-input" aria-label="Nom de la couleur" placeholder="Autre couleur, ex. Turquoise" maxLength={40} value={text} onChange={(e) => setText(e.target.value)} />
            <button type="submit" className="s-btn s-btn--soft">
              Ajouter
            </button>
          </form>
        </div>
      )}
      <span className="b-label">Tailles</span>
      <div className="b-chips">
        {listed.map((s) => (
          <label key={s} className={sizes.includes(s) ? 'b-size is-on' : 'b-size'}>
            <input type="checkbox" className="s-hidden" checked={sizes.includes(s)} onChange={(e) => setSizes(order(e.target.checked ? [...sizes, s] : sizes.filter((x) => x !== s)))} />
            {s}
          </label>
        ))}
        {adding === 'size' ? (
          <form
            className="b-inline"
            onSubmit={(e) => {
              e.preventDefault()
              addSize()
            }}
          >
            <input className="s-input" autoFocus aria-label="Autre taille" placeholder="Ex. 38" maxLength={20} value={text} onChange={(e) => setText(e.target.value)} />
            <button type="submit" className="s-btn s-btn--soft">
              Ajouter
            </button>
          </form>
        ) : (
          <button
            type="button"
            className="b-chip b-chip--add"
            onClick={() => {
              setText('')
              setAdding('size')
            }}
          >
            <SiteIcon name="plus" size={17} />
            Autre
          </button>
        )}
      </div>
      {sizes.length > 0 && (
        <details className="b-details" open={Object.keys(prices).some((s) => sizes.includes(s) && prices[s]) || undefined}>
          <summary>Prix par taille (facultatif)</summary>
          <div className="b-fields b-fields--small">
            {sizes.map((s) => (
              <Field key={s} label={`Taille ${s}`} suffix="F">
                {(id) => <input id={id} inputMode="numeric" placeholder="Prix de l’article" value={prices[s] ?? ''} onChange={(e) => setPrices({ ...prices, [s]: e.target.value })} />}
              </Field>
            ))}
          </div>
        </details>
      )}
    </Box>
  )
}
