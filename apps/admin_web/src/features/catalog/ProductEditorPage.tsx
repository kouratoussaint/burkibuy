import { RichTextEditor } from '../../ui/RichText'
import { usePublicSettings } from '../../lib/publicSettings'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useMemo, useRef, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { usePersonalizationEnabled } from '../../lib/features'
import { Icon } from '../../ui/Icon'
import { ImageViewer } from '../../ui/ImageViewer'
import { Card, CardTitle, Pill, type Tone } from '../../ui/ui'
import {
  createProductFull,
  dayToInstant,
  deleteMedia,
  deleteMediaMany,
  getProduct,
  getProductOptions,
  instantToDay,
  listBrands,
  listCategories,
  listMedia,
  reorderMedia,
  listVariants,
  parseFcfa,
  publicUrl,
  setMediaColor,
  setProductOptions,
  updateMedia,
  updateProduct,
  uploadMedia,
  type ColorInput,
  type Media,
  type Product,
  type ProductOptions,
} from './api'
import { MEDIA_KIND_LABELS, normalizeHex, prepareImage, slugify, STATUS_LABELS, type MediaKind } from './helpers'
import { CategoryOptions } from './CategoryOptions'
import { HistoryDialog, StockDialog } from './StocksTab'
import { ProductCostCard, ProductReceiptsCard } from '../purchases/ProductCostCard'

/**
 * Fiche article (maquette SG-W-Article, D73) : un article a un stock global, des couleurs, des tailles et, si besoin,
 * un prix par taille ; une photo peut être rattachée à une couleur. Le serveur tient les combinaisons couleur × taille
 * (panier, commandes, reçus) ; l'équipe ne les voit plus une à une.
 */
export function ProductEditorPage() {
  const { id } = useParams()
  const isNew = !id || id === 'nouveau'
  const product = useQuery({ queryKey: ['catalog', 'product', id], queryFn: () => getProduct(id!), enabled: !isNew })
  const options = useQuery({
    queryKey: ['catalog', 'options', id],
    queryFn: () => getProductOptions(id!),
    enabled: !isNew,
  })

  if (!isNew && (product.isPending || options.isPending)) return <p>Chargement…</p>
  if (!isNew && (product.isError || options.isError))
    return (
      <p role="alert" className="mm-banner mm-banner--error">
        {(product.error ?? options.error)!.message}
      </p>
    )
  return (
    <Editor key={`${id ?? 'nouveau'}`} product={isNew ? null : product.data!} options={isNew ? null : options.data!} />
  )
}

interface ColorRow {
  key: number
  name: string
  hex: string
  /** Nom enregistré (null = couleur nouvelle) : sert à suivre un renommage. */
  saved: string | null
  photos: number
}

const STOCK_TONE: Record<string, Tone> = { ok: 'ok', reorder: 'warn', out: 'bad', shortage: 'bad' }
const STOCK_LABEL: Record<string, string> = { ok: 'OK', reorder: 'Stock bas', out: 'Épuisé', shortage: 'À commander' }
const stockAlert = (s: ProductOptions['stock']) =>
  s.available < 0 ? 'shortage' : s.available === 0 ? 'out' : s.available <= s.reorder_threshold ? 'reorder' : 'ok'

let colorKey = 0

