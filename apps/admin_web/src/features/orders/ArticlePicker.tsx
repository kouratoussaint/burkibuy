import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { listProductOptions, listVariants } from '../catalog/api'

export interface PickedArticle {
  productId: string
  productName: string
  variantId: string
  color: string | null
  size: string | null
  quantity: number
}

/** Choix d'un article publié, de sa couleur, de sa taille et de la quantité (lots C1 et C2). */
export function ArticlePicker({ onAdd }: { onAdd: (a: PickedArticle) => Promise<void> }) {
  const [pick, setPick] = useState({ productId: '', color: '', size: '', quantity: 1 })
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const products = useQuery({ queryKey: ['catalog', 'product-options'], queryFn: listProductOptions })
  const variants = useQuery({
    queryKey: ['catalog', 'variants', pick.productId],
    queryFn: () => listVariants(pick.productId),
    enabled: pick.productId !== '',
  })
  const live = (variants.data ?? []).filter((v) => !v.archived_at && v.availability === 'available')
  const colors = [...new Set(live.map((v) => v.color_name ?? ''))]
  const sizes = [...new Set(live.filter((v) => (v.color_name ?? '') === pick.color).map((v) => v.size ?? ''))]
  const variant = live.find((v) => (v.color_name ?? '') === pick.color && (v.size ?? '') === pick.size)

  const add = async () => {
    if (!variant) return
    setBusy(true)
    setError(null)
    try {
      await onAdd({
        productId: pick.productId,
        productName: products.data?.find((p) => p.id === pick.productId)?.name ?? 'Article',
        variantId: variant.id,
        color: variant.color_name,
        size: variant.size,
        quantity: pick.quantity,
      })
      setPick({ productId: pick.productId, color: '', size: '', quantity: 1 })
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <>
      <div className="no-pick">
        <label className="mm-field">
          <span>Article</span>
          <select
            className="mm-input"
            value={pick.productId}
            onChange={(e) => setPick({ productId: e.target.value, color: '', size: '', quantity: 1 })}
          >
            <option value="">Choisir…</option>
            {(products.data ?? [])
              .filter((p) => p.status === 'published')
              .map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
          </select>
        </label>
        <label className="mm-field">
          <span>Couleur</span>
          <select
            className="mm-input"
            value={pick.color}
            disabled={!pick.productId}
            onChange={(e) => setPick({ ...pick, color: e.target.value, size: '' })}
          >
            <option value="">Choisir…</option>
            {colors.map((c) => (
              <option key={c} value={c}>
                {c || 'Unique'}
              </option>
            ))}
          </select>
        </label>
        <label className="mm-field">
          <span>Taille</span>
          <select
            className="mm-input"
            value={pick.size}
            disabled={!pick.productId}
            onChange={(e) => setPick({ ...pick, size: e.target.value })}
          >
            <option value="">Choisir…</option>
            {sizes.map((s) => (
              <option key={s} value={s}>
                {s || 'Unique'}
              </option>
            ))}
          </select>
        </label>
        <label className="mm-field no-qty">
          <span>Quantité</span>
          <input
            className="mm-input"
            type="number"
            min={1}
            max={99}
            value={pick.quantity}
            onChange={(e) => setPick({ ...pick, quantity: Math.max(1, Number(e.target.value) || 1) })}
          />
        </label>
        <button type="button" className="mm-button" disabled={!variant || busy} onClick={() => void add()}>
          Ajouter
        </button>
      </div>
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error}
        </p>
      )}
    </>
  )
}
