import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { getProductModel3d, MODELS_3D, setProductModel3d, type Model3dKey } from './models3dApi'

/** Choix du modèle 3D de l'aperçu client pour un produit (lot 5.4). */
export function Model3dSection({ productId }: { productId: string }) {
  const queryClient = useQueryClient()
  const current = useQuery({ queryKey: ['model3d', productId], queryFn: () => getProductModel3d(productId) })
  const save = useMutation({
    mutationFn: (key: Model3dKey | null) => setProductModel3d(productId, key),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['model3d', productId] }),
  })
  return (
    <div className="mm-tile">
      <h2 className="mm-tile__title">Aperçu 3D</h2>
      {current.isError ? (
        <p className="mm-banner mm-banner--error" role="alert">
          {current.error.message}
        </p>
      ) : (
        <label className="mm-field">
          <span>Modèle 3D de l'article</span>
          <select
            className="mm-input"
            value={current.data ?? ''}
            disabled={current.isPending || save.isPending}
            onChange={(e) => save.mutate(e.target.value ? (e.target.value as Model3dKey) : null)}
          >
            <option value="">Aucun (aperçu 2D)</option>
            {MODELS_3D.map((m) => (
              <option key={m.key} value={m.key}>
                {m.name} (provisoire)
              </option>
            ))}
          </select>
        </label>
      )}
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}
      {save.isSuccess && (
        <p className="mm-banner mm-banner--success" role="status">
          {save.variables === null ? 'Aperçu 2D pour cet article.' : 'Modèle 3D enregistré.'}
        </p>
      )}
      <p className="mm-muted">
        Modèles provisoires : formes et dimensions génériques, en attendant les modèles de l'atelier. Chaque zone est posée à
        sa taille réelle sur la face correspondante (avant, dos, côtés).
      </p>
    </div>
  )
}
