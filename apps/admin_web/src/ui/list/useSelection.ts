import { useMemo, useState } from 'react'

/** Lignes cochées. Une ligne qui n'est plus affichée (filtre, onglet, page) ne compte plus. */
export function useSelection<T>(rows: T[], idOf: (row: T) => string) {
  const [ids, setIds] = useState<ReadonlySet<string>>(new Set())
  const picked = useMemo(() => rows.filter((r) => ids.has(idOf(r))), [rows, ids, idOf])
  const set = (list: string[], on: boolean) =>
    setIds((old) => {
      const next = new Set(old)
      for (const id of list) {
        if (on) next.add(id)
        else next.delete(id)
      }
      return next
    })
  return {
    picked,
    has: (id: string) => ids.has(id),
    set,
    toggle: (id: string) => set([id], !ids.has(id)),
    clear: () => setIds(new Set()),
    toggleAll: () => set(rows.map(idOf), picked.length < rows.length),
  }
}
export type Selection<T> = ReturnType<typeof useSelection<T>>
