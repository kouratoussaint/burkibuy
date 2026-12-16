import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { fcfa } from '../orders/ordersApi'
import { getJournal, METHOD_LABELS, type PaymentMethod, voidPayment, when } from './paymentsApi'
import { PaymentLogo } from '../../components/PaymentLogo'

const iso = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
const daysAgo = (n: number) => iso(new Date(Date.now() - n * 86_400_000))

/** Administration → Paiements (lot 8.3) : journal de caisse d'une période. */
export function PaymentsPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const allowed = permissions.has('payments.record') || permissions.has('payments.void')
  const [from, setFrom] = useState(daysAgo(0))
  const [to, setTo] = useState(daysAgo(0))
  const journal = useQuery({ queryKey: ['journal', from, to], queryFn: () => getJournal(from, to), enabled: allowed })
  const [voiding, setVoiding] = useState<string | null>(null)
  const [reason, setReason] = useState('')
  const cancel = useMutation({
    mutationFn: (id: string) => voidPayment(id, reason.trim()),
    onSuccess: () => {
      setVoiding(null)
      setReason('')
      return queryClient.invalidateQueries({ queryKey: ['journal'] })
    },
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Paiements ».
      </p>
    )
  }
  const j = journal.data
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Paiements</h1>
      </header>
      <div className="mm-row">
        <label className="mm-field">
          <span>Du</span>
          <input className="mm-input" type="date" value={from} max={to} onChange={(e) => setFrom(e.target.value)} />
        </label>
        <label className="mm-field">
          <span>Au</span>
          <input className="mm-input" type="date" value={to} min={from} onChange={(e) => setTo(e.target.value)} />
        </label>
      </div>
      {(journal.error ?? cancel.error) && (
        <p className="mm-banner mm-banner--error" role="alert">
          {(journal.error ?? cancel.error)!.message}
        </p>
      )}
      {j && (
        <div className="mm-tile">
          <p>
            Encaissé : <strong>{fcfa(j.total_fcfa)}</strong>
          </p>
          <p className="mm-muted">
            {Object.entries(j.by_method)
              .map(([m, v]) => `${METHOD_LABELS[m as PaymentMethod] ?? m} : ${fcfa(v)}`)
              .join(' · ') || 'Aucun encaissement.'}
          </p>
        </div>
      )}
      {j?.items.map((p) => (
        <article key={p.id} className="mm-tile" aria-label={`Reçu ${p.receipt_number}`}>
          <p>
            <strong style={p.voided ? { textDecoration: 'line-through' } : undefined}>
              {p.receipt_number} · {fcfa(p.amount_fcfa)}
            </strong>{' '}
            — commande {p.order_number}
          </p>
          <p className="mm-muted">
            <PaymentLogo method={p.method} size={20} />
            {[METHOD_LABELS[p.method], p.reference, when(p.received_at), p.received_by, p.note]
              .filter(Boolean)
              .join(' · ')}
            {p.voided && ` · annulé : ${p.void_reason ?? ''}`}
          </p>
          {j.can_void &&
            !p.voided &&
            (voiding === p.id ? (
              <div className="mm-row">
                <input
                  className="mm-input"
                  aria-label="Motif de l’annulation"
                  value={reason}
                  onChange={(e) => setReason(e.target.value)}
                />
                <button
                  type="button"
                  className="mm-button mm-button--danger"
                  disabled={!reason.trim() || cancel.isPending}
                  onClick={() => cancel.mutate(p.id)}
                >
                  Confirmer l’annulation
                </button>
              </div>
            ) : (
              <button type="button" className="mm-button mm-button--ghost" onClick={() => setVoiding(p.id)}>
                Annuler
              </button>
            ))}
        </article>
      ))}
    </section>
  )
}
