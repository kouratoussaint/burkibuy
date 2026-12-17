import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { listCategories } from '../catalog/api'
import {
  deleteGuide,
  type GuideDraft,
  guideProblem,
  listGuides,
  listProductNames,
  NEW_GUIDE,
  saveGuide,
  type SizeGuide,
} from './sizeGuidesApi'

const SCOPES: Record<GuideDraft['scope'], string> = {
  default: 'Tous les articles (guide général)',
  category: 'Une catégorie',
  product: 'Un article',
}

/** Catalogue › Guides des tailles (maquette F2-W-Guides). */
export function SizeGuidesPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('catalog.manage')
  const queryClient = useQueryClient()
  const guides = useQuery({ queryKey: ['size-guides'], queryFn: listGuides, enabled: allowed })
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories, enabled: allowed })
  const products = useQuery({ queryKey: ['catalog', 'product-names'], queryFn: listProductNames, enabled: allowed })
  const [draft, setDraft] = useState<GuideDraft | null>(null)
  const [saved, setSaved] = useState(false)
  const invalidate = () => queryClient.invalidateQueries({ queryKey: ['size-guides'] })
  const save = useMutation({
    mutationFn: () => saveGuide(draft!),
    onSuccess: async () => {
      await invalidate()
      setSaved(true)
      setDraft(null)
    },
  })
  const remove = useMutation({
    mutationFn: (id: string) => deleteGuide(id),
    onSuccess: async () => {
      await invalidate()
      setDraft(null)
    },
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Catalogue ».
      </p>
    )
  }
  const list = guides.data ?? []
  const hasDefault = list.some((g) => g.scope === 'default')
  const subtitle = (g: SizeGuide) =>
    g.scope === 'default'
      ? 'Par défaut · tous les articles'
      : g.scope === 'category'
        ? `Catégorie · ${categories.data?.find((c) => c.id === g.category_id)?.name ?? '…'}`
        : `Article · ${products.data?.find((p) => p.id === g.product_id)?.name ?? '…'}`
  const set = (patch: Partial<GuideDraft>) => {
    setSaved(false)
    setDraft((d) => (d ? { ...d, ...patch } : d))
  }
  const problem = draft ? guideProblem(draft) : null

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Guides des tailles</h1>
      </header>
      {saved && (
        <p className="mm-banner mm-banner--success" role="status">
          Guide enregistré.
        </p>
      )}
      {(guides.error ?? save.error ?? remove.error) && (
        <p className="mm-banner mm-banner--error" role="alert">
          {(guides.error ?? save.error ?? remove.error)!.message}
        </p>
      )}
      <div className="sz-layout">
        <div className="mm-tile mm-stack">
          <h2>Guides</h2>
          {list.length === 0 && !guides.isLoading && <p className="mm-muted">Aucun guide pour l’instant.</p>}
          {list.map((g) => (
            <button
              key={g.id}
              type="button"
              className={`sz-item${draft?.id === g.id ? ' is-on' : ''}`}
              onClick={() => {
                setSaved(false)
                setDraft({ ...g })
              }}
            >
              <b>{g.title}</b>
              <small>{subtitle(g)}</small>
            </button>
          ))}
          <div>
            <button
              type="button"
              className="mm-button mm-button--secondary"
              onClick={() => {
                setSaved(false)
                setDraft({ ...NEW_GUIDE, scope: hasDefault ? 'category' : 'default' })
              }}
            >
              + Nouveau guide
            </button>
          </div>
        </div>

        {draft ? (
          <div className="mm-tile mm-stack">
            <div className="mm-row">
              <label className="mm-field">
                <span>Titre</span>
                <input
                  className="mm-input"
                  maxLength={80}
                  value={draft.title}
                  onChange={(e) => set({ title: e.target.value })}
                />
              </label>
              <label className="mm-field">
                <span>S’applique à</span>
                <select
                  className="mm-input"
                  value={draft.scope}
                  onChange={(e) => set({ scope: e.target.value as GuideDraft['scope'] })}
                >
                  {(Object.keys(SCOPES) as GuideDraft['scope'][])
                    .filter(
                      (k) => k !== 'default' || !hasDefault || list.find((g) => g.id === draft.id)?.scope === 'default',
                    )
                    .map((k) => (
                      <option key={k} value={k}>
                        {SCOPES[k]}
                      </option>
                    ))}
                </select>
              </label>
              {draft.scope === 'category' && (
                <label className="mm-field">
                  <span>Catégorie</span>
                  <select
                    className="mm-input"
                    value={draft.category_id ?? ''}
                    onChange={(e) => set({ category_id: e.target.value || null })}
                  >
                    <option value="">Choisir…</option>
                    {(categories.data ?? []).map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.name}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              {draft.scope === 'product' && (
                <label className="mm-field">
                  <span>Article</span>
                  <select
                    className="mm-input"
                    value={draft.product_id ?? ''}
                    onChange={(e) => set({ product_id: e.target.value || null })}
                  >
                    <option value="">Choisir…</option>
                    {(products.data ?? []).map((p) => (
                      <option key={p.id} value={p.id}>
                        {p.name}
                      </option>
                    ))}
                  </select>
                </label>
              )}
            </div>

            <div className="sz-table" role="table" aria-label="Tableau des mesures">
              <div className="sz-row sz-row--head" role="row">
                {draft.columns.map((c, i) => (
                  <span key={i} className="sz-cell" role="columnheader">
                    <input
                      className="mm-input"
                      aria-label={`Colonne ${i + 1}`}
                      value={c}
                      onChange={(e) => set({ columns: draft.columns.map((x, j) => (j === i ? e.target.value : x)) })}
                    />
                    {draft.columns.length > 1 && (
                      <button
                        type="button"
                        className="sz-x"
                        aria-label={`Retirer la colonne ${c || i + 1}`}
                        onClick={() =>
                          set({
                            columns: draft.columns.filter((_, j) => j !== i),
                            rows: draft.rows.map((r) => r.filter((_, j) => j !== i)),
                          })
                        }
                      >
                        ×
                      </button>
                    )}
                  </span>
                ))}
                <span className="sz-cell sz-cell--tool" />
              </div>
              {draft.rows.map((r, ri) => (
                <div key={ri} className="sz-row" role="row">
                  {draft.columns.map((_, ci) => (
                    <span key={ci} className="sz-cell" role="cell">
                      <input
                        className="mm-input"
                        aria-label={`Ligne ${ri + 1}, ${draft.columns[ci] || `colonne ${ci + 1}`}`}
                        maxLength={30}
                        value={r[ci] ?? ''}
                        onChange={(e) =>
                          set({
                            rows: draft.rows.map((x, j) =>
                              j === ri ? draft.columns.map((__, k) => (k === ci ? e.target.value : (x[k] ?? ''))) : x,
                            ),
                          })
                        }
                      />
                    </span>
                  ))}
                  <span className="sz-cell sz-cell--tool">
                    <button
                      type="button"
                      className="sz-x"
                      aria-label={`Retirer la ligne ${ri + 1}`}
                      onClick={() => set({ rows: draft.rows.filter((_, j) => j !== ri) })}
                    >
                      ×
                    </button>
                  </span>
                </div>
              ))}
            </div>
            <div className="mm-row">
              <button
                type="button"
                className="mm-button mm-button--secondary"
                disabled={draft.rows.length >= 20}
                onClick={() => set({ rows: [...draft.rows, draft.columns.map(() => '')] })}
              >
                + Ajouter une ligne
              </button>
              <button
                type="button"
                className="mm-button mm-button--secondary"
                disabled={draft.columns.length >= 8}
                onClick={() => set({ columns: [...draft.columns, ''], rows: draft.rows.map((r) => [...r, '']) })}
              >
                + Ajouter une colonne
              </button>
            </div>
            <label className="mm-field">
              <span>Note (facultatif)</span>
              <input
                className="mm-input"
                maxLength={300}
                value={draft.note ?? ''}
                placeholder="Mesures du vêtement à plat. Entre deux tailles, prenez la plus grande."
                onChange={(e) => set({ note: e.target.value })}
              />
            </label>
            {problem && <p className="mm-muted">{problem}</p>}
            <div className="mm-row">
              <button
                type="button"
                className="mm-button"
                disabled={!!problem || save.isPending}
                onClick={() => save.mutate()}
              >
                {save.isPending ? 'Enregistrement…' : 'Enregistrer le guide'}
              </button>
              {draft.id && (
                <button
                  type="button"
                  className="mm-button mm-button--ghost"
                  onClick={() => window.confirm('Supprimer ce guide ?') && remove.mutate(draft.id!)}
                >
                  Supprimer
                </button>
              )}
            </div>
          </div>
        ) : (
          <div className="mm-tile">
            <p className="mm-muted">Choisissez un guide ou créez-en un.</p>
          </div>
        )}
      </div>
    </section>
  )
}
