import { useState, type FormEvent, type ReactNode } from 'react'
import { Navigate, useNavigate, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { supabase } from '../../lib/supabase'
import { Icon } from '../../ui/Icon'
import logoUrl from '../../assets/brand/logo.png'
import { playSound } from '../../lib/fx'

type Mode = 'login' | 'forgot' | 'sent' | 'reset' | 'done'

/** Adresse de retour du lien « Mot de passe oublié » : cette page, en mode « nouveau mot de passe ». */
function recoveryRedirect(): string {
  return `${window.location.origin}${import.meta.env.BASE_URL}connexion?nouveau-mot-de-passe=1`
}

/**
 * Connexion à la console (maquette W3-Connexion) : mêmes comptes que l'application, permissions vérifiées par le
 * serveur. « Mot de passe oublié ? » envoie le lien Supabase ; au retour, la page demande le nouveau mot de passe.
 */
export function LoginPage() {
  const { session } = useSession()
  const navigate = useNavigate()
  const [params] = useSearchParams()
  const recovering = params.has('nouveau-mot-de-passe')
  const [mode, setMode] = useState<Mode>(recovering ? 'reset' : 'login')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [show, setShow] = useState(false)
  const [error, setErrorText] = useState<{ text: string; n: number } | null>(null)
  const [busy, setBusy] = useState(false)
  // Lot R3 : une erreur joue le son d'erreur et secoue le message (même message répété : secoué à nouveau).
  const setError = (text: string | null) => {
    if (text) playSound('err')
    setErrorText((e) => (text ? { text, n: (e?.n ?? 0) + 1 } : null))
  }

  if (session && mode !== 'reset' && mode !== 'done') return <Navigate to="/" replace />

  async function onLogin(event: FormEvent) {
    event.preventDefault()
    setError(null)
    if (!email.trim() || !password) {
      setError('Saisissez votre adresse e-mail et votre mot de passe.')
      return
    }
    setBusy(true)
    const { error: authError } = await supabase.auth.signInWithPassword({ email: email.trim(), password })
    setBusy(false)
    if (authError) {
      setError(
        authError.code === 'email_not_confirmed'
          ? "Confirmez d'abord votre adresse e-mail depuis le lien reçu."
          : 'E-mail ou mot de passe incorrect.',
      )
      return
    }
    playSound('ok')
    void navigate('/', { replace: true })
  }

  async function onForgot(event: FormEvent) {
    event.preventDefault()
    setError(null)
    if (!email.trim()) {
      setError('Saisissez votre adresse e-mail.')
      return
    }
    setBusy(true)
    const { error: authError } = await supabase.auth.resetPasswordForEmail(email.trim(), {
      redirectTo: recoveryRedirect(),
    })
    setBusy(false)
    // Même message que l'adresse existe ou non : on ne révèle pas quels e-mails ont un compte.
    if (authError && authError.status !== 400) {
      setError("L'envoi a échoué. Réessayez dans quelques minutes.")
      return
    }
    setMode('sent')
  }

  async function onReset(event: FormEvent) {
    event.preventDefault()
    setError(null)
    if (!session) {
      setError('Le lien a expiré ou a déjà servi. Demandez un nouveau lien.')
      return
    }
    if (password.length < 8) {
      setError('Le mot de passe doit contenir au moins 8 caractères.')
      return
    }
    setBusy(true)
    const { error: authError } = await supabase.auth.updateUser({ password })
    setBusy(false)
    if (authError) {
      setError(
        authError.code === 'same_password'
          ? "Choisissez un mot de passe différent de l'ancien."
          : authError.code === 'reauthentication_needed'
            ? // Lot S1 (F3) : la session du lien a plus de 24 h.
              'Ce lien est trop ancien. Demandez un nouveau lien « Mot de passe oublié ».'
            : 'Le mot de passe n’a pas pu être changé. Réessayez.',
      )
      return
    }
    playSound('ok')
    setMode('done')
  }

  const errorBox = error && (
    <p key={error.n} role="alert" className="mm-banner mm-banner--error fx-shake">
      {error.text}
    </p>
  )

  const passwordField = (label: string, autoComplete: string, extra?: ReactNode) => (
    <div className="v3-field">
      <span className="v3-field__label">
        <label htmlFor="v3-password">{label}</label>
        {extra}
      </span>
      <span className="v3-input">
        <Icon name="lock" />
        <input
          id="v3-password"
          type={show ? 'text' : 'password'}
          autoComplete={autoComplete}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />
        <button type="button" className="v3-iconbtn" onClick={() => setShow((s) => !s)} aria-pressed={show}>
          <Icon name="eye" label={show ? 'Masquer le mot de passe' : 'Afficher le mot de passe'} />
        </button>
      </span>
    </div>
  )

  const emailField = (
    <label className="v3-field">
      <span className="v3-field__label">Adresse e-mail</span>
      <span className="v3-input">
        <Icon name="user" />
        <input type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
      </span>
    </label>
  )

  return (
    <main className="v3-login">
      <div className="v3-login__brand">
        <span className="v3-login__logo">
          <img src={logoUrl} alt="BurkiBuy" height={56} />
        </span>
        <div>
          <p className="v3-login__claim">
            Les boutiques du Burkina,
            <br />
            au même endroit.
          </p>
          <p className="v3-login__lead">
            Console de la boutique : commandes, paiements, livraisons, articles et équipe, au même endroit que sur
            l’application Android.
          </p>
        </div>
        <ul className="v3-login__tags">
          <li>
            <Icon name="box" />
            Commandes en direct
          </li>
          <li>
            <Icon name="wallet" />
            Captures à vérifier
          </li>
          <li>
            <Icon name="truck" />
            Livraisons
          </li>
        </ul>
      </div>
      <div className="v3-login__panel">
        {mode === 'login' && (
          <form className="v3-login__form" onSubmit={(e) => void onLogin(e)} noValidate>
            <h1>Connexion</h1>
            <p className="mm-muted">Réservée à l’équipe BurkiBuy.</p>
            {emailField}
            {passwordField(
              'Mot de passe',
              'current-password',
              <button
                type="button"
                className="v3-link"
                onClick={() => {
                  setError(null)
                  setMode('forgot')
                }}
              >
                Mot de passe oublié ?
              </button>,
            )}
            {errorBox}
            <button type="submit" className="v3-btn v3-btn--primary v3-btn--block" disabled={busy}>
              {busy ? 'Connexion…' : 'Se connecter'}
            </button>
            <p className="v3-login__note">
              <Icon name="shield" />
              Connexion chiffrée. Chaque membre voit seulement ce que son rôle permet.
            </p>
          </form>
        )}
        {mode === 'forgot' && (
          <form className="v3-login__form" onSubmit={(e) => void onForgot(e)} noValidate>
            <h1>Mot de passe oublié</h1>
            <p className="mm-muted">Nous envoyons un lien pour choisir un nouveau mot de passe.</p>
            {emailField}
            {errorBox}
            <button type="submit" className="v3-btn v3-btn--primary v3-btn--block" disabled={busy}>
              {busy ? 'Envoi…' : 'Envoyer le lien'}
            </button>
            <button type="button" className="v3-link" onClick={() => setMode('login')}>
              Retour à la connexion
            </button>
          </form>
        )}
        {mode === 'sent' && (
          <div className="v3-login__form" role="status">
            <h1>Vérifiez vos e-mails</h1>
            <p className="mm-muted">
              Si un compte existe pour {email.trim()}, un lien vient d’être envoyé. Ouvrez-le sur cet ordinateur pour
              choisir un nouveau mot de passe.
            </p>
            <button type="button" className="v3-btn v3-btn--block" onClick={() => setMode('login')}>
              Retour à la connexion
            </button>
          </div>
        )}
        {mode === 'reset' && (
          <form className="v3-login__form" onSubmit={(e) => void onReset(e)} noValidate>
            <h1>Nouveau mot de passe</h1>
            <p className="mm-muted">Au moins 8 caractères.</p>
            {passwordField('Nouveau mot de passe', 'new-password')}
            {errorBox}
            <button type="submit" className="v3-btn v3-btn--primary v3-btn--block" disabled={busy}>
              {busy ? 'Enregistrement…' : 'Enregistrer'}
            </button>
          </form>
        )}
        {mode === 'done' && (
          <div className="v3-login__form" role="status">
            <h1>Mot de passe changé</h1>
            <p className="mm-muted">Vous êtes connecté avec votre nouveau mot de passe.</p>
            <button
              type="button"
              className="v3-btn v3-btn--primary v3-btn--block"
              onClick={() => void navigate('/', { replace: true })}
            >
              Ouvrir la console
            </button>
          </div>
        )}
      </div>
    </main>
  )
}
