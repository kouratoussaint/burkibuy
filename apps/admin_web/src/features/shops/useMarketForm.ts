import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { countChanges } from '../settings/countChanges'
import { useSession } from '../../app/session-context'
import { getCategoryRates, getMarketSettings, type MarketSettings, parseRate, saveCategoryRates, saveMarketSettings, setCommission } from './shopsApi'

/** Brouillon des réglages de la place de marché, partagé par la page Place de marché et « Site et application ». */
export function useMarketForm(enabled = true) {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const q = useQuery({ queryKey: ['market-settings'], queryFn: getMarketSettings, enabled })
  const [draft, setDraft] = useState<MarketSettings | null>(null)
  const [saved, setSaved] = useState(false)
  const form = draft ?? q.data ?? null
  // Commission par catégorie (lot 5) : taux saisis, par catégorie ; null : taux général.
  const cats = useQuery({ queryKey: ['category-rates'], queryFn: getCategoryRates, enabled })
  const [rates, setRates] = useState<Record<string, string | null>>({})
  const savedRate = (id: string) => {
    const r = cats.data?.categories.find((c) => c.id === id)?.rate
    return r == null ? null : String(r).replace('.', ',')
  }
  const changedRates = Object.entries(rates).filter(([id, r]) => r !== savedRate(id))
  const canRate = permissions.has('shops.commission')
  const save = useMutation({
    mutationFn: async () => {
      const f = form!
      const rate = parseRate(f.rate)
      const rateChanged = canRate && f.rate.trim() !== q.data?.rate
      if (rateChanged && (rate === null || Number.isNaN(rate))) {
        throw new Error('Commission générale : un taux entre 0 et 100, avec deux décimales au plus.')
      }
      const next: Record<string, number | null> = {}
      for (const [id, r] of changedRates) {
        const n = r === null ? null : parseRate(r)
        if (r !== null && (n === null || Number.isNaN(n))) throw new Error('Commission par catégorie : un taux entre 0 et 100, avec deux décimales au plus.')
        next[id] = n
      }
      if (countChanges(q.data, draft) > 0) await saveMarketSettings(f)
      if (rateChanged) await setCommission(rate, null)
      if (changedRates.length > 0) queryClient.setQueryData(['category-rates'], await saveCategoryRates(next))
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['market-settings'] })
      await queryClient.invalidateQueries({ queryKey: ['shops'] })
      await queryClient.invalidateQueries({ queryKey: ['setting', 'returns.no_delay'] })
      setDraft(null)
      setRates({})
      setSaved(true)
    },
  })
  const set = (patch: Partial<MarketSettings>) => {
    if (!form) return
    setSaved(false)
    setDraft({ ...form, ...patch })
  }
  return { q, form, set, saved, save, canRate, changes: countChanges(q.data, draft) + changedRates.length, cats, rateOf: (id: string) => (id in rates ? rates[id]! : savedRate(id)), setRate: (id: string, r: string | null) => {
      setSaved(false)
      setRates((x) => ({ ...x, [id]: r }))
    }, reset: () => {
      setDraft(null)
      setRates({})
    } }
}
export type MarketForm = ReturnType<typeof useMarketForm>
