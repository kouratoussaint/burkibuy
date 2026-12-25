import { type Category } from './api'
import { STATUS_LABELS, treeOrder } from './helpers'

/** Choix d'une liste déroulante : chaque catégorie suivie de ses types, en retrait. */
export function CategoryOptions({ list, without }: { list: readonly Category[] | undefined; without?: string }) {
  return treeOrder(list ?? [])
    .filter(({ item }) => item.id !== without)
    .map(({ item, depth }) => (
      <option key={item.id} value={item.id}>
        {'\u00a0\u00a0\u00a0'.repeat(depth)}
        {item.name}
        {item.status && item.status !== 'published' ? ` (${STATUS_LABELS[item.status].toLowerCase()})` : ''}
      </option>
    ))
}
