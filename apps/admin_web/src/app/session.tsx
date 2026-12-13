import type { Session } from '@supabase/supabase-js'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState, type ReactNode } from 'react'
import { supabase } from '../lib/supabase'
import { SessionContext, type SessionState } from './session-context'

/** Session Supabase et permissions de l'utilisateur (RPC my_permissions). */
export function SessionProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null)
  const [loading, setLoading] = useState(true)
  const queryClient = useQueryClient()

  useEffect(() => {
    void supabase.auth.getSession().then(({ data }) => {
      setSession(data.session)
      setLoading(false)
    })
    const { data } = supabase.auth.onAuthStateChange((_event, next) => {
      setSession(next)
      void queryClient.invalidateQueries({ queryKey: ['my_permissions'] })
    })
    return () => data.subscription.unsubscribe()
  }, [queryClient])

  const permissionsQuery = useQuery({
    queryKey: ['my_permissions', session?.user.id],
    enabled: Boolean(session),
    queryFn: async () => {
      const { data, error } = await supabase.rpc('my_permissions')
      if (error) throw error
      return new Set<string>((data as string[] | null) ?? [])
    },
  })

  const value: SessionState = {
    session,
    loading,
    permissions: permissionsQuery.data ?? new Set<string>(),
    permissionsLoading: Boolean(session) && permissionsQuery.isPending,
    signOut: async () => {
      await supabase.auth.signOut()
      queryClient.clear()
    },
  }
  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>
}
