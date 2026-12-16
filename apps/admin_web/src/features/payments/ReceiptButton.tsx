import { useState } from 'react'
import { receiptPdf } from '../../lib/exporter'
import { getReceipt } from './receiptApi'
import { Icon } from '../../ui/Icon'

/** « Reçu PDF » : télécharge le reçu d'un encaissement. */
export function ReceiptButton({ paymentId, receipt }: { paymentId: string; receipt: string }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  return (
    <>
      <button
        type="button"
        className="v3-btn v3-btn--sm"
        disabled={busy}
        aria-label={`Télécharger le reçu ${receipt} en PDF`}
        onClick={async () => {
          setBusy(true)
          setError(null)
          try {
            await receiptPdf(await getReceipt(paymentId))
          } catch (e) {
            setError(e instanceof Error ? e.message : 'Reçu indisponible.')
          } finally {
            setBusy(false)
          }
        }}
      >
        <Icon name="doc" size={14} />
        {busy ? 'Reçu…' : 'Reçu PDF'}
      </button>
      {error && (
        <span className="v3-export__msg v3-export__msg--err" role="alert">
          {error}
        </span>
      )}
    </>
  )
}
