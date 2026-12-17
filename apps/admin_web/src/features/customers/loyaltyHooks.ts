import { useQuery } from '@tanstack/react-query'
import { getCustomerLoyalty } from '../settings/loyalty'

const signed = (n: number) => (n > 0 ? `+${n}` : String(n))

export const customerLoyaltyKey = (id: string) => ['customer-loyalty', id]

/** Points d'une commande dans la liste de la fiche client (« +32 », « −200 utilisés »). */
export function useOrderPoints(userId: string) {
  const q = useQuery({ queryKey: customerLoyaltyKey(userId), queryFn: () => getCustomerLoyalty(userId) })
  const d = q.data
  return (orderId: string): string | null => {
    if (!d?.enabled) return null
    const earned = d.orders[orderId]
    if (earned !== undefined) return signed(earned)
    const pending = d.pending.find((p) => p.order_id === orderId)
    if (pending?.points) return `+${pending.points} en attente`
    const used = d.history.find((h) => h.order_id === orderId && h.kind === 'used')
    return used ? `${used.points} utilisés` : null
  }
}
