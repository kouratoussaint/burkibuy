import { ReceiptButton } from './ReceiptButton'
import { PaymentLogo } from '../../components/PaymentLogo'
import { useMutation } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { fcfa } from '../orders/ordersApi'
import { showFx } from '../../lib/fx'
import {
  METHOD_LABELS,
  type Payment,
  type PaymentMethod,
  recordPayment,
  SELECTABLE_METHODS,
  voidPayment,
  when,
} from './paymentsApi'

/** Paiements d'une commande dans la fiche de l'admin : reçus, reste à payer, encaisser, annuler. */
export function PaymentsSection(props: {
  orderId: string
  status: string
  payments: Payment[]
  paid: number
  balance: number
  onChanged: () => void
}) {
  const { permissions } = useSession()
  const canRecord = permissions.has('payments.record') && props.balance > 0 && props.status !== 'cancelled'
  const canVoid = permissions.has('payments.void')
  const [open, setOpen] = useState(false)
  const [key, setKey] = useState(() => crypto.randomUUID())
  const [amount, setAmount] = useState('')
  const [method, setMethod] = useState<PaymentMethod>('cash')
  const [reference, setReference] = useState('')
  const [note, setNote] = useState('')
  const [voiding, setVoiding] = useState<string | null>(null)
  const [reason, setReason] = useState('')
  const [message, setMessage] = useState<string | null>(null)
  const record = useMutation({
    mutationFn: () => {
      const n = Number(amount.replace(/\s/g, ''))
      if (!Number.isInteger(n) || n <= 0) throw new Error('Indiquez le montant reçu.')
      return recordPayment({ orderId: props.orderId, amount: n, method, key, reference, note })
    },
    onSuccess: (receipt) => {
      showFx({ kind: 'cash', title: 'Encaissement enregistré', body: `Reçu ${receipt}` }, 'cash')
      setMessage(`Encaissement enregistré : reçu ${receipt}.`)
      setOpen(false)
      setKey(crypto.randomUUID())
      props.onChanged()
    },
  })
  const cancel = useMutation({
    mutationFn: (id: string) => voidPayment(id, reason.trim()),
    onSuccess: () => {
      setVoiding(null)
      setReason('')
      setMessage('Encaissement annulé.')
      props.onChanged()
    },
  })
  const error = record.error ?? cancel.error

  return (
    <section className="mm-stack" aria-label="Paiements">
      <h3>Paiements</h3>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {props.payments.length === 0 ? (
        <p className="mm-muted">Rien n’est encore payé.</p>
      ) : (
        <ul>
          {props.payments.map((p) => (
            <li key={p.id}>
              <span style={p.voided ? { textDecoration: 'line-through' } : undefined}>
                Reçu {p.receipt_number} · {fcfa(p.amount_fcfa)}
              </span>{' '}
              <small className="mm-muted">
                — <PaymentLogo method={p.method} size={18} />
                {[METHOD_LABELS[p.method], p.reference, when(p.received_at), p.received_by].filter(Boolean).join(' · ')}
                {p.voided && ` · annulé : ${p.void_reason ?? ''}`}
              </small>{' '}
              <ReceiptButton paymentId={p.id} receipt={p.receipt_number} />
              {canVoid &&
                !p.voided &&
                (voiding === p.id ? (
                  <span className="mm-row">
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
                  </span>
                ) : (
                  <button type="button" className="mm-button mm-button--ghost" onClick={() => setVoiding(p.id)}>
                    Annuler
                  </button>
                ))}
            </li>
          ))}
        </ul>
      )}
      <p>
        Payé : {fcfa(props.paid)} · <strong>Reste à payer : {fcfa(props.balance)}</strong>
      </p>
      {canRecord &&
        (open ? (
          <div className="mm-stack">
            <div className="mm-row">
              <label className="mm-field">
                <span>Montant reçu (FCFA)</span>
                <input
                  className="mm-input"
                  inputMode="numeric"
                  value={amount}
                  onChange={(e) => setAmount(e.target.value)}
                />
              </label>
              <label className="mm-field">
                <span>Moyen</span>
                <select
                  className="mm-input"
                  value={method}
                  onChange={(e) => setMethod(e.target.value as PaymentMethod)}
                >
                  {SELECTABLE_METHODS.map((k) => (
                    <option key={k} value={k}>
                      {METHOD_LABELS[k]}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            <label className="mm-field">
              <span>Référence (facultatif)</span>
              <input
                className="mm-input"
                maxLength={80}
                value={reference}
                onChange={(e) => setReference(e.target.value)}
              />
            </label>
            <label className="mm-field">
              <span>Note (facultatif)</span>
              <input className="mm-input" maxLength={300} value={note} onChange={(e) => setNote(e.target.value)} />
            </label>
            <div className="mm-row">
              <button type="button" className="mm-button" disabled={record.isPending} onClick={() => record.mutate()}>
                Enregistrer l’encaissement
              </button>
              <button type="button" className="mm-button mm-button--ghost" onClick={() => setOpen(false)}>
                Retour
              </button>
            </div>
          </div>
        ) : (
          <div>
            <button
              type="button"
              className="mm-button"
              onClick={() => {
                setAmount(String(props.balance))
                setOpen(true)
              }}
            >
              Encaisser
            </button>
          </div>
        ))}
    </section>
  )
}
