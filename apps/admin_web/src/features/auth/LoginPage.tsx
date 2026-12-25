import { type FormEvent, type ReactNode, useState } from 'react'
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { supabase } from '../../lib/supabase'
import { Icon } from '../../ui/Icon'
import logoUrl from '../../assets/brand/logo.png'
import { afterLogin } from '../../app/space'
import { LEGAL_PATHS } from '../legal/legalPaths'
import { strongPassword } from './password'
import './login.css'

type Mode = 'login' | 'signup' | 'forgot' | 'sent' | 'confirm' | 'reset' | 'done'


/** Adresse de retour du lien « Mot de passe oublié » : cette page, en mode « nouveau mot de passe ». */
function recoveryRedirect(): string {
  return `${window.location.origin}${import.meta.env.BASE_URL}connexion?nouveau-mot-de-passe=1`
}

/**
 * Page de connexion et d'inscription, la même pour tous (B23) : mêmes comptes que l'application, permissions vérifiées
 * par le serveur. Après la connexion, chacun retrouve la page demandée ou son espace. Un invité garde ses commandes :
 * son adresse est reliée à sa session, puis il choisit son mot de passe après avoir confirmé l'e-mail.
 */
export function LoginPage() {
  const { session, permissions, permissionsLoading } = useSession()
  const guest = session?.user.is_anonymous === true
  const navigate = useNavigate()
  const [params] = useSearchParams()
  const recovering = params.has('nouveau-mot-de-passe')
  const [mode, setMode] = useState<Mode>(recovering ? 'reset' : params.has('creer') ? 'signup' : 'login')
  const next = params.get('suite')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [again, setAgain] = useState('')
  const [terms, setTerms] = useState(false)
  const [show, setShow] = useState(false)
  const [error, setErrorText] = useState<{ text: string; n: number } | null>(null)
  const [busy, setBusy] = useState(false)
  const setError = (text: string | null) => {
    setErrorText((e) => (text ? { text, n: (e?.n ?? 0) + 1 } : null))
  }

  if (session && !guest && mode !== 'reset' && mode !== 'done') {
    // L'espace dépend des droits : on attend la réponse du serveur.
    return permissionsLoading ? <p className="mm-center">Chargement…</p> : <Navigate to={afterLogin(next, permissions.size > 0)} replace />
  }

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
    // La redirection se fait au rendu, une fois la session et les droits connus.
  }

  async function onSignup(event: FormEvent) {
    event.preventDefault()
    setError(null)
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email.trim())) return setError('Saisissez votre adresse e-mail.')
    if (!guest && !strongPassword(password)) {
      return setError('Mot de passe : 8 caractères au moins, avec une majuscule, une minuscule et un chiffre.')
    }
    if (!guest && password !== again) return setError('Les deux mots de passe ne sont pas identiques.')
    if (!terms) return setError('Acceptez les conditions pour créer votre compte.')
    setBusy(true)
    const { data: row } = await supabase.from('app_settings').select('value').eq('key', 'legal.terms_version').maybeSingle()
    const terms_version = typeof row?.value === 'string' ? row.value : null
    const back = `${window.location.origin}${import.meta.env.BASE_URL}connexion`
    const { data, error: authError } = guest
      ? await supabase.auth.updateUser({ email: email.trim(), data: { terms_version, mm_linking: true } }, { emailRedirectTo: recoveryRedirect() })
      : await supabase.auth.signUp({ email: email.trim(), password, options: { emailRedirectTo: back, data: { terms_version } } })
    setBusy(false)
    if (authError) {
      setError(
        authError.code === 'user_already_exists' || authError.code === 'email_exists'
          ? 'Un compte existe déjà avec cette adresse e-mail.'
          : authError.code === 'weak_password'
            ? 'Mot de passe : 8 caractères au moins, avec une majuscule, une minuscule et un chiffre.'
            : authError.code?.startsWith('over_')
              ? 'Trop de tentatives. Patientez un instant avant de réessayer.'
              : 'Le compte n’a pas pu être créé. Réessayez.',
      )
      return
    }
    // Compte déjà actif (confirmation d'e-mail coupée) : la redirection se fait au rendu.
    if (!('session' in data) || !data.session) setMode('confirm')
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
    if (!strongPassword(password)) {
      setError('Mot de passe : 8 caractères au moins, avec une majuscule, une minuscule et un chiffre.')
      return
    }
    setBusy(true)
    const { error: authError } = await supabase.auth.updateUser({ password, data: { mm_linking: null } })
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
    setMode('done')
  }

  const errorBox = error && (
    <p key={error.n} role="alert" className="lg__error">
      {error.text}
    </p>
  )

  const passwordField = (id: string, label: string, autoComplete: string, value: string, onChange: (v: string) => void, extra?: ReactNode) => (
    <div className="lg__field">
      <span className="lg__label">
        <label htmlFor={id}>{label}</label>
        {extra}
      </span>
      <span className="lg__input">
        <Icon name="lock" />
        <input id={id} type={show ? 'text' : 'password'} autoComplete={autoComplete} value={value} onChange={(e) => onChange(e.target.value)} />
        <button type="button" onClick={() => setShow((s) => !s)} aria-pressed={show}>
          <Icon name="eye" label={show ? 'Masquer le mot de passe' : 'Afficher le mot de passe'} />
        </button>
      </span>
    </div>
  )

  const emailField = (
    <label className="lg__field">
      <span>Adresse e-mail</span>
      <span className="lg__input">
        <Icon name="user" />
        <input type="email" autoComplete="email" placeholder="nom@exemple.bf" value={email} onChange={(e) => setEmail(e.target.value)} />
      </span>
    </label>
  )
  const go = (m: Mode) => {
    setError(null)
    setMode(m)
  }
  const tabs = (
    <>
      <h1>Bienvenue sur BurkiBuy</h1>
      <div className="lg__tabs" role="tablist" aria-label="Compte">
        <button type="button" role="tab" aria-selected={mode === 'login'} onClick={() => go('login')}>
          Se connecter
        </button>
        <button type="button" role="tab" aria-selected={mode === 'signup'} onClick={() => go('signup')}>
          Créer un compte
        </button>
      </div>
    </>
  )
  const without = (
    <>
      <hr />
      <Link to={next && next.startsWith('/valider') ? '/valider' : '/'} className="lg__btn lg__btn--line">
        Continuer sans compte
      </Link>
    </>
  )

  return (
    <main className="lg">
      <div className="lg__brand">
        <Link to="/" className="lg__logo" aria-label="BurkiBuy, accueil">
          <img src={logoUrl} alt="" height={56} />
        </Link>
        <p className="lg__claim">Achetez et vendez en toute sérénité.</p>
        <p className="lg__foot">Un seul compte pour acheter et vendre.</p>
      </div>
      <div className="lg__panel">
        <div className="lg__box">
          {mode === 'login' && (
            <>
              {tabs}
              <form className="lg__form" onSubmit={(e) => void onLogin(e)} noValidate>
                {emailField}
                {passwordField(
                  'lg-password',
                  'Mot de passe',
                  'current-password',
                  password,
                  setPassword,
                  <button type="button" className="lg__link" onClick={() => go('forgot')}>
                    Mot de passe oublié ?
                  </button>,
                )}
                {errorBox}
                <button type="submit" className="lg__btn" disabled={busy}>
                  {busy ? 'Connexion…' : 'Se connecter'}
                </button>
              </form>
              {without}
            </>
          )}
          {mode === 'signup' && (
            <>
              {tabs}
              <form className="lg__form" onSubmit={(e) => void onSignup(e)} noValidate>
                {guest && <p className="lg__muted">Vos commandes passées sans compte seront gardées. Vous choisirez votre mot de passe après avoir confirmé votre adresse.</p>}
                {emailField}
                {!guest && passwordField('lg-new', 'Mot de passe', 'new-password', password, setPassword)}
                {!guest && <p className="lg__muted">8 caractères au moins, avec une majuscule, une minuscule et un chiffre.</p>}
                {!guest && passwordField('lg-again', 'Confirmer le mot de passe', 'new-password', again, setAgain)}
                <label className="lg__terms">
                  <input type="checkbox" checked={terms} onChange={(e) => setTerms(e.target.checked)} />
                  <span>
                    J’accepte les{' '}
                    <Link to={LEGAL_PATHS.cgu} target="_blank">
                      conditions d’utilisation
                    </Link>{' '}
                    et la{' '}
                    <Link to={LEGAL_PATHS.confidentialite} target="_blank">
                      politique de confidentialité
                    </Link>
                    .
                  </span>
                </label>
                {errorBox}
                <button type="submit" className="lg__btn" disabled={busy}>
                  {busy ? 'Création…' : 'Créer mon compte'}
                </button>
              </form>
              {without}
            </>
          )}
          {mode === 'forgot' && (
            <form className="lg__form" onSubmit={(e) => void onForgot(e)} noValidate>
              <h1>Mot de passe oublié</h1>
              <p className="lg__muted">Nous envoyons un lien pour choisir un nouveau mot de passe.</p>
              {emailField}
              {errorBox}
              <button type="submit" className="lg__btn" disabled={busy}>
                {busy ? 'Envoi…' : 'Envoyer le lien'}
              </button>
              <button type="button" className="lg__link" onClick={() => go('login')}>
                Retour à la connexion
              </button>
            </form>
          )}
          {(mode === 'sent' || mode === 'confirm') && (
            <div className="lg__form" role="status">
              <h1>Vérifiez vos e-mails</h1>
              <p className="lg__muted">
                {mode === 'sent'
                  ? `Si un compte existe pour ${email.trim()}, un lien vient d’être envoyé. Ouvrez-le sur cet appareil pour choisir un nouveau mot de passe.`
                  : `Un lien vient d’être envoyé à ${email.trim()}. Ouvrez-le sur cet appareil pour activer votre compte.`}
              </p>
              <button type="button" className="lg__btn lg__btn--line" onClick={() => go('login')}>
                Retour à la connexion
              </button>
            </div>
          )}
          {mode === 'reset' && (
            <form className="lg__form" onSubmit={(e) => void onReset(e)} noValidate>
              <h1>Nouveau mot de passe</h1>
              <p className="lg__muted">8 caractères au moins, avec une majuscule, une minuscule et un chiffre.</p>
              {passwordField('lg-reset', 'Nouveau mot de passe', 'new-password', password, setPassword)}
              {errorBox}
              <button type="submit" className="lg__btn" disabled={busy}>
                {busy ? 'Enregistrement…' : 'Enregistrer'}
              </button>
            </form>
          )}
          {mode === 'done' && (
            <div className="lg__form" role="status">
              <h1>Mot de passe enregistré</h1>
              <p className="lg__muted">Vous êtes connecté.</p>
              <button type="button" className="lg__btn" onClick={() => void navigate(afterLogin(next, permissions.size > 0), { replace: true })}>
                Continuer
              </button>
            </div>
          )}
        </div>
      </div>
    </main>
  )
}
