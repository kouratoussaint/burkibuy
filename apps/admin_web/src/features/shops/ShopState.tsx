import { Pill } from '../../ui/ui'
import type { Shop } from './shopsApi'

export function ShopState({ shop }: { shop: Pick<Shop, 'status' | 'open_reports' | 'debt_blocked'> }) {
  if (shop.status === 'suspended' && shop.debt_blocked) return <Pill tone="bad">Bloquée</Pill>
  if (shop.status === 'suspended') return <Pill tone="bad">Suspendue</Pill>
  if (shop.status === 'closed') return <Pill tone="mute">Fermée</Pill>
  if (shop.open_reports > 0) return <Pill tone="warn">Signalée</Pill>
  return <Pill tone="ok">Ouverte</Pill>
}
