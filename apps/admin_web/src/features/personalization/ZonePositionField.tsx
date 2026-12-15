import { useQuery } from '@tanstack/react-query'
import type { FaceKey } from './glb'
import { getProductModel3d, MODELS_3D } from './models3dApi'
import { boxAt, centerOf, faceFor, layoutFor, type PreviewBox } from './zonePosition'

const FACE_NAMES: Record<FaceKey, string> = {
  front: 'Face avant',
  back: 'Dos',
  left: 'Côté / manche gauche',
  right: 'Côté / manche droite',
  other: 'Autre',
}

/**
 * Position de la zone sur sa face (lot 5.6) : aperçu à l'échelle et deux curseurs. Sans modèle 3D
 * pour le produit, rien à régler (position par défaut).
 */
export function ZonePositionField(props: {
  productId: string
  face: FaceKey
  widthMm: number
  heightMm: number
  value: PreviewBox | null
  onChange: (box: PreviewBox | null) => void
}) {
  const model = useQuery({ queryKey: ['model3d', props.productId], queryFn: () => getProductModel3d(props.productId) })
  if (model.isPending) return <p className="mm-muted">Chargement…</p>
  if (!model.data) {
    return <p className="mm-muted">Choisissez d'abord un modèle 3D pour ce produit (section « Aperçu 3D ») : la zone se place sur sa face.</p>
  }
  if (!(props.widthMm > 0 && props.heightMm > 0)) return <p className="mm-muted">Saisissez d'abord les dimensions de la zone.</p>
  const layout = layoutFor(model.data.key, model.data.layout)
  const face = faceFor(layout, props.face)
  const [defX, defY] = face.center
  const { cx, cy } = props.value ? centerOf(props.value) : { cx: defX ?? 0.5, cy: defY ?? 0.5 }
  const box = boxAt(face, props.widthMm, props.heightMm, cx, cy)
  const move = (x: number, y: number) => props.onChange(boxAt(face, props.widthMm, props.heightMm, x, y))
  const name = MODELS_3D.find((m) => m.key === model.data!.key)?.name
  const [fw = 1, fh = 1] = face.mm
  const scale = 220 / Math.max(fw, fh)
  const pct = (v: number) => `${Math.round(v * 100)} %`
  return (
    <div className="mm-stack">
      <p className="mm-muted">
        {layout.faces[props.face] ? FACE_NAMES[props.face] : `${FACE_NAMES[props.face]} (face principale du modèle)`} · {name}
        {model.data.storagePath ? " (modèle de l'atelier)" : ' (provisoire)'} · {(fw / 10).toLocaleString('fr-FR')} ×{' '}
        {(fh / 10).toLocaleString('fr-FR')} cm
      </p>
      <svg width={fw * scale} height={fh * scale} role="img" aria-label={`Position de la zone : ${pct(cx)} horizontal, ${pct(cy)} vertical`}>
        <rect width={fw * scale} height={fh * scale} rx={8} fill="var(--mm-color-field-on-tile)" stroke="var(--mm-color-border)" />
        <rect
          x={box.x * fw * scale}
          y={box.y * fh * scale}
          width={box.w * fw * scale}
          height={box.h * fh * scale}
          fill="rgb(255 122 0 / 0.25)"
          stroke="var(--mm-color-primary)"
          strokeWidth={2}
        />
      </svg>
      <label className="mm-field">
        <span>Horizontal : {pct(cx)}</span>
        <input type="range" min={0} max={1} step="any" value={cx} onChange={(e) => move(Number(e.target.value), cy)} />
      </label>
      <label className="mm-field">
        <span>Vertical : {pct(cy)}</span>
        <input type="range" min={0} max={1} step="any" value={cy} onChange={(e) => move(cx, Number(e.target.value))} />
      </label>
      <button type="button" className="mm-button mm-button--secondary" disabled={!props.value} onClick={() => props.onChange(null)}>
        Position par défaut du modèle
      </button>
    </div>
  )
}
