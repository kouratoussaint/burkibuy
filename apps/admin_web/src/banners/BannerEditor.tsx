import { useQuery } from '@tanstack/react-query'
import { type ReactNode, useDeferredValue, useState } from 'react'
import { imageUrl } from '../site/api'
import { BannerArt } from './BannerArt'
import { type BannerColor, type BannerProduct, COLORS, type Design, fromLocalInput, maxProducts, OCCASIONS, ready, startDesign, TEMPLATES, type Template, toLocalInput } from './design'

/** Articles à montrer ; [shop] : seulement ceux de la boutique du moment. */
export type FindProducts = (q: string, shop?: string | null) => Promise<BannerProduct[]>
/** Boutons de la console ou du site : la même page sert aux deux. */
export type Look = 'console' | 'site'
export const lookButton = (look: Look, kind: 'main' | 'soft') =>
  look === 'console' ? (kind === 'main' ? 'mm-button' : 'mm-button mm-button--secondary') : kind === 'main' ? 's-btn' : 's-btn s-btn--soft'

const useFound = (find: FindProducts, id: string, q: string, shop?: string | null) =>
  useQuery({ queryKey: ['banner', 'products', id, shop ?? null, q], queryFn: () => find(q, shop), staleTime: 60_000 })

/** Les modèles, dessinés avec de vrais articles (maquettes L4-17 et L4-22). */
export function BannerGallery({ templates, find, source, onPick, note }: { templates: Template[]; find: FindProducts; source: string; onPick: (d: Design) => void; note?: (t: Template) => ReactNode }) {
  const products = useFound(find, source, '').data?.filter((p) => p.thumb) ?? []
  const sample = (t: Template): Design => {
    const d = startDesign(t)
    const n = maxProducts(t)
    return {
      ...d,
      title: d.title ?? (t === 'notice' ? 'Fermé le 1er janvier' : t === 'category' ? 'Mode en pagne' : null),
      ends_at: t === 'promo' ? new Date(Date.now() + 2.6 * 86_400_000).toISOString() : null,
      products: t === 'holiday' ? [] : products.slice(0, n),
    }
  }
  return (
    <div className="bn-gallery">
      {templates.map((t) => (
        <button key={t} type="button" className="bn-model" aria-label={`Modèle ${TEMPLATES[t].label}`} onClick={() => onPick(startDesign(t))}>
          <BannerArt design={sample(t)} />
          <b>
            {TEMPLATES[t].label}
            {note?.(t)}
          </b>
        </button>
      ))}
    </div>
  )
}

const SELLER_LINKS = { none: 'Rien', promo: 'Les articles en promotion', newest: 'Les nouveautés', product: 'L’article choisi' }

