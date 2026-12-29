/** Formats partagés de la console v3. */

const two = (n: number) => String(n).padStart(2, '0')

/** « 19/12/2026 » (heure locale). */
export function dateOnly(iso: string | Date): string {
  const d = typeof iso === 'string' ? new Date(iso) : iso
  return `${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()}`
}

/** « 13:20 » (heure locale). */
export function timeOnly(iso: string | Date): string {
  const d = typeof iso === 'string' ? new Date(iso) : iso
  return `${two(d.getHours())}:${two(d.getMinutes())}`
}

/** « 19/12/2026 à 13:20 » : date et heure partout (correction du 19/12/2026, même format que l'application). */
export function dateTime(iso: string | Date | null | undefined): string {
  if (iso == null || iso === '') return '—'
  return `${dateOnly(iso)} à ${timeOnly(iso)}`
}

/** « 29/12 · 16:29 », avec l'année si ce n'est pas la même : listes serrées (lot C5), la date entière reste en info-bulle. */
export function dateTimeShort(iso: string, now = new Date()): string {
  const d = new Date(iso)
  const year = d.getFullYear() === now.getFullYear() ? '' : `/${d.getFullYear()}`
  return `${two(d.getDate())}/${two(d.getMonth() + 1)}${year} · ${timeOnly(d)}`
}

/** Initiales d'un nom (2 lettres) ; « ? » sans nom. */
export function initialsOf(name: string | null | undefined): string {
  const parts = (name ?? '').trim().split(/\s+/).filter(Boolean)
  if (parts.length === 0) return '?'
  const first = parts[0]?.[0] ?? ''
  const last = parts.length > 1 ? (parts[parts.length - 1]?.[0] ?? '') : (parts[0]?.[1] ?? '')
  return (first + last).toUpperCase()
}

/** Montant en francs CFA, espaces fines comme dans l'application (« 9 000 F »). */
export function money(fcfa: number | null | undefined, unit = 'F'): string {
  if (fcfa == null) return '—'
  return `${new Intl.NumberFormat('fr-FR').format(fcfa).replace(/[\u202f\u00a0]/g, ' ')} ${unit}`
}

/** « il y a 4 min », « 09:42 », « hier », « 13 déc. » (liste des commandes). */
export function shortWhen(iso: string, now = Date.now()): string {
  const d = new Date(iso)
  const min = Math.round((now - d.getTime()) / 60_000)
  if (min < 1) return 'à l’instant'
  if (min < 60) return `il y a ${min} min`
  const today = new Date(now)
  if (d.toDateString() === today.toDateString())
    return d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })
  const yesterday = new Date(now - 86_400_000)
  if (d.toDateString() === yesterday.toDateString()) return 'hier'
  return d.toLocaleDateString('fr-FR', { day: 'numeric', month: 'short' })
}

/** Couleur d'un rôle (maquette W3-Equipe), même lecture que la console Android : par code de rôle. */
export function roleTone(code: string): 'admin' | 'manager' | 'seller' | 'cashier' | 'courier' | 'other' {
  const c = code.toLowerCase()
  if (c.includes('admin')) return 'admin'
  if (c.includes('manager') || c.includes('gerant')) return 'manager'
  if (c.includes('vendeur') || c.includes('seller') || c.includes('sales')) return 'seller'
  if (c.includes('cash') || c.includes('caiss')) return 'cashier'
  if (c.includes('livr') || c.includes('courier') || c.includes('delivery')) return 'courier'
  return 'other'
}
