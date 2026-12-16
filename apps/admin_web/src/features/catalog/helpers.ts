/** Utilitaires du catalogue (sans dépendance au réseau, testés unitairement). */

export type PublicationStatus = 'draft' | 'published' | 'archived'

export const STATUS_LABELS: Record<PublicationStatus, string> = {
  draft: 'Brouillon',
  published: 'Publié',
  archived: 'Archivé',
}

/** « T-shirt Coton Bio » → « t-shirt-coton-bio » (adresse web d'un produit ou d'une catégorie). */
export function slugify(input: string): string {
  return input
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/['’]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 80)
}

/** Proposition de SKU : « TSHIRT-COTON-BIO » + taille + couleur → « TSHIRT-COTON-BIO-M-BLANC ». */
export function suggestSku(productSlug: string, size?: string | null, color?: string | null): string {
  return [productSlug, size, color]
    .filter((part): part is string => Boolean(part && part.trim()))
    .map((part) => slugify(part).toUpperCase())
    .filter(Boolean)
    .join('-')
    .slice(0, 60)
}

/** « #ff7a00 » ou « ff7a00 » → « #FF7A00 » ; null si invalide ou vide. */
export function normalizeHex(input: string): string | null {
  const v = input.trim().replace(/^#/, '').toUpperCase()
  return /^[0-9A-F]{6}$/.test(v) ? `#${v}` : null
}

export const MEDIA_KIND_LABELS = {
  photo: 'Photo',
  face_front: 'Face avant',
  face_back: 'Face arrière',
  face_left: 'Côté gauche',
  face_right: 'Côté droit',
  model_3d: 'Modèle 3D',
} as const
export type MediaKind = keyof typeof MEDIA_KIND_LABELS

/** Dimensions cibles d'une image réduite (le plus grand côté ≤ max). */
export function fitWithin(width: number, height: number, max: number): { width: number; height: number } {
  if (width <= max && height <= max) return { width, height }
  const ratio = width >= height ? max / width : max / height
  return { width: Math.round(width * ratio), height: Math.round(height * ratio) }
}

/**
 * Réduit une photo avant envoi (1600 px, WebP) : moins de données sur les réseaux
 * mobiles du Burkina, et un catalogue plus rapide à afficher sur les téléphones modestes.
 * Les fichiers .glb (modèles 3D) sont envoyés tels quels.
 */
export async function prepareImage(file: File, max = 1600): Promise<{ blob: Blob; extension: string }> {
  if (!file.type.startsWith('image/')) return { blob: file, extension: file.name.split('.').pop() ?? 'bin' }
  const bitmap = await createImageBitmap(file)
  const { width, height } = fitWithin(bitmap.width, bitmap.height, max)
  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext('2d')
  if (!ctx) return { blob: file, extension: file.name.split('.').pop() ?? 'jpg' }
  ctx.drawImage(bitmap, 0, 0, width, height)
  bitmap.close()
  const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, 'image/webp', 0.85))
  return blob ? { blob, extension: 'webp' } : { blob: file, extension: file.name.split('.').pop() ?? 'jpg' }
}

// --- Tailles, couleurs et stock à la création (D72) ----------------------------
export interface BuilderColor {
  name: string
  hex: string
}
export interface VariantDraft {
  size: string | null
  color_name: string | null
  color_hex: string | null
  quantity: number
}

/** Clé d'une case de la grille des quantités (taille × couleur). */
export const comboKey = (size: string | null, color: string | null) =>
  `${size ?? ''}|${(color ?? '').trim().toLowerCase()}`

/** Couleurs nommées, sans doublon (le nom fait foi, casse ignorée). */
export function cleanColors(colors: readonly BuilderColor[]): BuilderColor[] {
  const seen = new Set<string>()
  return colors
    .map((c) => ({ name: c.name.trim(), hex: c.hex }))
    .filter((c) => c.name && !seen.has(c.name.toLowerCase()) && seen.add(c.name.toLowerCase()))
}

/**
 * Une variante par combinaison taille × couleur. Sans taille : une variante par couleur ; sans couleur : une par
 * taille ; ni l'un ni l'autre : une variante unique.
 */
export function builderVariants(
  sizes: readonly string[],
  colors: readonly BuilderColor[],
  quantities: Readonly<Record<string, number>>,
): VariantDraft[] {
  const ss: (string | null)[] = sizes.length ? [...sizes] : [null]
  const cs: (BuilderColor | null)[] = cleanColors(colors).length ? cleanColors(colors) : [null]
  return cs.flatMap((c) =>
    ss.map((s) => ({
      size: s,
      color_name: c?.name ?? null,
      color_hex: c ? normalizeHex(c.hex) : null,
      quantity: Math.max(0, Math.floor(quantities[comboKey(s, c?.name ?? null)] ?? 0)),
    })),
  )
}

export interface BuilderState {
  sizes: string[]
  colors: BuilderColor[]
  quantities: Record<string, number>
}
export const emptyBuilder = (): BuilderState => ({ sizes: [], colors: [{ name: '', hex: '#111827' }], quantities: {} })
export const builderDrafts = (b: BuilderState): VariantDraft[] => builderVariants(b.sizes, b.colors, b.quantities)
