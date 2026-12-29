import { useMutation } from '@tanstack/react-query'
import { useState } from 'react'
import { fetchStatement } from './shopsApi'

/** Télécharge le relevé d'un mois en PDF (lot C3). La bibliothèque PDF n'est chargée qu'au premier relevé. */
export function useStatementPdf(shopId: string | null) {
  const [month, setMonth] = useState<string | null>(null)
  const pdf = useMutation({
    mutationFn: async (m: string) => {
      setMonth(m)
      const [s, { downloadStatementPdf }] = await Promise.all([fetchStatement(shopId, m), import('../../lib/statementPdf')])
      await downloadStatementPdf(s)
    },
    onSettled: () => setMonth(null),
  })
  return { download: (m: string) => pdf.mutate(m), busyMonth: month, error: pdf.error }
}
