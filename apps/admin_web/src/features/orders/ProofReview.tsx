import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { proofUrl, METHOD_NAMES } from '../v2/v2Api'
import { Icon } from '../../ui/Icon'
import { ImageViewer } from '../../ui/ImageViewer'
import { PayMethod } from '../../ui/ui'
import { money } from '../../ui/format'

export interface ReviewableProof {
  id: string
  method: 'orange_money' | 'moov_money'
  amount_fcfa: number
  image_path: string | null
  created_at: string
}

/** Image d'une capture (lien signé 10 min) ; un clic l'ouvre en grand dans le lecteur interne. */
export function ProofImage({ path, height = 200 }: { path: string | null; height?: number }) {
  const url = useQuery({ queryKey: ['proof-url', path], queryFn: () => proofUrl(path ?? ''), enabled: !!path })
  const [open, setOpen] = useState(false)
  if (!url.data) return <div className="v3-proof__img v3-proof__img--empty" style={{ height }} aria-hidden="true" />
  return (
    <>
      <button type="button" className="v3-proof__img" style={{ height }} onClick={() => setOpen(true)}>
        <img src={url.data} alt="Capture de la transaction" />
        <span className="v3-proof__zoom">
          <Icon name="zoom" label="Agrandir" />
        </span>
      </button>
      {open && <ImageViewer src={url.data} alt="Capture de la transaction" onClose={() => setOpen(false)} />}
    </>
  )
}

/**
 * Vérification d'une capture (maquette W3-Fiche-commande) : la capture, le montant attendu, le montant lu à saisir ;
 * Valider = encaissement et reçu, Refuser = motif obligatoire envoyé au client.
 */
export function ProofReview({
  proof,
  expected,
  from,
  busy,
  onReview,
}: {
  proof: ReviewableProof
  expected: number
  from?: string | null
  busy: boolean
  onReview: (accept: boolean, amount?: number, reason?: string) => void
}) {
  const [amount, setAmount] = useState(String(proof.amount_fcfa))
  const [refusing, setRefusing] = useState(false)
  const [reason, setReason] = useState('')
  const value = Number(amount.replace(/\D/g, ''))
  const ago = new Date(proof.created_at).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })

  return (
    <div className="v3-proof">
      <ProofImage path={proof.image_path} />
      <div className="v3-proof__side">
        <p className="v3-proof__meta">
          <PayMethod method={proof.method} size={22} /> {METHOD_NAMES[proof.method]} · envoyée{' '}
          {from ? `par ${from} ` : ''}
          le {ago} · déclaré <b>{money(proof.amount_fcfa)}</b> · reste attendu <b>{money(expected)}</b>
        </p>
        <label className="v3-field">
          Montant constaté (FCFA)
          <span className="v3-input v3-input--sm">
            <input inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value)} />
            {value === expected && value > 0 && (
              <span className="v3-ok">
                <Icon name="check" size={14} stroke={3} />
                Montant exact
              </span>
            )}
          </span>
        </label>
        {refusing ? (
          <>
            <label className="v3-field">
              Motif du refus (envoyé au client)
              <span className="v3-input v3-input--sm">
                <input
                  value={reason}
                  autoFocus
                  onChange={(e) => setReason(e.target.value)}
                  placeholder="ex. montant illisible"
                />
              </span>
            </label>
            <div className="v3-row">
              <button
                type="button"
                className="v3-btn v3-btn--dark"
                disabled={busy || !reason.trim()}
                onClick={() => onReview(false, undefined, reason.trim())}
              >
                <Icon name="x" size={16} />
                Refuser la capture
              </button>
              <button type="button" className="v3-btn" onClick={() => setRefusing(false)}>
                Annuler
              </button>
            </div>
          </>
        ) : (
          <div className="v3-row">
            <button
              type="button"
              className="v3-btn v3-btn--primary"
              disabled={busy || !(value > 0)}
              onClick={() => onReview(true, value)}
            >
              <Icon name="check" size={16} stroke={2.5} />
              Valider l’encaissement
            </button>
            <button type="button" className="v3-btn" disabled={busy} onClick={() => setRefusing(true)}>
              <Icon name="x" size={16} />
              Refuser avec un motif
            </button>
          </div>
        )}
      </div>
    </div>
  )
}
