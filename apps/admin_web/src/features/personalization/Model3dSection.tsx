import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { creditLine, inspectGlb, type GlbReport } from './glb'
import {
  getProductModel3d,
  megabytes,
  MODELS_3D,
  setProductModel3d,
  uploadProductModel3d,
  type Model3dKey,
} from './models3dApi'

const nameOf = (key: Model3dKey) => MODELS_3D.find((m) => m.key === key)?.name ?? key

/**
 * Modèle 3D de l'aperçu client d'un produit : modèle provisoire embarqué (lot 5.4) ou fichier GLB
 * de l'atelier (lot 5.5), contrôlé avant dépôt (docs/architecture/MODELES_3D.md).
 */
export function Model3dSection({ productId }: { productId: string }) {
  const queryClient = useQueryClient()
  const current = useQuery({ queryKey: ['model3d', productId], queryFn: () => getProductModel3d(productId) })
  const invalidate = () => queryClient.invalidateQueries({ queryKey: ['model3d', productId] })
  const [message, setMessage] = useState<string | null>(null)
  const choose = useMutation({
    mutationFn: (key: Model3dKey | null) => setProductModel3d(productId, key, current.data?.storagePath),
    onSuccess: (_, key) => {
      setMessage(key === null ? 'Aperçu 2D pour cet article.' : 'Modèle 3D enregistré.')
      return invalidate()
    },
  })

  // Dépôt d'un fichier de l'atelier
  const [file, setFile] = useState<File | null>(null)
  const [report, setReport] = useState<GlbReport | null>(null)
  const [kind, setKind] = useState<Model3dKey | ''>('')
  const upload = useMutation({
    mutationFn: () =>
      uploadProductModel3d({
        productId,
        key: kind as Model3dKey,
        file: file!,
        layout: report?.layout ?? null,
        credit: report?.credit ?? null,
        previousPath: current.data?.storagePath,
      }),
    onSuccess: () => {
      setMessage('Modèle de l’atelier enregistré.')
      setFile(null)
      setReport(null)
      return invalidate()
    },
  })

  async function pick(selected: File | null) {
    setMessage(null)
    upload.reset()
    setFile(selected)
    setReport(selected ? inspectGlb(await selected.arrayBuffer()) : null)
    if (!kind && current.data) setKind(current.data.key)
  }

  const busy = current.isPending || choose.isPending || upload.isPending
  const data = current.data
  const selectValue = data ? (data.storagePath ? 'fichier' : data.key) : ''
  const error = choose.error ?? upload.error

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
            value={selectValue}
            disabled={busy}
            onChange={(e) => {
              setMessage(null)
              if (e.target.value !== 'fichier') choose.mutate(e.target.value ? (e.target.value as Model3dKey) : null)
            }}
          >
            <option value="">Aucun (aperçu 2D)</option>
            {data?.storagePath && (
              <option value="fichier">
                Modèle de l'atelier : {data.fileName} ({megabytes(data.fileSize ?? 0)})
              </option>
            )}
            {MODELS_3D.map((m) => (
              <option key={m.key} value={m.key}>
                {m.name} (provisoire)
              </option>
            ))}
          </select>
        </label>
      )}
      {data?.storagePath && (
        <p className="mm-muted">
          Type : {nameOf(data.key)} · faces {data.layoutFromFile ? 'décrites par le fichier' : `disposées comme le modèle « ${nameOf(data.key)} »`}.
          Choisir un modèle provisoire ou « Aucun » supprime ce fichier.
          {data.credit && <> Crédit affiché au client : {creditLine(data.credit)}.</>}
        </p>
      )}
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      <p className="mm-muted">
        Modèles provisoires : formes et dimensions génériques, en attendant les modèles de l'atelier. Chaque zone est posée à
        sa taille réelle sur la face correspondante (avant, dos, côtés).
      </p>

      <h3>Déposer le modèle de l'atelier</h3>
      <p className="mm-muted">
        Fichier .glb préparé selon le cahier des charges (matériau « impression », face avant vers +Z, 10 Mo au maximum).
      </p>
      <label className="mm-field">
        <span>Fichier GLB</span>
        <input
          className="mm-input"
          type="file"
          accept=".glb,model/gltf-binary"
          disabled={busy}
          onChange={(e) => void pick(e.target.files?.[0] ?? null)}
        />
      </label>
      {report && (
        <div aria-live="polite">
          {report.errors.map((m) => (
            <p key={m} className="mm-banner mm-banner--error" role="alert">
              {m}
            </p>
          ))}
          {report.warnings.map((m) => (
            <p key={m} className="mm-banner mm-banner--warning">
              {m}
            </p>
          ))}
          {report.errors.length === 0 && (
            <>
              <p className="mm-muted">
                {file?.name} · {megabytes(file?.size ?? 0)} · {report.triangles.toLocaleString('fr-FR')} triangles ·{' '}
                {report.layout ? `faces décrites par le fichier (${Object.keys(report.layout.faces).length})` : 'faces non décrites par le fichier'}
              </p>
              <label className="mm-field">
                <span>Type d'article</span>
                <select className="mm-input" value={kind} onChange={(e) => setKind(e.target.value as Model3dKey | '')}>
                  <option value="">Choisir…</option>
                  {MODELS_3D.map((m) => (
                    <option key={m.key} value={m.key}>
                      {m.name}
                    </option>
                  ))}
                </select>
              </label>
              {report.credit && (
                <p className="mm-muted">
                  Crédit trouvé dans le fichier (affiché au client) : {creditLine(report.credit)}. Vérifiez que la licence permet l'usage commercial.
                </p>
              )}
              {!report.layout && (
                <p className="mm-muted">Le fichier ne décrit pas ses faces : elles seront disposées comme celles du modèle provisoire de ce type.</p>
              )}
              <button type="button" className="mm-button" disabled={!kind || busy} onClick={() => upload.mutate()}>
                {upload.isPending ? 'Envoi…' : 'Enregistrer ce modèle'}
              </button>
            </>
          )}
        </div>
      )}
    </div>
  )
}
