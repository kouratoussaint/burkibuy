import { useState, type FormEvent } from 'react'
import { Navigate, useNavigate } from 'react-router'
import { useSession } from '../../app/session-context'
import { supabase } from '../../lib/supabase'
import logoUrl from '../../assets/brand/logo.png'

/** Connexion à l'admin Web (mêmes comptes que l'application, permissions serveur). */
export function LoginPage() {
  const { session } = useSession()
  const navigate = useNavigate()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  if (session) return <Navigate to="/" replace />

  async function onSubmit(event: FormEvent) {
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
    void navigate('/', { replace: true })
  }

  return (
    <main className="mm-auth">
      <form className="mm-card mm-stack" onSubmit={(e) => void onSubmit(e)} noValidate>
        <img src={logoUrl} alt="MON MOOD." className="mm-logo mm-logo--center" height={96} />
        <h1>Se connecter</h1>
        <p className="mm-muted">Administration MON MOOD.</p>
        <label className="mm-field">
          <span>Adresse e-mail</span>
          <input type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </label>
        <label className="mm-field">
          <span>Mot de passe</span>
          <input
            type="password"
            autoComplete="current-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
          />
        </label>
        {error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {error}
          </p>
        )}
        <button type="submit" className="mm-button" disabled={busy}>
          {busy ? 'Chargement…' : 'Se connecter'}
        </button>
      </form>
    </main>
  )
}