function Editor({ product, options }: { product: Product | null; options: ProductOptions | null }) {
  const shopSettings = usePublicSettings()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const { permissions } = useSession()
  const canStock = permissions.has('stock.manage')
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories })
  const brands = useQuery({ queryKey: ['catalog', 'brands'], queryFn: listBrands })
  const [brandId, setBrandId] = useState(product?.brand_id ?? '')
  const [name, setName] = useState(product?.name ?? '')
  const [slug, setSlug] = useState(product?.slug ?? '')
  const [slugTouched, setSlugTouched] = useState(Boolean(product))
  const [categoryId, setCategoryId] = useState(product?.category_id ?? '')
  const [description, setDescription] = useState(product?.description ?? '')
  const [kind, setKind] = useState(product?.product_kind ?? '')
  const [position, setPosition] = useState(product?.position ?? 0)
  const [price, setPrice] = useState(product?.price_fcfa?.toString() ?? '')
  const [promo, setPromo] = useState(product?.promo_price_fcfa?.toString() ?? '')
  const [promoStart, setPromoStart] = useState(instantToDay(product?.promo_starts_at ?? null, false))
  const [promoEnd, setPromoEnd] = useState(instantToDay(product?.promo_ends_at ?? null, true))
  const [colors, setColors] = useState<ColorRow[]>(() =>
    (options?.colors ?? []).map((c) => ({
      key: ++colorKey,
      name: c.name,
      hex: c.hex ?? '#111827',
      saved: c.name,
      photos: c.photos ?? 0,
    })),
  )
  const [sizes, setSizes] = useState<string[]>(options?.sizes ?? [])
  const [customSize, setCustomSize] = useState('')
  const [sizePrices, setSizePrices] = useState<Record<string, string>>(() =>
    Object.fromEntries(Object.entries(options?.size_prices ?? {}).map(([k, v]) => [k, String(v)])),
  )
  const [startStock, setStartStock] = useState('')
  const [startThreshold, setStartThreshold] = useState('')
  const [stockAction, setStockAction] = useState<'receive' | 'count' | 'threshold' | 'history' | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const [saved, setSaved] = useState(false)

  const priceValue = parseFcfa(price)
  const promoValue = parseFcfa(promo)
  const priceError = Number.isNaN(priceValue) ? 'Montant en FCFA.' : null
  const promoError = Number.isNaN(promoValue)
    ? 'Montant en FCFA.'
    : promoValue !== null && priceValue !== null && !Number.isNaN(priceValue) && promoValue >= priceValue
      ? 'Inférieur au prix de vente.'
      : null
  const named = colors.filter((c) => c.name.trim())
  const dupColor = new Set(named.map((c) => c.name.trim().toLowerCase())).size !== named.length
  const sizePriceErrors = sizes.filter((s) => sizePrices[s]?.trim() && Number.isNaN(parseFcfa(sizePrices[s]!)))
  // Tailles et teintes proposées : Paramètres › Catalogue et clients (lot F2).
  const allSizes = [...shopSettings.sizes, ...sizes.filter((s) => !shopSettings.sizes.includes(s))]
  const formError = priceError
    ? 'Prix : ' + priceError
    : promoError
      ? 'Promotion : ' + promoError
      : dupColor
        ? 'Deux couleurs portent le même nom.'
        : sizePriceErrors.length
          ? `Prix de la taille ${sizePriceErrors[0]} : montant en FCFA.`
          : null

  const fields = () => ({
    name: name.trim(),
    slug,
    category_id: categoryId || null,
    brand_id: brandId || null,
    description: description.trim() || null,
    product_kind: kind.trim() || null,
    position,
    price_fcfa: priceValue,
    promo_price_fcfa: promoValue,
    promo_starts_at: dayToInstant(promoStart, false),
    promo_ends_at: dayToInstant(promoEnd, true),
  })
  const colorInputs = (): ColorInput[] =>
    named.map((c) => ({ name: c.name.trim(), hex: normalizeHex(c.hex), from: c.saved }))
  const pricesInput = () =>
    Object.fromEntries(
      sizes.flatMap((s) => {
        const v = sizePrices[s]?.trim() ? parseFcfa(sizePrices[s]!) : null
        return v === null || Number.isNaN(v) ? [] : [[s, v]]
      }),
    ) as Record<string, number>

  const save = useMutation({
    mutationFn: async () => {
      if (product) {
        await updateProduct(product.id, fields())
        await setProductOptions(product.id, colorInputs(), sizes, pricesInput())
        return product.id
      }
      return createProductFull(
        { ...fields(), status: 'draft' },
        colorInputs(),
        sizes,
        pricesInput(),
        canStock ? Number(startStock || 0) : 0,
        canStock ? Number(startThreshold || 0) : 0,
      )
    },
    onSuccess: async (newId) => {
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
      await queryClient.invalidateQueries({ queryKey: ['stock'] })
      setSaved(true)
      if (!product) void navigate(`/catalogue/produits/${newId}`, { replace: true })
    },
  })
  const publish = useMutation({
    mutationFn: (next: Product['status']) => updateProduct(product!.id, { ...fields(), status: next }),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['catalog'] }),
  })
  useEffect(() => {
    if (!saved) return
    const t = setTimeout(() => setSaved(false), 3000)
    return () => clearTimeout(t)
  }, [saved])

  const error = save.error ?? publish.error
  const stock = options?.stock
  const addSize = () => {
    const s = customSize.trim().toUpperCase()
    if (s && s.length <= 20 && !sizes.includes(s)) setSizes([...sizes, s])
    setCustomSize('')
  }
  const toggleSize = (s: string) =>
    setSizes(sizes.includes(s) ? sizes.filter((x) => x !== s) : allSizes.filter((x) => x === s || sizes.includes(x)))

  return (
    <form
      className="v3-page sg-editor"
      onSubmit={(e) => {
        e.preventDefault()
        if (!formError) save.mutate()
      }}
    >
      <header className="sg-editor__head">
        <Link to="/catalogue" className="v3-iconbtn" aria-label="Retour au catalogue">
          <Icon name="back" />
        </Link>
        <h1>{product ? product.name : 'Nouveau produit'}</h1>
        {product && (
          <Pill tone={product.status === 'published' ? 'ok' : 'mute'}>
            {product.status === 'published' ? 'En ligne' : STATUS_LABELS[product.status]}
          </Pill>
        )}
        <span className="v3-grow" />
        {saved && (
          <span className="v3-hint" role="status">
            Enregistré ✓
          </span>
        )}
        {product && product.status !== 'archived' && (
          <button
            type="button"
            className="v3-btn"
            disabled={publish.isPending}
            onClick={() => publish.mutate(product.status === 'published' ? 'draft' : 'published')}
          >
            {product.status === 'published' ? 'Repasser en brouillon' : 'Publier'}
          </button>
        )}
        <button type="submit" className="v3-btn v3-btn--primary" disabled={save.isPending || Boolean(formError)}>
          <Icon name="check" size={16} />
          {save.isPending ? 'Enregistrement…' : product ? 'Enregistrer' : 'Créer le produit'}
        </button>
      </header>

      {(error || formError) && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error?.message ?? formError}
        </p>
      )}
      {notice && (
        <p role="status" className="mm-banner mm-banner--success">
          {notice}
        </p>
      )}

      <div className="sg-editor__grid">
        <div className="sg-editor__col">
          {product ? (
            <MediaSection product={product} colors={options?.colors.map((c) => c.name) ?? []} />
          ) : (
            <Card>
              <CardTitle icon="upload">Photos</CardTitle>
              <p className="v3-hint">Les photos s’ajoutent une fois le produit créé.</p>
            </Card>
          )}

          <Card>
            <CardTitle icon="edit">Informations</CardTitle>
            <div className="sg-grid2">
              <label className="mm-field">
                <span>Nom du produit</span>
                <input
                  required
                  maxLength={120}
                  placeholder="Ex. T-shirt unisexe"
                  value={name}
                  onChange={(e) => {
                    setName(e.target.value)
                    if (!slugTouched) setSlug(slugify(e.target.value))
                  }}
                />
              </label>
              <label className="mm-field">
                <span>Catégorie</span>
                <select className="mm-input" value={categoryId} onChange={(e) => setCategoryId(e.target.value)}>
                  <option value="">Sans catégorie</option>
                  <CategoryOptions list={categories.data} />
                </select>
              </label>
              <label className="mm-field">
                <span>Marque (facultatif)</span>
                <select className="mm-input" value={brandId} onChange={(e) => setBrandId(e.target.value)}>
                  <option value="">Sans marque</option>
                  {brands.data
                    ?.filter((b) => b.status === 'published' || b.id === brandId)
                    .map((b) => (
                      <option key={b.id} value={b.id}>
                        {b.name}
                      </option>
                    ))}
                </select>
              </label>
              <label className="mm-field">
                <span>Adresse web</span>
                <input
                  required
                  pattern="[a-z0-9]+(-[a-z0-9]+)*"
                  value={slug}
                  onChange={(e) => {
                    setSlugTouched(true)
                    setSlug(slugify(e.target.value))
                  }}
                />
              </label>
              <label className="mm-field">
                <span>Famille (facultatif)</span>
                <input
                  maxLength={40}
                  placeholder="Ex. textile, accessoire, objet"
                  value={kind}
                  onChange={(e) => setKind(e.target.value)}
                />
              </label>
            </div>
            <RichTextEditor
              label="Description"
              maxLength={4000}
              placeholder="Matière, coupe, conseils d'entretien…"
              value={description}
              onChange={setDescription}
            />
            <label className="mm-field mm-field--narrow">
              <span>Ordre d'affichage</span>
              <input type="number" value={position} onChange={(e) => setPosition(Number(e.target.value) || 0)} />
            </label>
          </Card>

          <Card>
            <CardTitle icon="tag">Prix</CardTitle>
            <div className="sg-grid4">
              <label className="mm-field">
                <span>Prix de l’article (FCFA)</span>
                <input
                  inputMode="numeric"
                  placeholder="Ex. 5000"
                  value={price}
                  aria-invalid={Boolean(priceError)}
                  onChange={(e) => setPrice(e.target.value)}
                />
              </label>
              <label className="mm-field">
                <span>Prix promo (facultatif)</span>
                <input
                  inputMode="numeric"
                  placeholder="Ancien prix barré"
                  value={promo}
                  aria-invalid={Boolean(promoError)}
                  onChange={(e) => setPromo(e.target.value)}
                />
              </label>
              <label className="mm-field">
                <span>Début de la promotion</span>
                <input type="date" value={promoStart} onChange={(e) => setPromoStart(e.target.value)} />
              </label>
              <label className="mm-field">
                <span>Fin (jour inclus)</span>
                <input type="date" value={promoEnd} onChange={(e) => setPromoEnd(e.target.value)} />
              </label>
            </div>
            <p className="v3-hint">
              Sans prix, l’article n’est pas en vente. Dates vides : promotion immédiate et sans fin.
            </p>
            <div className="sg-sizeprices">
              <div className="sg-sizeprices__head">
                <b>Prix par taille</b>
                <span className="v3-hint">Laissez vide pour garder le prix de l’article</span>
              </div>
              {sizes.length === 0 && <p className="v3-hint">Cochez des tailles pour leur donner un prix propre.</p>}
              {sizes.map((s) => (
                <label key={s} className="sg-sizeprice">
                  <b>{s}</b>
                  <input
                    className="mm-input"
                    inputMode="numeric"
                    aria-label={`Prix de la taille ${s}`}
                    placeholder={
                      priceValue && !Number.isNaN(priceValue)
                        ? `${priceValue.toLocaleString('fr-FR')} F (prix de l’article)`
                        : 'Prix de l’article'
                    }
                    value={sizePrices[s] ?? ''}
                    onChange={(e) => setSizePrices({ ...sizePrices, [s]: e.target.value })}
                  />
                </label>
              ))}
            </div>
          </Card>
          {product && <ProductCostCard productId={product.id} />}
        </div>

        <div className="sg-editor__col">
          <Card>
            <CardTitle
              icon="grid"
              right={stock ? <Pill tone={STOCK_TONE[stockAlert(stock)]!}>{STOCK_LABEL[stockAlert(stock)]}</Pill> : null}
            >
              Stock
            </CardTitle>
            {stock ? (
              <>
                <div className="sg-stockbox">
                  <span>
                    <b>{stock.on_hand}</b>
                    <small>En stock</small>
                  </span>
                  <span>
                    <b>{stock.reserved}</b>
                    <small>Réservé</small>
                  </span>
                  <span className={`is-avail${stock.available <= stock.reorder_threshold ? ' is-low' : ''}`}>
                    <b>{stock.available}</b>
                    <small>Disponible</small>
                  </span>
                </div>
                <div className="sg-stockactions">
                  {canStock && (
                    <>
                      <button
                        type="button"
                        className="v3-btn v3-btn--primary v3-btn--sm"
                        onClick={() => setStockAction('receive')}
                      >
                        <Icon name="plus" size={14} />
                        Réception
                      </button>
                      <button type="button" className="v3-btn v3-btn--sm" onClick={() => setStockAction('count')}>
                        <Icon name="list" size={14} />
                        Inventaire
                      </button>
                    </>
                  )}
                  <button type="button" className="v3-btn v3-btn--sm" onClick={() => setStockAction('history')}>
                    <Icon name="clock" size={14} />
                    Historique
                  </button>
                  <span className="v3-grow" />
                  {canStock ? (
                    <button
                      type="button"
                      className="v3-link v3-link--muted"
                      onClick={() => setStockAction('threshold')}
                    >
                      Seuil d’alerte : {stock.reorder_threshold}
                    </button>
                  ) : (
                    <span className="v3-hint">Seuil d’alerte : {stock.reorder_threshold}</span>
                  )}
                </div>
              </>
            ) : canStock ? (
              <div className="sg-grid2">
                <label className="mm-field">
                  <span>Stock de départ</span>
                  <input
                    inputMode="numeric"
                    placeholder="0"
                    value={startStock}
                    onChange={(e) => setStartStock(e.target.value.replace(/\D/g, '').slice(0, 6))}
                  />
                </label>
                <label className="mm-field">
                  <span>Seuil d’alerte</span>
                  <input
                    inputMode="numeric"
                    placeholder="0"
                    value={startThreshold}
                    onChange={(e) => setStartThreshold(e.target.value.replace(/\D/g, '').slice(0, 6))}
                  />
                </label>
              </div>
            ) : (
              <p className="v3-hint">Le stock se saisit dans Stock (permission « Stock »). L’article démarre à 0.</p>
            )}
            <p className="v3-hint sg-note">
              Un seul stock pour l’article : chaque commande retire sa quantité, quelle que soit la couleur ou la taille
              choisie par le client.
            </p>
          </Card>
          {product && <ProductReceiptsCard productId={product.id} />}

          <Card>
            <CardTitle icon="spark" right={<span className="v3-hint">{named.length}</span>}>
              Couleurs disponibles
            </CardTitle>
            <datalist id="mm-palette">
              {shopSettings.palette.map((h) => (
                <option key={h} value={h.toLowerCase()} />
              ))}
            </datalist>
            {colors.length === 0 && <p className="v3-hint">Aucune couleur : article d’une seule couleur.</p>}
            {colors.map((c, i) => (
              <div key={c.key} className="sg-color">
                <input
                  type="color"
                  list="mm-palette"
                  aria-label={`Teinte de la couleur ${c.name || i + 1}`}
                  value={normalizeHex(c.hex) ?? '#111827'}
                  onChange={(e) => setColors(colors.map((x) => (x.key === c.key ? { ...x, hex: e.target.value } : x)))}
                />
                <input
                  className="mm-input"
                  maxLength={40}
                  placeholder="Nom (ex. Noir)"
                  aria-label={`Nom de la couleur ${i + 1}`}
                  value={c.name}
                  onChange={(e) => setColors(colors.map((x) => (x.key === c.key ? { ...x, name: e.target.value } : x)))}
                />
                <span className="v3-hint sg-color__photos">
                  {c.photos ? `${c.photos} photo${c.photos > 1 ? 's' : ''}` : ''}
                </span>
                <button
                  type="button"
                  className="v3-iconbtn"
                  aria-label={`Retirer la couleur ${c.name || i + 1}`}
                  onClick={() => setColors(colors.filter((x) => x.key !== c.key))}
                >
                  <Icon name="trash" size={18} />
                </button>
              </div>
            ))}
            <button
              type="button"
              className="v3-btn v3-btn--sm"
              onClick={() =>
                setColors([...colors, { key: ++colorKey, name: '', hex: '#FFFFFF', saved: null, photos: 0 }])
              }
            >
              <Icon name="plus" size={14} />
              Ajouter une couleur
            </button>
          </Card>

          <Card>
            <CardTitle icon="shirt" right={<span className="v3-hint">{sizes.length}</span>}>
              Tailles disponibles
            </CardTitle>
            <div className="sg-sizes" role="group" aria-label="Tailles">
              {allSizes.map((s) => (
                <button
                  key={s}
                  type="button"
                  className={`sg-size${sizes.includes(s) ? ' is-on' : ''}`}
                  aria-pressed={sizes.includes(s)}
                  onClick={() => toggleSize(s)}
                >
                  {s}
                </button>
              ))}
            </div>
            <div className="sg-inline">
              <input
                className="mm-input"
                placeholder="Autre taille (ex. 38)"
                aria-label="Autre taille"
                maxLength={20}
                value={customSize}
                onChange={(e) => setCustomSize(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') {
                    e.preventDefault()
                    addSize()
                  }
                }}
              />
              <button type="button" className="v3-btn v3-btn--sm" onClick={addSize}>
                Ajouter
              </button>
            </div>
            <p className="v3-hint">Aucune taille cochée : article sans taille (sac, accessoire…).</p>
          </Card>
        </div>
      </div>

      {product && stock && stockAction === 'history' && (
        <HistoryDialog
          row={{ product_id: product.id, product_name: product.name }}
          onClose={() => setStockAction(null)}
        />
      )}
      {product && stock && stockAction && stockAction !== 'history' && (
        <StockDialog
          row={{ product_id: product.id, product_name: product.name, ...stock }}
          kind={stockAction}
          onClose={() => setStockAction(null)}
          onSaved={(m) => {
            setNotice(m)
            void queryClient.invalidateQueries({ queryKey: ['catalog', 'options', product.id] })
          }}
        />
      )}
    </form>
  )
}

