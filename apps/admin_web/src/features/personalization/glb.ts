/**
 * Contrôle d'un fichier GLB avant dépôt (lot 5.5), d'après le cahier des charges
 * docs/architecture/MODELES_3D.md. Lecture de l'en-tête et du bloc JSON seulement.
 */

export const GLB_MAX_BYTES = 10 * 1024 * 1024
/** Au-delà : simple avertissement (choix du 15/12/2026), jamais un refus. */
export const GLB_HEAVY_TRIANGLES = 175_000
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
  /** Disposition des faces décrite par le fichier (extras « burkibuy »), sinon null. */
  layout: ModelLayout | null
  /** Crédit lu dans le fichier (titre, auteur, licence, source ; convention Sketchfab), sinon null. */
  credit: Credit | null
}

export type Credit = Partial<Record<'title' | 'author' | 'license' | 'source', string>>

/** « T Shirt » — funlab117 — licence CC-BY-4.0 (mêmes règles qu'Android). */
export function creditLine(c: Credit): string {
  const clean = (v?: string) => v?.replace(/\s*\(https?:\/\/[^)]*\)/g, '').trim()
  const author = clean(c.author)
  const license = clean(c.license)
  return [c.title ? `« ${c.title} »` : null, author || null, license ? `licence ${license}` : null].filter(Boolean).join(' — ')
}

type Gltf = {
  asset?: { version?: string; extras?: { burkibuy?: unknown } & Record<string, unknown> }
  extras?: { burkibuy?: unknown }
  materials?: { name?: string }[]
  meshes?: { primitives?: { attributes?: Record<string, number>; indices?: number; material?: number; mode?: number }[] }[]
  accessors?: { count?: number; min?: number[]; max?: number[] }[]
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
  const report: GlbReport = { errors: [], warnings: [], triangles: 0, materials: [], layout: null, credit: null }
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
  // Plusieurs matériaux peuvent s'appeler « impression » (corps, manches…).
  const print = new Set(report.materials.flatMap((name, i) => (name === PRINT_MATERIAL ? [i] : [])))
  if (print.size === 0) report.errors.push(`Aucun matériau nommé « ${PRINT_MATERIAL} » : la création ne pourrait pas être posée.`)

  let missingUv = false
  let uvOutside = false
  for (const mesh of gltf.meshes ?? []) {
    for (const p of mesh.primitives ?? []) {
      if ((p.mode ?? 4) !== 4) continue
      const count = p.indices !== undefined ? gltf.accessors?.[p.indices]?.count : gltf.accessors?.[p.attributes?.POSITION ?? -1]?.count
      report.triangles += Math.floor((count ?? 0) / 3)
      if (p.material === undefined || !print.has(p.material)) continue
      const uv = p.attributes?.TEXCOORD_0 === undefined ? undefined : gltf.accessors?.[p.attributes.TEXCOORD_0]
      if (!uv) missingUv = true
      // Bornes déclarées du dépliage : hors de 0..1, la création se répéterait (motif en mosaïque).
      else if ([...(uv.min ?? []), ...(uv.max ?? [])].some((v) => v < -0.01 || v > 1.01)) uvOutside = true
    }
  }
  if (missingUv) report.errors.push(`Une surface « ${PRINT_MATERIAL} » n’a pas de coordonnées de texture (UV) : dépliage manquant.`)
  if (uvOutside) {
    report.errors.push(
      `Coordonnées de texture (UV) de la surface « ${PRINT_MATERIAL} » hors de 0..1 : la création se répéterait au lieu d’être posée une fois (dépliage à remettre à l’échelle).`,
    )
  }
  if (report.triangles === 0) report.errors.push('Le fichier ne contient aucune surface.')
  else if (report.triangles > GLB_HEAVY_TRIANGLES) {
    report.warnings.push(
      `${report.triangles.toLocaleString('fr-FR')} triangles : au-delà de 175 000, l’aperçu peut ralentir sur les téléphones modestes, voire passer en 2D.`,
    )
  }
  if (buffer.byteLength > 2 * 1024 * 1024) report.warnings.push('Plus de 2 Mo : chargement plus long sur réseau mobile.')

  const extras = gltf.asset?.extras ?? {}
  const credit: Credit = {}
  for (const k of ['title', 'author', 'license', 'source'] as const) {
    const v = extras[k]
    if (typeof v === 'string' && v.trim()) credit[k] = v.trim().slice(0, 300)
  }
  if (Object.keys(credit).length > 0) report.credit = credit

  const raw = gltf.asset?.extras?.burkibuy ?? gltf.extras?.burkibuy
  if (raw !== undefined) {
    const error = layoutError(raw)
    if (error) report.errors.push(`Disposition des faces du fichier : ${error}.`)
    else report.layout = raw as ModelLayout
  }
  return report
}
