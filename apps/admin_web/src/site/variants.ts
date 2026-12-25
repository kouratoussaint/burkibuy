import type { Variant } from './api'

export const same = (a: string | null, b: string | null) => (a ?? '').toLowerCase() === (b ?? '').toLowerCase()
export const colorsOf = (v: Variant[]) => v.filter((x, i) => x.color && v.findIndex((y) => same(y.color, x.color)) === i)
export const sizesOf = (v: Variant[]) => v.flatMap((x, i) => (x.size && v.findIndex((y) => same(y.size, x.size)) === i ? [x.size] : []))
/** Combinaison choisie ; null tant qu'une taille reste à choisir. */
export function pickVariant(v: Variant[], color: string | null, size: string | null): Variant | null {
  if (sizesOf(v).length > 0 && !size) return null
  return v.find((x) => (colorsOf(v).length === 0 || same(x.color, color)) && (sizesOf(v).length === 0 || same(x.size, size))) ?? null
}
