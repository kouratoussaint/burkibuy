const plain = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v)

/** Nombre de réglages qui diffèrent des valeurs enregistrées (une liste compte pour un réglage). */
export function countChanges(saved: unknown, draft: unknown): number {
  if (draft == null || saved == null) return 0
  if (plain(saved) && plain(draft)) return Object.keys(draft).reduce((n, k) => n + countKey(saved[k], draft[k]), 0)
  return JSON.stringify(saved) === JSON.stringify(draft) ? 0 : 1
}
const countKey = (a: unknown, b: unknown) => (plain(a) && plain(b) ? countChanges(a, b) : JSON.stringify(a ?? null) === JSON.stringify(b ?? null) ? 0 : 1)
