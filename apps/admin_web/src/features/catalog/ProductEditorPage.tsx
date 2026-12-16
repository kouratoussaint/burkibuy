import { usePersonalizationEnabled } from '../../lib/features'
import { useSession } from '../../app/session-context'
import { VariantBuilder } from './VariantBuilder'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import {
  addVariants,
  archiveVariant,
  createProductWithVariants,
  dayToInstant,
  deleteMedia,
  getProduct,
  instantToDay,
  listCategories,
  listMedia,
  listVariants,
  parseFcfa,
  publicUrl,
  saveVariant,
  updateMedia,
  updateProduct,
  uploadMedia,
  type Media,
  type Product,
  type Variant,
} from './api'
import {
  MEDIA_KIND_LABELS,
  builderDrafts,
  emptyBuilder,
  normalizeHex,
  prepareImage,
  slugify,
  STATUS_LABELS,
  suggestSku,
  type BuilderState,
  type MediaKind,
} from './helpers'

/**
 * Fiche produit (création et modification). Pas de maquette dédiée dans le dossier :
 * mise en page construite avec les composants validés (tuiles blanches UI-01,
 * barre d'actions UI-02). À la création : tailles, couleurs et stock initial en même temps (D72) ; les photos
 * s'ajoutent une fois le produit créé.
 */
export function ProductEditorPage() {
  const { id } = useParams()
  const isNew = !id || id === 'nouveau'
  const product = useQuery({ queryKey: ['catalog', 'product', id], queryFn: () => getProduct(id!), enabled: !isNew })

  if (!isNew && product.isPending) return <p>Chargement…</p>
  if (!isNew && product.isError)
    return (
      <p role="alert" className="mm-banner mm-banner--error">
        {product.error.message}
      </p>
    )
  return <Editor key={id ?? 'nouveau'} product={isNew ? null : product.data!} />
}

