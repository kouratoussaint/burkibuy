/** Dernier espace utilisé sur ce navigateur (B23) : un vendeur ou un membre de l'équipe y revient après sa connexion. */
const KEY = 'bb.espace'
export type Space = 'site' | 'console' | 'boutique'

export function rememberSpace(space: Space): void {
  try {
    localStorage.setItem(KEY, space)
  } catch {
    // Stockage indisponible : la connexion ouvrira l'espace du profil.
  }
}
export function lastSpace(): Space {
  try {
    const v = localStorage.getItem(KEY)
    return v === 'site' || v === 'boutique' ? v : 'console'
  } catch {
    return 'console'
  }
}
/** Page à ouvrir après la connexion : [next] demandé, sinon l'espace du profil. Une adresse extérieure est refusée. */
export function afterLogin(next: string | null, staff: boolean): string {
  if (next && /^\/(?![/\\])/.test(next)) return next
  const last = lastSpace()
  if (last === 'boutique') return '/ma-boutique'
  return staff && last === 'console' ? '/console' : '/'
}
