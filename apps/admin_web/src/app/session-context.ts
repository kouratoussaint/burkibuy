import type { Session } from '@supabase/supabase-js'
import { createContext, useContext } from 'react'

export interface SessionState {
  session: Session | null
  loading: boolean
  permissions: ReadonlySet<string>
  permissionsLoading: boolean
  signOut: () => Promise<void>
}

export const SessionContext = createContext<SessionState | null>(null)

export function useSession(): SessionState {
  const ctx = useContext(SessionContext)
  if (!ctx) throw new Error('useSession doit être utilisé dans SessionProvider')
  return ctx
}
