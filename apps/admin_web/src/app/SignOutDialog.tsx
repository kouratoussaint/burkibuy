import { useState } from 'react'
import { createPortal } from 'react-dom'
import { useDialog } from '../ui/list/useDialog'
import { useSession } from './session-context'
import './signOut.css'

/** « Se déconnecter ? » (maquette CP-9) : la même question sur le site, dans Ma boutique et dans la console. */
function SignOutDialog({ onConfirm, onClose }: { onConfirm: () => Promise<void>; onClose: () => void }) {
  const [busy, setBusy] = useState(false)
  const box = useDialog(onClose)
  return createPortal(
    <div className="so-back" role="presentation" onMouseDown={(e) => e.target === e.currentTarget && !busy && onClose()}>
      <section ref={box} role="dialog" aria-modal="true" aria-label="Se déconnecter ?" tabIndex={-1} className="so-box">
        <h2>Se déconnecter ?</h2>
        <p>Votre panier, vos favoris et vos commandes restent sur votre compte.</p>
        <div>
          <button type="button" disabled={busy} onClick={onClose}>
            Rester connecté
          </button>
          <button
            type="button"
            className="so-out"
            disabled={busy}
            onClick={() => {
              setBusy(true)
              void onConfirm().finally(() => setBusy(false))
            }}
          >
            Se déconnecter
          </button>
        </div>
      </section>
    </div>,
    document.body,
  )
}

/** Bouton de déconnexion : [ask] pose la question, [dialog] se place dans la page. */
export function useSignOut(after?: () => void) {
  const { signOut } = useSession()
  const [asking, setAsking] = useState(false)
  const confirm = async () => {
    await signOut()
    setAsking(false)
    after?.()
  }
  return { ask: () => setAsking(true), dialog: asking ? <SignOutDialog onConfirm={confirm} onClose={() => setAsking(false)} /> : null }
}
