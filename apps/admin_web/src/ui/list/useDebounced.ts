import { useEffect, useState } from 'react'

/** La recherche part quand la personne s'arrête d'écrire. */
export function useDebounced(value: string, ms = 350): string {
  const [debounced, setDebounced] = useState(value.trim())
  useEffect(() => {
    const t = setTimeout(() => setDebounced(value.trim()), ms)
    return () => clearTimeout(t)
  }, [value, ms])
  return debounced
}