const ALL = ''

function MediaSection({ product, colors }: { product: Product; colors: string[] }) {
  const queryClient = useQueryClient()
  const media = useQuery({ queryKey: ['catalog', 'media', product.id], queryFn: () => listMedia(product.id) })
  const variants = useQuery({ queryKey: ['catalog', 'variants', product.id], queryFn: () => listVariants(product.id) })
  const inputRef = useRef<HTMLInputElement>(null)
  const personalization = usePersonalizationEnabled()
  const [kind, setKind] = useState<MediaKind>('photo')
  const [color, setColor] = useState(ALL)
  const invalidate = () => queryClient.invalidateQueries({ queryKey: ['catalog'] })
  /** Couleur d'une photo : celle de la combinaison à laquelle elle est rattachée. */
  const colorOf = useMemo(() => {
    const map = new Map((variants.data ?? []).map((v) => [v.id, v.color_name ?? '']))
    return (m: Media) => (m.variant_id ? (map.get(m.variant_id) ?? '') : ALL)
  }, [variants.data])

  const upload = useMutation({
    mutationFn: async (files: File[]) => {
      let position = (media.data?.at(-1)?.position ?? 0) + 1
      const variantId =
        color === ALL
          ? null
          : (variants.data?.find((v) => (v.color_name ?? '').toLowerCase() === color.toLowerCase())?.id ?? null)
      for (const file of files) {
        const { blob, extension } = await prepareImage(file)
        await uploadMedia({
          productId: product.id,
          blob,
          extension,
          kind,
          variantId,
          altText: color === ALL ? product.name : `${product.name}, ${color}`,
          position: position++,
        })
      }
    },
    onSettled: invalidate,
  })
  const recolor = useMutation({
    mutationFn: ({ m, c }: { m: Media; c: string }) => setMediaColor(m.id, c === ALL ? null : c),
    onSuccess: invalidate,
  })
  // Ordre affiché pendant un glisser-déposer (avant l'enregistrement) ; sinon l'ordre enregistré.
  const [order, setOrder] = useState<string[] | null>(null)
  const [dragging, setDragging] = useState<string | null>(null)
  const [selected, setSelected] = useState<Set<string>>(new Set())
  const [notice, setNotice] = useState<string | null>(null)
  const reorder = useMutation({
    mutationFn: (ids: string[]) => reorderMedia(product.id, ids),
    onSettled: async () => {
      await invalidate()
      setOrder(null)
    },
  })
  const move = useMutation({
    mutationFn: async ({ a, b }: { a: Media; b: Media }) => {
      await updateMedia(a.id, { position: b.position })
      await updateMedia(b.id, { position: a.position })
    },
    onSuccess: invalidate,
  })
  const remove = useMutation({ mutationFn: deleteMedia, onSuccess: invalidate })
  const removeMany = useMutation({
    mutationFn: (ids: string[]) => deleteMediaMany(product.id, ids),
    onSuccess: async (n) => {
      setSelected(new Set())
      setNotice(`${n} photo${n > 1 ? 's' : ''} supprimée${n > 1 ? 's' : ''}.`)
      await invalidate()
    },
  })
  const error =
    media.error ?? upload.error ?? move.error ?? remove.error ?? recolor.error ?? reorder.error ?? removeMany.error
  const saved = media.data ?? []
  const list = order
    ? order.map((id) => saved.find((m) => m.id === id)).filter((m): m is Media => m !== undefined)
    : saved
  const toggle = (id: string) => {
    setNotice(null)
    const next = new Set(selected)
    if (next.has(id)) next.delete(id)
    else next.add(id)
    setSelected(next)
  }
  const [zoomed, setZoomed] = useState<string | null>(null)
  /** Pendant le glisser : la photo saisie prend la place de celle survolée. */
  const dragOver = (overId: string) => {
    if (!dragging || dragging === overId) return
    const ids = list.map((m) => m.id)
    const from = ids.indexOf(dragging)
    const to = ids.indexOf(overId)
    if (from < 0 || to < 0) return
    ids.splice(to, 0, ...ids.splice(from, 1))
    setOrder(ids)
  }
  const drop = () => {
    const ids = list.map((m) => m.id)
    setDragging(null)
    if (ids.join() !== saved.map((m) => m.id).join()) reorder.mutate(ids)
    else setOrder(null)
  }
  const selectedCount = list.filter((m) => selected.has(m.id)).length

  return (
    <Card>
      <CardTitle icon="upload" right={<span className="v3-hint">{list.length}</span>}>
        {personalization ? 'Photos et vues' : 'Photos'}
      </CardTitle>
      <div className="sg-inline sg-inline--wrap">
        {personalization && (
          <select
            className="mm-input"
            aria-label="Type de fichier"
            value={kind}
            onChange={(e) => setKind(e.target.value as MediaKind)}
          >
            {Object.entries(MEDIA_KIND_LABELS).map(([k, label]) => (
              <option key={k} value={k}>
                {label}
              </option>
            ))}
          </select>
        )}
        <select
          className="mm-input"
          aria-label="Couleur des photos envoyées"
          value={color}
          onChange={(e) => setColor(e.target.value)}
        >
          <option value={ALL}>Toutes couleurs</option>
          {colors.map((c) => (
            <option key={c} value={c}>
              {c}
            </option>
          ))}
        </select>
        <input
          ref={inputRef}
          type="file"
          hidden
          multiple
          accept={kind === 'model_3d' ? '.glb,model/gltf-binary' : 'image/jpeg,image/png,image/webp'}
          onChange={(e) => {
            const files = [...(e.target.files ?? [])]
            e.target.value = ''
            if (files.length) upload.mutate(files)
          }}
        />
        <button
          type="button"
          className="v3-btn v3-btn--sm"
          disabled={upload.isPending}
          onClick={() => inputRef.current?.click()}
        >
          <Icon name="upload" size={14} />
          {upload.isPending ? 'Envoi…' : 'Ajouter des photos'}
        </button>
      </div>
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      {notice && (
        <p role="status" className="mm-banner mm-banner--success">
          {notice}
        </p>
      )}
      {list.length > 1 && (
        <div className="sg-photos__bar" aria-label="Sélection des photos">
          {selectedCount > 0 ? (
            <>
              <b>
                {selectedCount} sélectionnée{selectedCount > 1 ? 's' : ''}
              </b>
              <button
                type="button"
                className="v3-btn v3-btn--sm v3-btn--danger"
                disabled={removeMany.isPending}
                onClick={() => {
                  if (
                    window.confirm(
                      `Supprimer ${selectedCount} photo${selectedCount > 1 ? 's' : ''} ? Cette action est définitive.`,
                    )
                  )
                    removeMany.mutate(list.filter((m) => selected.has(m.id)).map((m) => m.id))
                }}
              >
                <Icon name="trash" size={14} />
                {removeMany.isPending ? 'Suppression…' : 'Supprimer la sélection'}
              </button>
              {selectedCount < list.length && (
                <button
                  type="button"
                  className="v3-btn v3-btn--sm"
                  onClick={() => setSelected(new Set(list.map((m) => m.id)))}
                >
                  Tout sélectionner
                </button>
              )}
              <button type="button" className="v3-btn v3-btn--sm" onClick={() => setSelected(new Set())}>
                Annuler
              </button>
            </>
          ) : (
            <span className="v3-hint">
              Glissez une photo pour changer l’ordre ; cochez-en plusieurs pour les supprimer ensemble.
            </span>
          )}
        </div>
      )}
      {list.length === 0 ? (
        <p className="v3-hint">Aucune photo. La première photo sert de vignette dans la boutique.</p>
      ) : (
        <ul className="sg-photos">
          {list.map((m, i) => {
            const prev = list[i - 1]
            const next = list[i + 1]
            const c = colorOf(m)
            return (
              <li
                key={m.id}
                className={`sg-photo${i === 0 ? ' is-main' : ''}${dragging === m.id ? ' is-dragging' : ''}${
                  selected.has(m.id) ? ' is-selected' : ''
                }`}
                draggable={!reorder.isPending}
                onDragStart={(e) => {
                  e.dataTransfer.effectAllowed = 'move'
                  e.dataTransfer.setData('text/plain', m.id)
                  setDragging(m.id)
                }}
                onDragOver={(e) => {
                  e.preventDefault()
                  dragOver(m.id)
                }}
                onDrop={(e) => {
                  e.preventDefault()
                  drop()
                }}
                onDragEnd={() => dragging && drop()}
              >
                <label className="sg-photo__check">
                  <input
                    type="checkbox"
                    aria-label={`Sélectionner la photo ${i + 1}`}
                    checked={selected.has(m.id)}
                    onChange={() => toggle(m.id)}
                  />
                </label>
                {m.kind === 'model_3d' ? (
                  <span className="sg-photo__file">Modèle 3D (.glb)</span>
                ) : (
                  <button
                    type="button"
                    className="sg-photo__zoom"
                    aria-label={`Agrandir la photo ${i + 1}`}
                    onClick={() => setZoomed(publicUrl(m.path))}
                  >
                    <img src={publicUrl(m.path)} alt={m.alt_text ?? ''} loading="lazy" />
                  </button>
                )}
                <select
                  className="sg-photo__color"
                  aria-label={`Couleur de la photo ${i + 1}`}
                  value={colors.some((x) => x.toLowerCase() === c.toLowerCase()) ? c : ALL}
                  disabled={recolor.isPending}
                  onChange={(e) => recolor.mutate({ m, c: e.target.value })}
                >
                  <option value={ALL}>Toutes couleurs</option>
                  {colors.map((x) => (
                    <option key={x} value={x}>
                      {x}
                    </option>
                  ))}
                </select>
                <span className="sg-photo__actions">
                  <button
                    type="button"
                    className="v3-iconbtn"
                    aria-label="Avancer"
                    disabled={!prev || move.isPending || reorder.isPending}
                    onClick={() => prev && move.mutate({ a: m, b: prev })}
                  >
                    ←
                  </button>
                  <button
                    type="button"
                    className="v3-iconbtn"
                    aria-label="Reculer"
                    disabled={!next || move.isPending || reorder.isPending}
                    onClick={() => next && move.mutate({ a: m, b: next })}
                  >
                    →
                  </button>
                  <button
                    type="button"
                    className="v3-iconbtn"
                    aria-label="Supprimer la photo"
                    onClick={() => {
                      if (window.confirm('Supprimer ce fichier ?')) remove.mutate(m)
                    }}
                  >
                    <Icon name="trash" size={16} />
                  </button>
                </span>
                {i === 0 && <span className="sg-photo__main">Principale</span>}
                {m.kind !== 'photo' && <small className="v3-hint">{MEDIA_KIND_LABELS[m.kind]}</small>}
              </li>
            )
          })}
        </ul>
      )}
      <p className="v3-hint">
        Rattachez une photo à une couleur : elle s’affiche quand le client choisit cette couleur. Photos réduites à 1600
        px (WebP).
      </p>
      {zoomed && <ImageViewer src={zoomed} alt="Photo de l'article" onClose={() => setZoomed(null)} />}
    </Card>
  )
}
