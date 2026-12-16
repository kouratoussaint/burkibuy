import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { fcfa, fetchPendingProofs, METHOD_NAMES, type PendingProof, proofUrl, reviewProof } from './v2Api'
import { PaymentLogo } from '../../components/PaymentLogo'

/** Captures de paiement à vérifier (lot 10.8, maquette ADM-Paiements) : valider au montant constaté ou refuser. */
export function CapturesPage() {
  const { permissions } = useSession()
  const allowed = permissions.has('payments.record')
  const queryClient = useQueryClient()
  const [message, setMessage] = useState<string | null>(null)
  const proofs = useQuery({ queryKey: ['proofs'], queryFn: fetchPendingProofs, enabled: allowed })
  const review = useMutation({
    mutationFn: (v: { proof: PendingProof; accept: boolean; amount?: number; reason?: string }) =>
      reviewProof(v.proof.id, v.accept, v.amount, v.reason),
    onSuccess: (r, v) => {
      setMessage(
        v.accept
          ? `Paiement enregistré : reçu ${String(r.receipt_number ?? '')}.`
          : 'Capture refusée ; le client est prévenu.',
      )
      return queryClient.invalidateQueries({ queryKey: ['proofs'] })
    },
  })
  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Encaissements ».
      </p>
    )
  }
  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Captures à vérifier</h1>
      </header>
      <p className="mm-muted">
        Vérifiez chaque transaction sur le relevé Orange Money ou Moov Money avant de la valider.
      </p>
      {message && (
        <p className="mm-banner mm-banner--success" role="status">
          {message}
        </p>
      )}
      {(proofs.isError || review.isError) && (
        <p className="mm-banner mm-banner--error" role="alert">
          {(proofs.error ?? review.error)?.message}
        </p>
      )}
      {proofs.data?.length === 0 && <p className="mm-muted">Aucune capture à vérifier.</p>}
      <div className="mm-media-grid">
        {proofs.data?.map((p) => (
          <ProofCard
            key={p.id}
            proof={p}
            title={`${p.number} · ${p.customer}`}
            detail={`reste ${fcfa(p.balance_fcfa)}`}
            busy={review.isPending}
            onReview={(accept, amount, reason) => review.mutate({ proof: p, accept, amount, reason })}
          />
        ))}
      </div>
    </section>
  )
}

/** Capture à vérifier : image, montant constaté, valider ou refuser (écran Captures et fiche commande). */
export function ProofCard(props: {
  proof: Pick<PendingProof, 'id' | 'method' | 'amount_fcfa' | 'image_path'>
  title: string
  detail?: string
  busy: boolean
  onReview: (accept: boolean, amount?: number, reason?: string) => void
}) {
  const { proof: p } = props
  const [amount, setAmount] = useState(String(p.amount_fcfa))
  const [reason, setReason] = useState('')
  const url = useQuery({
    queryKey: ['proof-url', p.image_path],
    queryFn: () => proofUrl(p.image_path ?? ''),
    enabled: !!p.image_path,
  })
  return (
    <article className="mm-card mm-stack" aria-label={`Capture ${props.title}`}>
      <strong>{props.title}</strong>
      <span className="mm-muted">
        <PaymentLogo method={p.method} />
        {METHOD_NAMES[p.method]} · déclaré {fcfa(p.amount_fcfa)}
        {props.detail && ` · ${props.detail}`}
      </span>
      {url.data ? (
        <a href={url.data} target="_blank" rel="noreferrer">
          <img
            src={url.data}
            alt="Capture de la transaction"
            style={{ maxWidth: '100%', maxHeight: 320, objectFit: 'contain' }}
          />
        </a>
      ) : (
        <div className="mm-thumb mm-thumb--empty" />
      )}
      <label className="mm-field">
        Montant constaté (FCFA)
        <input className="mm-input" inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value)} />
      </label>
      <button
        type="button"
        className="mm-button"
        disabled={props.busy}
        onClick={() => props.onReview(true, Number(amount.replace(/\D/g, '')))}
      >
        Valider et émettre le reçu
      </button>
      <label className="mm-field">
        Motif du refus
        <input className="mm-input" value={reason} onChange={(e) => setReason(e.target.value)} />
      </label>
      <button
        type="button"
        className="mm-button mm-button--danger"
        disabled={props.busy || reason.trim() === ''}
        onClick={() => props.onReview(false, undefined, reason.trim())}
      >
        Refuser
      </button>
    </article>
  )
}
