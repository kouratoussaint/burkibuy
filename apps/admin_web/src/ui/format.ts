/** Formats partagés de la console v3. */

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
