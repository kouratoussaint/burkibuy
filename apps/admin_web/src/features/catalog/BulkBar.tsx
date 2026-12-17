import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { type BulkAction, bulkProducts, listCategories } from './api'

const DONE: Record<BulkAction, [string, string]> = {
  publish: ['publié', 'publiés'],
  draft: ['passé en brouillon', 'passés en brouillon'],
  archive: ['archivé', 'archivés'],
  category: ['changé de catégorie', 'changés de catégorie'],
  duplicate: ['dupliqué', 'dupliqués'],
}

/** Lot C6 : actions groupées sur les articles sélectionnés. */
export function BulkBar({ ids, onDone }: { ids: string[]; onDone: () => void }) {
  const queryClient = useQueryClient()
  const [category, setCategory] = useState('')
  const [message, setMessage] = useState<string | null>(null)
  const categories = useQuery({ queryKey: ['catalog', 'categories'], queryFn: listCategories })
  const run = useMutation({
    mutationFn: (a: BulkAction) => bulkProducts(ids, a, a === 'category' ? category || null : null),
    onSuccess: async (r, a) => {
      const s = r.done > 1 ? 's' : ''
      setMessage(
        `${r.done} article${s} ${DONE[a][r.done > 1 ? 1 : 0]}.` +
          (r.skipped.length ? ` Sans prix, non publiés : ${r.skipped.join(', ')}.` : ''),
      )
      await queryClient.invalidateQueries({ queryKey: ['catalog'] })
      onDone()
    },
  })
  return (
    <div className="mm-tile bulk-bar" role="region" aria-label="Actions groupées">
      {ids.length > 0 ? (
        <>
          <strong>
            {ids.length} sélectionné{ids.length > 1 ? 's' : ''}
          </strong>
          <button type="button" className="mm-button mm-button--secondary" onClick={() => run.mutate('publish')}>
            Publier
          </button>
          <button type="button" className="mm-button mm-button--secondary" onClick={() => run.mutate('draft')}>
            Brouillon
          </button>
          <button type="button" className="mm-button mm-button--secondary" onClick={() => run.mutate('archive')}>
            Archiver
          </button>
          <button type="button" className="mm-button mm-button--secondary" onClick={() => run.mutate('duplicate')}>
            Dupliquer
          </button>
          <select
            className="mm-input mm-select"
            aria-label="Nouvelle catégorie"
            value={category}
            onChange={(e) => setCategory(e.target.value)}
          >
            <option value="">Sans catégorie</option>
            {(categories.data ?? []).map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
          <button type="button" className="mm-button mm-button--secondary" onClick={() => run.mutate('category')}>
            Changer de catégorie
          </button>
        </>
      ) : (
        <span className="mm-muted">
          Cochez des articles pour les publier, archiver, dupliquer ou changer de catégorie.
        </span>
      )}
      {run.error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {run.error.message}
        </p>
      )}
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
    </div>
  )
}
