import { createClient } from '@supabase/supabase-js'

/** `https://x.supabase.co/rest/v1/` → `https://x.supabase.co` (chemin copié par erreur). */
export function projectOrigin(raw: string | undefined): string | undefined {
  if (!raw) return undefined
  try {
    return new URL(raw.trim()).origin
  } catch {
    return raw.trim()
  }
}

const url = projectOrigin(import.meta.env.VITE_SUPABASE_URL as string | undefined)
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined

export const isConfigured = Boolean(url && key)

/**
 * Client Supabase de l'admin. Seule la clé publique est utilisée : toutes les
 * autorisations sont vérifiées côté serveur (RLS et RPC).
 */
export const supabase = createClient(url ?? 'http://localhost', key ?? 'missing-key', {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
})