/** Modifie une bannière ; l'aperçu suit chaque lettre (maquettes L4-18 et L4-23). */
export function BannerEditor({
  initial,
  find,
  source,
  look,
  extra,
  canSave,
  onSave,
  onBack,
  busy,
  error,
}: {
  initial: Design
  find: FindProducts
  /** Garde les articles trouvés à part : boutique du vendeur, ou tout BurkiBuy. */
  source: string
  look: Look
  /** Champs propres à la console : boutique, page ouverte, début. Sans eux, la page ouverte d'une boutique. */
  extra?: (d: Design, set: (p: Partial<Design>) => void) => ReactNode
  canSave?: (d: Design) => boolean
  onSave: (d: Design) => void
  onBack: () => void
  busy: boolean
  error: Error | null
}) {
  const [d, setD] = useState(initial)
  const [q, setQ] = useState('')
  const term = useDeferredValue(q.trim())
  const found = useFound(find, source, term, d.shop_id)
  const set = (p: Partial<Design>) => setD((x) => ({ ...x, ...p }))
  const t = d.template
  const max = maxProducts(t)
  const chosen = d.products ?? []
  const others = (found.data ?? []).filter((p) => p.thumb && !d.product_ids.includes(p.id)).slice(0, 12)
  const toggle = (p: BannerProduct) => {
    const on = chosen.some((x) => x.id === p.id)
    const products = on ? chosen.filter((x) => x.id !== p.id) : [...chosen, p].slice(-max)
    set({ products, product_ids: products.map((x) => x.id) })
  }
  const field = (key: 'title' | 'text' | 'button', label: string, limit: number) => (
    <label>
      <span>
        {label}
        <small>
          {(d[key] ?? '').length}/{limit}
        </small>
      </span>
      {key === 'text' ? (
        <textarea rows={2} maxLength={limit} value={d.text ?? ''} aria-label={label} onChange={(e) => set({ text: e.target.value.replace(/\n/g, ' ') })} />
      ) : (
        <input maxLength={limit} value={d[key] ?? ''} aria-label={label} onChange={(e) => set({ [key]: e.target.value })} />
      )}
    </label>
  )
  const shown = (t === 'new' || (t === 'shop' && d.shop_id)) && chosen.length === 0 ? { ...d, products: others.slice(0, 3) } : d
  return (
    <form
      className="bn-edit"
      aria-label={`Bannière ${TEMPLATES[t].label}`}
      onSubmit={(e) => {
        e.preventDefault()
        onSave(d)
      }}
    >
      <div className="bn-form">
        {t === 'promo' && (
          <label>
            <span>Réduction (%)</span>
            <input inputMode="numeric" value={d.percent ?? ''} onChange={(e) => set({ percent: /^\d{1,2}$/.test(e.target.value) ? Number(e.target.value) : null })} />
          </label>
        )}
        {t === 'holiday' && (
          <fieldset>
            <legend>Fête</legend>
            <div className="bn-chips">
              {Object.entries(OCCASIONS).map(([k, o]) => (
                <button
                  key={k}
                  type="button"
                  aria-pressed={d.occasion === k}
                  // Le titre suit la fête tant qu'il n'a pas été réécrit.
                  onClick={() => set({ occasion: k, title: !d.title || Object.values(OCCASIONS).some((x) => x.title === d.title) ? o.title : d.title })}
                >
                  {o.label}
                </button>
              ))}
            </div>
          </fieldset>
        )}
        {t !== 'promo' && t !== 'shop' && field('title', t === 'star' ? 'Titre (vide : le nom de l’article)' : 'Titre', 40)}
        {t !== 'new' && t !== 'shop' && field('text', 'Texte', 60)}
        {t !== 'promo' && t !== 'star' && t !== 'notice' && field('button', 'Bouton', 20)}
        <fieldset>
          <legend>Couleur</legend>
          <div className="bn-colors">
            {(Object.keys(COLORS) as BannerColor[]).map((k) => (
              <button key={k} type="button" aria-pressed={d.color === k} aria-label={COLORS[k].label} title={COLORS[k].label} style={{ background: COLORS[k].bg }} onClick={() => set({ color: k })} />
            ))}
          </div>
        </fieldset>
        {extra?.(d, set)}
        {max > 0 && (
          <fieldset>
            <legend>{t === 'star' ? 'Article' : t === 'new' ? 'Trois articles (vide : les derniers ajoutés)' : t === 'shop' ? 'Trois articles (vide : les derniers de la boutique)' : 'Photo (facultative)'}</legend>
            <input type="search" placeholder="Chercher un article" aria-label="Chercher un article" value={q} onChange={(e) => setQ(e.target.value)} />
            <div className="bn-prods" style={{ marginTop: 10 }}>
              {[...chosen, ...others].map((p) => (
                <button key={p.id} type="button" title={p.name} aria-label={p.name} aria-pressed={d.product_ids.includes(p.id)} onClick={() => toggle(p)}>
                  {p.thumb && <img src={imageUrl(p.thumb)} alt="" loading="lazy" />}
                </button>
              ))}
            </div>
          </fieldset>
        )}
        <div className="bn-row">
          {!extra && (
            <label>
              <span>Ouvre</span>
              <select value={d.link ?? 'none'} onChange={(e) => set({ link: e.target.value })}>
                {Object.entries(SELLER_LINKS)
                  .filter(([k]) => k !== 'product' || max > 0)
                  .map(([k, l]) => (
                    <option key={k} value={k}>
                      {l}
                    </option>
                  ))}
              </select>
            </label>
          )}
          <label>
            <span>
              Fin <small>{t === 'promo' ? 'le compte à rebours suit cette date' : 'facultative'}</small>
            </span>
            <input type="datetime-local" aria-label="Fin" value={toLocalInput(d.ends_at)} onChange={(e) => set({ ends_at: fromLocalInput(e.target.value) })} />
          </label>
        </div>
      </div>
      <div className="bn-side">
        <h2>Aperçu</h2>
        <h3>Téléphone</h3>
        <div className="bn-phone">
          <BannerArt design={shown} />
          <Blocks n={4} h={38} />
          <Blocks n={2} h={74} />
        </div>
        <h3>Ordinateur</h3>
        <div className="bn-desk">
          <div>
            <BannerArt design={shown} />
            <Blocks n={5} h={52} />
          </div>
        </div>
        {error && (
          <p className={look === 'console' ? 'mm-banner mm-banner--error' : 's-notice s-notice--error'} role="alert">
            {error.message}
          </p>
        )}
        <button type="submit" className={lookButton(look, 'main')} disabled={busy || !ready(d) || (canSave && !canSave(d))}>
          {busy ? 'Enregistrement…' : 'Mettre en ligne'}
        </button>
        <button type="button" className={lookButton(look, 'soft')} onClick={onBack}>
          Changer de modèle
        </button>
      </div>
    </form>
  )
}
const Blocks = ({ n, h }: { n: number; h: number }) => (
  <div className="bn-blocks" aria-hidden="true" style={{ '--n': n, '--h': `${h}px` } as React.CSSProperties}>
    {Array.from({ length: n }, (_, i) => (
      <i key={i} />
    ))}
  </div>
)
