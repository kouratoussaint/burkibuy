/** Dernier espace utilisé sur ce navigateur (B23) : un membre de l'équipe y revient après sa connexion. */
const KEY = 'bb.espace'
export type Space = 'site' | 'console'

export function rememberSpace(space: Space): void {
  try {
    localStorage.setItem(KEY, space)
  } catch {
    // Stockage indisponible : la connexion ouvrira la console.
  }
}
export function lastSpace(): Space {
  try {
    return localStorage.getItem(KEY) === 'site' ? 'site' : 'console'
  } catch {
    return 'console'
  }
}
/** Page à ouvrir après la connexion : [next] demandé, sinon l'espace du profil. Une adresse extérieure est refusée. */
export function afterLogin(next: string | null, staff: boolean): string {
  if (next && /^\/(?![/\\])/.test(next)) return next
  return staff && lastSpace() === 'console' ? '/console' : '/'
}
