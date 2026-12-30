import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { countChanges } from '../settings/countChanges'
import { useSession } from '../../app/session-context'
import { getMarketSettings, type MarketSettings, parseRate, saveMarketSettings, setCommission } from './shopsApi'

/** Brouillon des réglages de la place de marché, partagé par la page Place de marché et « Site et application ». */
export function useMarketForm(enabled = true) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const q = useQuery({ queryKey: ['market-settings'], queryFn: getMarketSettings, enabled })
  const [draft, setDraft] = useState<MarketSettings | null>(null)
  const [saved, setSaved] = useState(false)
  const form = draft ?? q.data ?? null
  const canRate = permissions.has('shops.commission')
  const save = useMutation({
    mutationFn: async () => {
      const f = form!
      const rate = parseRate(f.rate)
      const rateChanged = canRate && f.rate.trim() !== q.data?.rate
      if (rateChanged && (rate === null || Number.isNaN(rate))) {
        throw new Error('Commission générale : un taux entre 0 et 100, avec deux décimales au plus.')
      }
      await saveMarketSettings(f)
      if (rateChanged) await setCommission(rate, null)
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['market-settings'] })
      await queryClient.invalidateQueries({ queryKey: ['shops'] })
      await queryClient.invalidateQueries({ queryKey: ['setting', 'returns.no_delay'] })
      setDraft(null)
      setSaved(true)
    },
  })
  const set = (patch: Partial<MarketSettings>) => {
    if (!form) return
    setSaved(false)
    setDraft({ ...form, ...patch })
  }
  return { q, form, set, saved, save, canRate, changes: countChanges(q.data, draft), reset: () => setDraft(null) }
}
export type MarketForm = ReturnType<typeof useMarketForm>