function Editor({ product }: { product: Product | null }) {
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories })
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
  const priceValue = parseFcfa(price)
  const promoValue = parseFcfa(promo)
  const priceError = Number.isNaN(priceValue) ? 'Montant en FCFA.' : null
  const promoError = Number.isNaN(promoValue)
    ? 'Montant en FCFA.'
    : promoValue !== null && priceValue !== null && !Number.isNaN(priceValue) && promoValue >= priceValue
      ? 'Inférieur au prix de vente.'
      : null
  const [saved, setSaved] = useState(false)
  // Création : tailles, couleurs et stock initial saisis avec l'article (D72).
  const { permissions } = useSession()
  const canStock = permissions.has('stock.manage')
  const [builder, setBuilder] = useState<BuilderState>(emptyBuilder)

  const fields = () => ({
    name: name.trim(),
    slug,
    category_id: categoryId || null,
    description: description.trim() || null,
    product_kind: kind.trim() || null,
    position,
    price_fcfa: priceValue,
    promo_price_fcfa: promoValue,
    promo_starts_at: dayToInstant(promoStart, false),
    promo_ends_at: dayToInstant(promoEnd, true),
  })

  const save = useMutation({
    mutationFn: async () => {
      if (product) {
        await updateProduct(product.id, fields())
        return product.id
      }
      const created = await createProductWithVariants({ ...fields(), status: 'draft' }, builderDrafts(builder))
      return created.id
    },
    onSuccess: async (newId) => {
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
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

  return (
    <form
      className="mm-stack mm-editor"
      onSubmit={(e) => {
        e.preventDefault()
        if (!priceError && !promoError) save.mutate()
      }}
    >
      <header className="mm-page-header">
        <Link to="/catalogue" className="mm-button mm-button--ghost" aria-label="Retour au catalogue">
          ←
        </Link>
        <h1>{product ? product.name : 'Nouveau produit'}</h1>
        {product && <span className={`mm-badge mm-badge--${product.status}`}>{STATUS_LABELS[product.status]}</span>}
      </header>

      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}

      <section className="mm-tile mm-stack" aria-labelledby="infos-title">
        <h2 id="infos-title" className="mm-tile__title">
          Informations
        </h2>
        <div className="mm-grid-2">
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
            <span>Catégorie</span>
            <select className="mm-input" value={categoryId} onChange={(e) => setCategoryId(e.target.value)}>
              <option value="">Sans catégorie</option>
              {categories.data?.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                  {c.status !== 'published' ? ` (${STATUS_LABELS[c.status].toLowerCase()})` : ''}
                </option>
              ))}
            </select>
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
        <label className="mm-field">
          <span>Description</span>
          <textarea
            rows={4}
            maxLength={4000}
            placeholder="Matière, coupe, conseils d'entretien…"
            value={description}
            onChange={(e) => setDescription(e.target.value)}
          />
        </label>
        <label className="mm-field mm-field--narrow">
          <span>Ordre d'affichage</span>
          <input type="number" value={position} onChange={(e) => setPosition(Number(e.target.value) || 0)} />
        </label>
      </section>

      <section className="mm-tile mm-stack" aria-labelledby="price-title">
        <h2 id="price-title">Prix et promotion</h2>
        <div className="mm-grid-2">
          <label className="mm-field">
            <span>Prix de vente (FCFA)</span>
            <input
              inputMode="numeric"
              placeholder="Ex. 5000"
              value={price}
              aria-invalid={Boolean(priceError)}
              onChange={(e) => setPrice(e.target.value)}
            />
            {priceError ? (
              <small className="mm-error-text">{priceError}</small>
            ) : (
              <small className="mm-muted">Sans prix, l’article n’est pas en vente.</small>
            )}
          </label>
          <label className="mm-field">
            <span>Prix promotionnel (facultatif)</span>
            <input
              inputMode="numeric"
              placeholder="L’ancien prix s’affiche barré"
              value={promo}
              aria-invalid={Boolean(promoError)}
              onChange={(e) => setPromo(e.target.value)}
            />
            {promoError && <small className="mm-error-text">{promoError}</small>}
          </label>
          <label className="mm-field">
            <span>Début de la promotion</span>
            <input type="date" value={promoStart} onChange={(e) => setPromoStart(e.target.value)} />
          </label>
          <label className="mm-field">
            <span>Fin de la promotion (jour inclus)</span>
            <input type="date" value={promoEnd} onChange={(e) => setPromoEnd(e.target.value)} />
          </label>
        </div>
        <p className="mm-muted">
          Une variante peut avoir son propre prix (fiche de la variante). Dates vides : promotion immédiate et sans fin.
        </p>
      </section>

      {product ? (
        <>
          <VariantsSection product={product} productSlug={slug} />
          <MediaSection product={product} />
        </>
      ) : (
        <>
          <section className="mm-tile mm-stack" aria-labelledby="builder-title">
            <h2 id="builder-title" className="mm-tile__title">
              Tailles, couleurs et stock
            </h2>
            <VariantBuilder value={builder} onChange={setBuilder} canStock={canStock} />
          </section>
          <div className="mm-tile">
            <p className="mm-muted">Les photos s’ajoutent une fois le produit créé.</p>
          </div>
        </>
      )}

      <div className="mm-action-bar">
        {saved && <span className="mm-saved">Enregistré ✓</span>}
        <span className="mm-spacer" />
        {product && product.status !== 'archived' && (
          <button
            type="button"
            className="mm-button mm-button--secondary"
            disabled={publish.isPending}
            onClick={() => publish.mutate(product.status === 'published' ? 'draft' : 'published')}
          >
            {product.status === 'published' ? 'Repasser en brouillon' : 'Publier'}
          </button>
        )}
        <button type="submit" className="mm-button" disabled={save.isPending}>
          {save.isPending ? 'Enregistrement…' : product ? 'Enregistrer' : 'Créer le produit'}
        </button>
      </div>
    </form>
  )
}

