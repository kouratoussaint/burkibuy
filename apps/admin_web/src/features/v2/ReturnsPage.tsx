import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { PeekLinks } from '../peek/Peek'
import { dateTime } from '../../ui/format'
import { decideReturn, fetchOpenReturns, RETURN_REASONS, type ReturnRequest } from './v2Api'

/** Demandes de retour (lot 10.8) : accepter avec consigne, refuser avec raison, clôturer. */
export function ReturnsPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('orders.manage')
  const queryClient = useQueryClient()
  const [notes, setNotes] = useState<Record<string, string>>({})
  const returns = useQuery({ queryKey: ['returns'], queryFn: fetchOpenReturns, enabled: allowed })
  const decide = useMutation({
    mutationFn: (v: { r: ReturnRequest; status: 'accepted' | 'rejected' | 'closed' }) =>
      decideReturn(v.r.id, v.status, notes[v.r.id]),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['returns'] }),
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Gérer les commandes ».
      </p>
    )
  }
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Retours</h1>
      </header>
      {(returns.isError || decide.isError) && (
        <p className="mm-banner mm-banner--error" role="alert">
          {(returns.error ?? decide.error)?.message}
        </p>
      )}
      {returns.data?.length === 0 && <p className="mm-muted">Aucune demande de retour.</p>}
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Commande et client</th>
              <th>Motif</th>
              <th>Souhait</th>
              <th>Précisions</th>
              <th>Consigne ou raison</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {returns.data?.map((r) => (
              <tr key={r.id}>
                <td>
                  <PeekLinks
                    customerName={r.customer_name}
                    customerId={r.customer_id}
                    orderId={r.order_id}
                    orderNumber={r.orders?.number}
                  />
                  <small className="mm-muted pf-note">Demandé le {dateTime(r.created_at)}</small>
                </td>
                <td>{RETURN_REASONS[r.reason]}</td>
                <td>{r.wish === 'exchange' ? 'Échange' : 'Remboursement'}</td>
                <td>{r.description ?? '—'}</td>
                <td>
                  <input
                    className="mm-input"
                    aria-label={`Consigne ${r.orders?.number ?? ''}`}
                    value={notes[r.id] ?? ''}
                    onChange={(e) => setNotes({ ...notes, [r.id]: e.target.value })}
                  />
                </td>
                <td className="mm-row">
                  {r.status === 'pending' ? (
                    <>
                      <button
                        type="button"
                        className="mm-button"
                        onClick={() => decide.mutate({ r, status: 'accepted' })}
                      >
                        Accepter
                      </button>
                      <button
                        type="button"
                        className="mm-button mm-button--secondary"
                        disabled={!(notes[r.id] ?? '').trim()}
                        onClick={() => decide.mutate({ r, status: 'rejected' })}
                      >
                        Refuser
                      </button>
                    </>
                  ) : (
                    <button
                      type="button"
                      className="mm-button mm-button--secondary"
                      onClick={() => decide.mutate({ r, status: 'closed' })}
                    >
                      Clôturer
                    </button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  )
}
