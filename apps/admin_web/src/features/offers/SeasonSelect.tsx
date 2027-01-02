import { useQuery } from '@tanstack/react-query'
import { getSeasonsToJoin, type SeasonOption } from './offersApi'

/** Vente de saison d'une nouvelle promotion ; rien quand aucune n'est ouverte. */
export function SeasonSelect({ value, onChange, className, inputClass }: { value: string; onChange: (s: SeasonOption | null) => void; className: string; inputClass?: string }) {
  const q = useQuery({ queryKey: ['seasons', 'to-join'], queryFn: getSeasonsToJoin, staleTime: 60_000 })
  if (!q.data?.length) return null
  return (
    <label className={className}>
      <span>Vente de saison</span>
      <select className={inputClass} value={value} onChange={(e) => onChange(q.data.find((s) => s.id === e.target.value) ?? null)}>
        <option value="">Aucune</option>
        {q.data.map((s) => (
          <option key={s.id} value={s.id}>
            {s.name}
          </option>
        ))}
      </select>
    </label>
  )
}
