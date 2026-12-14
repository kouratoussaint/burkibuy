/**
 * Contrôle d'un fichier GLB avant dépôt (lot 5.5), d'après le cahier des charges
 * docs/architecture/MODELES_3D.md. Lecture de l'en-tête et du bloc JSON seulement.
 */

export const GLB_MAX_BYTES = 10 * 1024 * 1024
export const GLB_MAX_TRIANGLES = 100_000
export const GLB_ADVISED_TRIANGLES = 30_000
export const PRINT_MATERIAL = 'impression'
export const FACES = ['front', 'back', 'left', 'right', 'other'] as const
export type FaceKey = (typeof FACES)[number]

export type LayoutFace = { uv: number[]; mm: number[]; center: number[]; wrap?: boolean }
export type ModelLayout = { default_face: FaceKey; texture?: number[]; faces: Partial<Record<FaceKey, LayoutFace>> }

export type GlbReport = {
  errors: string[]
  warnings: string[]
  triangles: number
  materials: string[]
  /** Disposition des faces décrite par le fichier (extras « monmood »), sinon null. */
  layout: ModelLayout | null
}

type Gltf = {
  asset?: { version?: string; extras?: { monmood?: unknown } }
  extras?: { monmood?: unknown }
  materials?: { name?: string }[]
  meshes?: { primitives?: { attributes?: Record<string, number>; indices?: number; material?: number; mode?: number }[] }[]
  accessors?: { count?: number }[]
}

const isNum = (v: unknown, min: number, max: number) => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max

/** Mêmes règles que private.valid_model_layout (base). Retourne le message d'erreur, ou null. */
export function layoutError(raw: unknown): string | null {
  if (typeof raw !== 'object' || raw === null) return 'disposition des faces illisible'
  const l = raw as { default_face?: unknown; texture?: unknown; faces?: unknown }
  if (typeof l.faces !== 'object' || l.faces === null) return 'aucune face décrite'
  const faces = l.faces as Record<string, unknown>
  if (typeof l.default_face !== 'string' || !FACES.includes(l.default_face as FaceKey) || !(l.default_face in faces)) {
    return 'face principale (default_face) absente ou inconnue'
  }
  if (l.texture !== undefined && !(Array.isArray(l.texture) && l.texture.length === 2 && l.texture.every((v) => isNum(v, 64, 4096)))) {
    return 'taille de texture invalide (64 à 4096 pixels)'
  }
  for (const [key, value] of Object.entries(faces)) {
    if (!FACES.includes(key as FaceKey)) return `face inconnue « ${key} »`
    const f = value as Partial<LayoutFace>
    const uv = f.uv
    const [u0 = 0, v0 = 0, u1 = 0, v1 = 0] = Array.isArray(uv) ? uv : []
    if (!Array.isArray(uv) || uv.length !== 4 || !uv.every((v) => isNum(v, 0, 1)) || u0 >= u1 || v0 >= v1) {
      return `face « ${key} » : rectangle de texture (uv) invalide`
    }
    if (!Array.isArray(f.mm) || f.mm.length !== 2 || !f.mm.every((v) => isNum(v, 1, 5000))) return `face « ${key} » : dimensions (mm) invalides`
    if (!Array.isArray(f.center) || f.center.length !== 2 || !f.center.every((v) => isNum(v, 0, 1))) return `face « ${key} » : centre invalide`
  }
  return null
}

export function inspectGlb(buffer: ArrayBuffer): GlbReport {
  const report: GlbReport = { errors: [], warnings: [], triangles: 0, materials: [], layout: null }
  const fail = (m: string) => {
    report.errors.push(m)
    return report
  }
  if (buffer.byteLength > GLB_MAX_BYTES) return fail('Fichier trop lourd : 10 Mo au maximum.')
  if (buffer.byteLength < 20) return fail('Ce n’est pas un fichier GLB.')
  const view = new DataView(buffer)
  if (view.getUint32(0, true) !== 0x46546c67) return fail('Ce n’est pas un fichier GLB (glTF binaire).')
  if (view.getUint32(4, true) !== 2) return fail('Version glTF non prise en charge (glTF 2.0 attendu).')
  const jsonLength = view.getUint32(12, true)
  if (view.getUint32(16, true) !== 0x4e4f534a || 20 + jsonLength > buffer.byteLength) return fail('Fichier GLB endommagé.')
  let gltf: Gltf
  try {
    gltf = JSON.parse(new TextDecoder().decode(new Uint8Array(buffer, 20, jsonLength))) as Gltf
  } catch {
    return fail('Fichier GLB endommagé (description illisible).')
  }

  report.materials = (gltf.materials ?? []).map((m) => m.name ?? '')
  const print = report.materials.indexOf(PRINT_MATERIAL)
  if (print < 0) report.errors.push(`Aucun matériau nommé « ${PRINT_MATERIAL} » : la création ne pourrait pas être posée.`)

  for (const mesh of gltf.meshes ?? []) {
    for (const p of mesh.primitives ?? []) {
      if ((p.mode ?? 4) !== 4) continue
      const count = p.indices !== undefined ? gltf.accessors?.[p.indices]?.count : gltf.accessors?.[p.attributes?.POSITION ?? -1]?.count
      report.triangles += Math.floor((count ?? 0) / 3)
      if (print >= 0 && p.material === print && p.attributes?.TEXCOORD_0 === undefined) {
        report.errors.push(`Une surface « ${PRINT_MATERIAL} » n’a pas de coordonnées de texture (UV) : dépliage manquant.`)
      }
    }
  }
  if (report.triangles === 0) report.errors.push('Le fichier ne contient aucune surface.')
  else if (report.triangles > GLB_MAX_TRIANGLES) {
    report.errors.push(`Modèle trop détaillé : ${report.triangles.toLocaleString('fr-FR')} triangles (100 000 au maximum).`)
  } else if (report.triangles > GLB_ADVISED_TRIANGLES) {
    report.warnings.push(`${report.triangles.toLocaleString('fr-FR')} triangles : au-delà de 30 000, l’aperçu peut ralentir sur les téléphones modestes.`)
  }
  if (buffer.byteLength > 2 * 1024 * 1024) report.warnings.push('Plus de 2 Mo : chargement plus long sur réseau mobile.')

  const raw = gltf.asset?.extras?.monmood ?? gltf.extras?.monmood
  if (raw !== undefined) {
    const error = layoutError(raw)
    if (error) report.errors.push(`Disposition des faces du fichier : ${error}.`)
    else report.layout = raw as ModelLayout
  }
  return report
}
