import shared from '../../../../../packages/creation_schema/models_3d.json'
import type { FaceKey, LayoutFace, ModelLayout } from './glb'
import type { Model3dKey } from './models3dApi'

/** Position d'une zone sur sa face (preview_box, lot 5.6) : fractions 0..1 de la face du modèle 3D. */
export type PreviewBox = { x: number; y: number; w: number; h: number }

/** Disposition des faces : celle du fichier de l'atelier, sinon celle du modèle provisoire du type. */
export function layoutFor(key: Model3dKey, fileLayout: ModelLayout | null): ModelLayout {
  if (fileLayout) return fileLayout
  const m = shared.models.find((x) => x.key === key)!
  return { default_face: m.default_face as FaceKey, faces: m.faces as ModelLayout['faces'] }
}

export function faceFor(layout: ModelLayout, face: FaceKey): LayoutFace {
  return layout.faces[face] ?? layout.faces[layout.default_face]!
}

const r = (v: number) => Math.round(v * 10000) / 10000
const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v))

/** Mêmes règles que l'application Android (zone_position_editor.dart). */
export function boxAt(face: LayoutFace, widthMm: number, heightMm: number, cx: number, cy: number): PreviewBox {
  const w = Math.min(1, widthMm / face.mm[0]!)
  const h = Math.min(1, heightMm / face.mm[1]!)
  const x = face.wrap ? clamp(cx, 0, 1) : clamp(cx, w / 2, 1 - w / 2)
  const y = clamp(cy, h / 2, 1 - h / 2)
  return { x: r(clamp(x - w / 2, 0, 1)), y: r(clamp(y - h / 2, 0, 1)), w: r(Math.max(w, 0.0001)), h: r(Math.max(h, 0.0001)) }
}

export const centerOf = (b: PreviewBox) => ({ cx: b.x + b.w / 2, cy: b.y + b.h / 2 })
