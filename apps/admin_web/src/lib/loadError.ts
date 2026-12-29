import { ZodError } from 'zod'
import { supabase } from './supabase'

/** Texte montré quand des données reçues ne sont pas lisibles (lot C1) : jamais le message technique. */
export const UNREADABLE = 'Impossible d’afficher ces informations. Le problème est signalé à l’équipe technique.'

/** Message technique (données mal formées, erreur du programme) plutôt qu'une phrase en français pour l'équipe. */
export function isTechnical(e: unknown): boolean {
  if (e instanceof ZodError) return true
  const m = e instanceof Error ? e.message : String(e)
  return /^\s*[[{]/.test(m) || /\b(expected|received|undefined|null is not|cannot read|TypeError|SyntaxError)\b/i.test(m)
}

const sent = new Set<string>()
/** Signale une erreur technique au journal des erreurs (même fonction que l'application), une fois par message. */
export function reportError(e: unknown, where: string): void {
  const m = `${where} : ${e instanceof Error ? e.message : String(e)}`.slice(0, 900)
  if (sent.has(m)) return
  sent.add(m)
  void supabase.rpc('report_app_error', {
    p_message: m,
    p_stack: e instanceof Error ? (e.stack ?? null) : null,
    p_platform: 'web',
    p_fatal: false,
  }).then(() => undefined, () => undefined)
}

/**
 * Filet de sécurité de toutes les listes (lot C1) : une erreur technique est signalée, puis son message est remplacé
 * par une phrase en français, pour qu'aucun écran n'affiche de texte du programme.
 */
export function softenQueryError(e: unknown, key: readonly unknown[]): void {
  if (!isTechnical(e) || !(e instanceof Error)) return
  reportError(e, `Lecture ${String(key[0] ?? '')}`)
  Object.defineProperty(e, 'message', { value: UNREADABLE, configurable: true })
}