// -----------------------------------------------------------------------------
function VariantsSection({ product, productSlug }: { product: Product; productSlug: string }) {
  const queryClient = useQueryClient()
  const variants = useQuery({ queryKey: ['catalog', 'variants', product.id], queryFn: () => listVariants(product.id) })
  const [editing, setEditing] = useState<Variant | 'new' | null>(null)
  const invalidate = () => queryClient.invalidateQueries({ queryKey: ['catalog'] })
  const toggle = useMutation({
    mutationFn: (v: Variant) =>
      saveVariant({ ...v, availability: v.availability === 'available' ? 'unavailable' : 'available' }),
    onSuccess: invalidate,
  })
  const archive = useMutation({ mutationFn: (v: Variant) => archiveVariant(v.id), onSuccess: invalidate })
  const [sizesNotice, setSizesNotice] = useState<string | null>(null)
  const [adding, setAdding] = useState(false)
  const error = variants.error ?? toggle.error ?? archive.error

  return (
    <section className="mm-tile mm-stack" aria-labelledby="variants-title">
      <div className="mm-row">
        <h2 id="variants-title" className="mm-tile__title">
          Variantes ({variants.data?.length ?? 0})
        </h2>
        <span className="mm-spacer" />
        <button type="button" className="mm-button mm-button--secondary" onClick={() => setAdding(true)}>
          Ajouter tailles et couleurs
        </button>
        <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing('new')}>
          + Ajouter une variante
        </button>
      </div>
      {sizesNotice && (
        <p role="status" className="mm-banner mm-banner--success">
          {sizesNotice}
        </p>
      )}
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      {variants.data?.length === 0 ? (
        <p className="mm-muted">
          Aucune variante : ajoutez au moins une taille ou une couleur pour que le produit soit commandable.
        </p>
      ) : (
        <div className="mm-table-wrap">
          <table className="mm-table">
            <thead>
              <tr>
                <th>Taille</th>
                <th>Couleur</th>
                <th>Matière</th>
                <th>SKU</th>
                <th>Prix propre</th>
                <th>Disponibilité</th>
                <th aria-label="Actions" />
              </tr>
            </thead>
            <tbody>
              {variants.data?.map((v) => (
                <tr key={v.id}>
                  <td>{v.size ?? '—'}</td>
                  <td>
                    {v.color_hex && (
                      <span className="mm-swatch" style={{ background: v.color_hex }} aria-hidden="true" />
                    )}
                    {v.color_name ?? '—'}
                  </td>
                  <td>{v.material ?? '—'}</td>
                  <td>
                    <code>{v.sku}</code>
                  </td>
                  <td>
                    {v.price_fcfa === null ? '—' : `${v.price_fcfa.toLocaleString('fr-FR')} FCFA`}
                    {v.promo_price_fcfa !== null && ` (promo ${v.promo_price_fcfa.toLocaleString('fr-FR')})`}
                  </td>
                  <td>
                    <label className="mm-switch">
                      <input
                        type="checkbox"
                        role="switch"
                        checked={v.availability === 'available'}
                        onChange={() => toggle.mutate(v)}
                        aria-label={`Disponibilité de ${v.sku}`}
                      />
                      <span className="mm-switch__track" aria-hidden="true" />
                      <span className="mm-switch__label">
                        {v.availability === 'available' ? 'Disponible' : 'Indisponible'}
                      </span>
                    </label>
                  </td>
                  <td className="mm-actions">
                    <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(v)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="mm-button mm-button--ghost"
                      onClick={() => {
                        if (window.confirm(`Retirer la variante ${v.sku} ? Elle restera dans l'historique.`))
                          archive.mutate(v)
                      }}
                    >
                      Retirer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {adding && (
        <AddVariantsDialog
          productId={product.id}
          onClose={() => setAdding(false)}
          onDone={(msg) => {
            setAdding(false)
            setSizesNotice(msg)
            void invalidate()
          }}
        />
      )}
      {editing && (
        <VariantDialog
          productId={product.id}
          productSlug={productSlug}
          variant={editing === 'new' ? null : editing}
          nextPosition={(variants.data?.length ?? 0) + 1}
          onClose={() => setEditing(null)}
        />
      )}
    </section>
  )
}

function AddVariantsDialog({
  productId,
  onClose,
  onDone,
}: {
  productId: string
  onClose: () => void
  onDone: (message: string) => void
}) {
  const { permissions } = useSession()
  const [builder, setBuilder] = useState<BuilderState>(emptyBuilder)
  const add = useMutation({
    mutationFn: () => addVariants(productId, builderDrafts(builder)),
    onSuccess: (r) =>
      onDone(
        r.added === 0
          ? 'Ces tailles et couleurs existent déjà.'
          : `${r.added} variante${r.added > 1 ? 's' : ''} ajoutée${r.added > 1 ? 's' : ''}` +
              (r.units > 0 ? `, ${r.units} pièce${r.units > 1 ? 's' : ''} en stock` : '') +
              (r.skipped > 0 ? ` (${r.skipped} déjà présente${r.skipped > 1 ? 's' : ''})` : '') +
              '.',
      ),
  })
  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <div
        className="mm-dialog mm-dialog--wide mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="add-variants-title"
        onClick={(e) => e.stopPropagation()}
      >
        <h2 id="add-variants-title">Ajouter tailles et couleurs</h2>
        <VariantBuilder value={builder} onChange={setBuilder} canStock={permissions.has('stock.manage')} />
        {add.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {add.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="button" className="mm-button" disabled={add.isPending} onClick={() => add.mutate()}>
            {add.isPending ? 'Ajout…' : 'Ajouter'}
          </button>
        </div>
      </div>
    </div>
  )
}

function VariantDialog(props: {
  productId: string
  productSlug: string
  variant: Variant | null
  nextPosition: number
  onClose: () => void
}) {
  const { variant, onClose } = props
  const queryClient = useQueryClient()
  const [size, setSize] = useState(variant?.size ?? '')
  const [colorName, setColorName] = useState(variant?.color_name ?? '')
  const [colorHex, setColorHex] = useState(variant?.color_hex ?? '')
  const [material, setMaterial] = useState(variant?.material ?? '')
  const [sku, setSku] = useState(variant?.sku ?? '')
  const [vPrice, setVPrice] = useState(variant?.price_fcfa?.toString() ?? '')
  const [vPromo, setVPromo] = useState(variant?.promo_price_fcfa?.toString() ?? '')
  const vPriceValue = parseFcfa(vPrice)
  const vPromoValue = parseFcfa(vPromo)
  const vPriceInvalid =
    Number.isNaN(vPriceValue) ||
    Number.isNaN(vPromoValue) ||
    (vPromoValue !== null && vPriceValue !== null && vPromoValue >= vPriceValue)
  const [skuTouched, setSkuTouched] = useState(Boolean(variant))
  const autoSku = suggestSku(props.productSlug, size, colorName)
  const effectiveSku = skuTouched ? sku : autoSku
  const hex = colorHex.trim() ? normalizeHex(colorHex) : null
  const hexInvalid = colorHex.trim() !== '' && hex === null

  const save = useMutation({
    mutationFn: () =>
      saveVariant({
        id: variant?.id,
        product_id: props.productId,
        sku: effectiveSku,
        size: size.trim() || null,
        color_name: colorName.trim() || null,
        color_hex: hex,
        material: material.trim() || null,
        availability: variant?.availability ?? 'available',
        position: variant?.position ?? props.nextPosition,
        price_fcfa: vPriceValue,
        promo_price_fcfa: vPromoValue,
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
      onClose()
    },
  })

  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="variant-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (!hexInvalid && !vPriceInvalid) save.mutate()
        }}
      >
        <h2 id="variant-title">{variant ? 'Modifier la variante' : 'Nouvelle variante'}</h2>
        <div className="mm-grid-2">
          <label className="mm-field">
            <span>Taille</span>
            <input
              maxLength={20}
              placeholder="Ex. M, XL, 11 oz"
              value={size}
              onChange={(e) => setSize(e.target.value)}
            />
          </label>
          <label className="mm-field">
            <span>Matière (facultatif)</span>
            <input
              maxLength={80}
              placeholder="Ex. 100 % coton"
              value={material}
              onChange={(e) => setMaterial(e.target.value)}
            />
          </label>
          <label className="mm-field">
            <span>Couleur</span>
            <input
              maxLength={40}
              placeholder="Ex. Blanc"
              value={colorName}
              onChange={(e) => setColorName(e.target.value)}
            />
          </label>
          <label className="mm-field">
            <span>Code couleur</span>
            <span className="mm-color-input">
              <input
                type="color"
                aria-label="Choisir la couleur"
                value={hex ?? '#FFFFFF'}
                onChange={(e) => setColorHex(e.target.value.toUpperCase())}
              />
              <input
                placeholder="#FFFFFF"
                value={colorHex}
                aria-invalid={hexInvalid}
                onChange={(e) => setColorHex(e.target.value)}
              />
            </span>
            {hexInvalid && <small className="mm-error-text">Format attendu : #RRGGBB</small>}
          </label>
        </div>
        <div className="mm-grid-2">
          <label className="mm-field">
            <span>Prix propre (facultatif)</span>
            <input
              inputMode="numeric"
              placeholder="Sinon celui de l’article"
              value={vPrice}
              onChange={(e) => setVPrice(e.target.value)}
            />
          </label>
          <label className="mm-field">
            <span>Promotion propre (facultatif)</span>
            <input inputMode="numeric" value={vPromo} onChange={(e) => setVPromo(e.target.value)} />
          </label>
        </div>
        {vPriceInvalid && (
          <small className="mm-error-text">Montants en FCFA ; la promotion doit être inférieure au prix.</small>
        )}
        <label className="mm-field">
          <span>Référence (SKU)</span>
          <input
            required
            pattern="[A-Z0-9]+(-[A-Z0-9]+)*"
            value={effectiveSku}
            onChange={(e) => {
              setSkuTouched(true)
              setSku(e.target.value.toUpperCase().replace(/[^A-Z0-9-]/g, ''))
            }}
          />
          <small className="mm-muted">
            Proposée automatiquement à partir du produit, de la taille et de la couleur.
          </small>
        </label>
        {save.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {save.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={save.isPending || !effectiveSku}>
            {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
          </button>
        </div>
      </form>
    </div>
  )
}

// -----------------------------------------------------------------------------
function MediaSection({ product }: { product: Product }) {
  const queryClient = useQueryClient()
  const media = useQuery({ queryKey: ['catalog', 'media', product.id], queryFn: () => listMedia(product.id) })
  const variants = useQuery({ queryKey: ['catalog', 'variants', product.id], queryFn: () => listVariants(product.id) })
  const inputRef = useRef<HTMLInputElement>(null)
  const personalization = usePersonalizationEnabled()
  const [kind, setKind] = useState<MediaKind>('photo')
  const [variantId, setVariantId] = useState('')
  const invalidate = () => queryClient.invalidateQueries({ queryKey: ['catalog'] })

  const upload = useMutation({
    mutationFn: async (files: File[]) => {
      let position = (media.data?.at(-1)?.position ?? 0) + 1
      for (const file of files) {
        const { blob, extension } = await prepareImage(file)
        await uploadMedia({
          productId: product.id,
          blob,
          extension,
          kind,
          variantId: variantId || null,
          altText: product.name,
          position: position++,
        })
      }
    },
    onSettled: invalidate,
  })
  const move = useMutation({
    mutationFn: async ({ a, b }: { a: Media; b: Media }) => {
      await updateMedia(a.id, { position: b.position })
      await updateMedia(b.id, { position: a.position })
    },
    onSuccess: invalidate,
  })
  const remove = useMutation({ mutationFn: deleteMedia, onSuccess: invalidate })
  const error = media.error ?? upload.error ?? move.error ?? remove.error
  const list = media.data ?? []

  return (
    <section className="mm-tile mm-stack" aria-labelledby="media-title">
      <h2 id="media-title" className="mm-tile__title">
        {personalization ? 'Photos et vues' : 'Photos'} ({list.length})
      </h2>
      <div className="mm-toolbar mm-toolbar--plain">
        {personalization && (
          <label className="mm-field">
            <span>Type</span>
            <select className="mm-input" value={kind} onChange={(e) => setKind(e.target.value as MediaKind)}>
              {Object.entries(MEDIA_KIND_LABELS).map(([k, label]) => (
                <option key={k} value={k}>
                  {label}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className="mm-field">
          <span>Variante</span>
          <select className="mm-input" value={variantId} onChange={(e) => setVariantId(e.target.value)}>
            <option value="">Toutes les variantes</option>
            {variants.data?.map((v) => (
              <option key={v.id} value={v.id}>
                {[v.size, v.color_name].filter(Boolean).join(' · ') || v.sku}
              </option>
            ))}
          </select>
        </label>
        <span className="mm-spacer" />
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
          className="mm-button"
          disabled={upload.isPending}
          onClick={() => inputRef.current?.click()}
        >
          {upload.isPending ? 'Envoi…' : '+ Ajouter des fichiers'}
        </button>
      </div>
      <p className="mm-muted">
        Les photos sont réduites à 1600 px (WebP) avant l'envoi pour rester légères sur mobile.
      </p>
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      {list.length === 0 ? (
        <p className="mm-muted">Aucune photo. La première photo sert de vignette dans la boutique.</p>
      ) : (
        <ul className="mm-media-grid">
          {list.map((m, i) => {
            const variant = variants.data?.find((v) => v.id === m.variant_id)
            const prev = list[i - 1]
            const next = list[i + 1]
            return (
              <li key={m.id} className="mm-media-card">
                {m.kind === 'model_3d' ? (
                  <span className="mm-media-card__file">Modèle 3D (.glb)</span>
                ) : (
                  <img src={publicUrl(m.path)} alt={m.alt_text ?? ''} loading="lazy" />
                )}
                <div className="mm-media-card__meta">
                  <strong>{MEDIA_KIND_LABELS[m.kind]}</strong>
                  {i === 0 && <span className="mm-badge mm-badge--success">Vignette</span>}
                  <span className="mm-muted mm-block">
                    {variant ? [variant.size, variant.color_name].filter(Boolean).join(' · ') : 'Toutes variantes'}
                  </span>
                </div>
                <div className="mm-media-card__actions">
                  <button
                    type="button"
                    className="mm-button mm-button--ghost"
                    aria-label="Avancer"
                    disabled={!prev || move.isPending}
                    onClick={() => prev && move.mutate({ a: m, b: prev })}
                  >
                    ←
                  </button>
                  <button
                    type="button"
                    className="mm-button mm-button--ghost"
                    aria-label="Reculer"
                    disabled={!next || move.isPending}
                    onClick={() => next && move.mutate({ a: m, b: next })}
                  >
                    →
                  </button>
                  <button
                    type="button"
                    className="mm-button mm-button--ghost"
                    onClick={() => {
                      if (window.confirm('Supprimer ce fichier ?')) remove.mutate(m)
                    }}
                  >
                    Supprimer
                  </button>
                </div>
              </li>
            )
          })}
        </ul>
      )}
    </section>
  )
}
