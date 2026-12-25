import { useQuery } from '@tanstack/react-query'
import { type Cart, getCards } from './api'
import { useSite } from './context'

export function useCartCards(cart: Cart | undefined) {
  const { city } = useSite()
  const ids = [...new Set((cart?.items ?? []).map((i) => i.product_id))].sort()
  const q = useQuery({ queryKey: ['site', 'cards', ids, city], queryFn: () => getCards(ids, city), enabled: ids.length > 0, staleTime: 60_000 })
  return new Map((q.data ?? []).map((c) => [c.id, c]))
}
