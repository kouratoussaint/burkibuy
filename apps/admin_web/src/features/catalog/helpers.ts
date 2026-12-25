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

/** Catégories dans l'ordre du site : chacune suivie de ses types ; [depth] sert au retrait dans les listes. */
export function treeOrder<T extends { id: string; parent_id: string | null }>(list: readonly T[]): { item: T; depth: number }[] {
  const ids = new Set(list.map((c) => c.id))
  const out: { item: T; depth: number }[] = []
  const add = (parent: string | null, depth: number) => {
    for (const c of list) {
      const root = c.parent_id === null || !ids.has(c.parent_id)
      if (depth > 6 || (parent === null ? !root : c.parent_id !== parent)) continue
      out.push({ item: c, depth })
      add(c.id, depth + 1)
    }
  }
  add(null, 0)
  return out
}

/** Marques au nom proche de [name] : une lettre de trop, en moins ou changée, ou l'une contenue dans l'autre. */
export function closeNames<T extends { name: string }>(name: string, list: readonly T[]): T[] {
  const flat = (s: string) => slugify(s).replaceAll('-', '')
  const a = flat(name)
  if (a.length < 3) return []
  return list.filter((x) => {
    const b = flat(x.name)
    if (b.length < 3) return false
    return a === b || distance(a, b) <= (Math.min(a.length, b.length) > 6 ? 2 : 1) || a.includes(b) || b.includes(a)
  })
}
function distance(a: string, b: string): number {
  let row = Array.from({ length: b.length + 1 }, (_, i) => i)
  for (let i = 1; i <= a.length; i++) {
    const next = [i]
    for (let j = 1; j <= b.length; j++) next[j] = Math.min(next[j - 1]! + 1, row[j]! + 1, row[j - 1]! + (a[i - 1] === b[j - 1] ? 0 : 1))
    row = next
  }
  return row[b.length]!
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
