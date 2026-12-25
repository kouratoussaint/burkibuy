import '../../styles/console.css'
import { useMutation } from '@tanstack/react-query'
import { useEffect, useRef } from 'react'
import { useSearchParams } from 'react-router'
import logoUrl from '../../assets/brand/logo.png'
import { toFrench } from '../../lib/errors'
import { supabase } from '../../lib/supabase'
import { Icon } from '../../ui/Icon'

interface Result {
  email: string | null
  promotions: boolean
}

async function unsubscribe(token: string, subscribe: boolean): Promise<Result> {
  const { data, error } = await supabase.rpc('email_unsubscribe', { p_token: token, p_subscribe: subscribe })
  if (error) throw new Error(toFrench(error))
  return data as Result
}

/**
 * Page publique « Ne plus recevoir ces e-mails » (D96, maquette EC-M-Desabonnement) : ouverte depuis le lien d'un
 * e-mail Promotions, sans connexion. Le jeton du lien coupe les e-mails Promotions du client ; il peut les rétablir.
 */
export function UnsubscribePage() {
  const [params] = useSearchParams()
  const token = params.get('t') ?? ''
  const action = useMutation({ mutationFn: (subscribe: boolean) => unsubscribe(token, subscribe) })
  const started = useRef(false)
  useEffect(() => {
    if (started.current || !token) return
    started.current = true
    action.mutate(false)
  }, [token, action])

  const r = action.data
  return (
    <main className="ec-unsub">
      <img src={logoUrl} alt="BurkiBuy" />
      {!token || action.isError ? (
        <>
          <h1>Lien invalide</h1>
          <p className="mm-muted">
            {action.error?.message ?? 'Ce lien est incomplet.'} Vous pouvez régler vos e-mails dans l’application :
            Profil › Notifications.
          </p>
        </>
      ) : !r ? (
        <p>Un instant…</p>
      ) : (
        <>
          <div className="ec-unsub__ok">
            <Icon name="check" size={38} />
          </div>
          <h1>{r.promotions ? 'C’est noté' : 'C’est fait'}</h1>
          <p className="mm-muted">
            {r.promotions ? (
              <>
                {r.email ?? 'Votre adresse'} recevra de nouveau les e-mails <b>Promotions</b> de BurkiBuy.
              </>
            ) : (
              <>
                {r.email ?? 'Votre adresse'} ne recevra plus les e-mails <b>Promotions</b> de BurkiBuy.
                <br />
                Les e-mails de vos commandes continuent.
              </>
            )}
          </p>
          {!r.promotions && (
            <div className="ec-unsub__box">
              Vous avez changé d’avis ?
              <div style={{ marginTop: 10 }}>
                <button
                  type="button"
                  className="mm-button mm-button--secondary"
                  disabled={action.isPending}
                  onClick={() => action.mutate(true)}
                >
                  Recevoir de nouveau les promotions
                </button>
              </div>
            </div>
          )}
          <p className="mm-muted">Vous pouvez aussi régler vos e-mails dans l’application : Profil › Notifications.</p>
        </>
      )}
    </main>
  )
}
