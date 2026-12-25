import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes, useLocation } from 'react-router'
import { vi } from 'vitest'
import { LoginPage } from './LoginPage'

const auth = vi.hoisted(() => ({
  signInWithPassword: vi.fn(),
  resetPasswordForEmail: vi.fn(),
  updateUser: vi.fn(),
  signUp: vi.fn(),
}))
vi.mock('../../lib/supabase', () => ({
  supabase: {
    auth,
    from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: { value: '2026-12-25.3' } }) }) }) }),
  },
}))
const session = vi.hoisted(() => ({ value: null as null | { user: { id: string; is_anonymous?: boolean } }, permissions: [] as string[] }))
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ session: session.value, permissions: new Set(session.permissions), permissionsLoading: false }),
}))

function Where() {
  const l = useLocation()
  return <p>ici {l.pathname + l.search}</p>
}
const renderAt = (url = '/connexion') =>
  render(
    <MemoryRouter initialEntries={[url]}>
      <Routes>
        <Route path="/connexion" element={<LoginPage />} />
        <Route path="*" element={<Where />} />
      </Routes>
    </MemoryRouter>,
  )

describe('Connexion v3', () => {
  beforeEach(() => {
    session.value = null
    session.permissions = []
    localStorage.clear()
    vi.clearAllMocks()
  })

  it('refuse un formulaire vide', () => {
    renderAt()
    fireEvent.click(screen.getByRole('button', { name: 'Se connecter' }))
    expect(screen.getByRole('alert')).toHaveTextContent('Saisissez votre adresse e-mail et votre mot de passe.')
  })

  it('affiche ou masque le mot de passe', () => {
    renderAt()
    const field = screen.getByLabelText(/^Mot de passe/, { selector: 'input' })
    expect(field).toHaveAttribute('type', 'password')
    fireEvent.click(screen.getByRole('button', { name: 'Afficher le mot de passe' }))
    expect(field).toHaveAttribute('type', 'text')
  })

  it('envoie le lien « Mot de passe oublié » vers la page de connexion', async () => {
    auth.resetPasswordForEmail.mockResolvedValue({ error: null })
    renderAt()
    fireEvent.click(screen.getByRole('button', { name: 'Mot de passe oublié ?' }))
    fireEvent.change(screen.getByLabelText('Adresse e-mail'), { target: { value: ' moussa@burkibuy.bf ' } })
    fireEvent.click(screen.getByRole('button', { name: 'Envoyer le lien' }))
    await waitFor(() => expect(screen.getByText('Vérifiez vos e-mails')).toBeInTheDocument())
    expect(auth.resetPasswordForEmail).toHaveBeenCalledWith('moussa@burkibuy.bf', {
      redirectTo: expect.stringMatching(/\/connexion\?nouveau-mot-de-passe=1$/),
    })
  })

  it('au retour du lien, enregistre le nouveau mot de passe', async () => {
    session.value = { user: { id: 'u1' } }
    auth.updateUser.mockResolvedValue({ error: null })
    renderAt('/connexion?nouveau-mot-de-passe=1')
    const field = screen.getByLabelText(/^Nouveau mot de passe/, { selector: 'input' })
    fireEvent.change(field, { target: { value: 'court' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    expect(screen.getByRole('alert')).toHaveTextContent('8 caractères au moins')
    fireEvent.change(field, { target: { value: 'Nouveau-mot-2026' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(screen.getByText('Mot de passe enregistré')).toBeInTheDocument())
    expect(auth.updateUser).toHaveBeenCalledWith({ password: 'Nouveau-mot-2026', data: { mm_linking: null } })
  })

  it('crée un compte : règles du mot de passe et conditions, puis e-mail de confirmation', async () => {
    auth.signUp.mockResolvedValue({ data: { session: null }, error: null })
    renderAt('/connexion?creer=1')
    const go = () => fireEvent.click(screen.getByRole('button', { name: 'Créer mon compte' }))
    const type = (label: string | RegExp, value: string) => fireEvent.change(screen.getByLabelText(label, { selector: 'input' }), { target: { value } })
    type('Adresse e-mail', 'awa@exemple.bf')
    type('Mot de passe', 'faible')
    go()
    expect(screen.getByRole('alert')).toHaveTextContent('une majuscule')
    type('Mot de passe', 'Ouaga-2026')
    type('Confirmer le mot de passe', 'Ouaga-2027')
    go()
    expect(screen.getByRole('alert')).toHaveTextContent('pas identiques')
    type('Confirmer le mot de passe', 'Ouaga-2026')
    go()
    expect(screen.getByRole('alert')).toHaveTextContent('Acceptez les conditions')
    fireEvent.click(screen.getByRole('checkbox'))
    go()
    await waitFor(() => expect(screen.getByText('Vérifiez vos e-mails')).toBeInTheDocument())
    expect(auth.signUp).toHaveBeenCalledWith({
      email: 'awa@exemple.bf',
      password: 'Ouaga-2026',
      options: { emailRedirectTo: expect.stringMatching(/\/connexion$/), data: { terms_version: '2026-12-25.3' } },
    })
  })

  it('un invité garde sa session : l’adresse y est reliée, sans mot de passe pour l’instant', async () => {
    session.value = { user: { id: 'g1', is_anonymous: true } }
    auth.updateUser.mockResolvedValue({ data: { user: {} }, error: null })
    renderAt('/connexion?creer=1')
    expect(screen.queryByLabelText('Mot de passe', { selector: 'input' })).toBeNull()
    fireEvent.change(screen.getByLabelText('Adresse e-mail'), { target: { value: 'awa@exemple.bf' } })
    fireEvent.click(screen.getByRole('checkbox'))
    fireEvent.click(screen.getByRole('button', { name: 'Créer mon compte' }))
    await waitFor(() => expect(screen.getByText('Vérifiez vos e-mails')).toBeInTheDocument())
    expect(auth.signUp).not.toHaveBeenCalled()
    expect(auth.updateUser).toHaveBeenCalledWith(
      { email: 'awa@exemple.bf', data: { terms_version: '2026-12-25.3', mm_linking: true } },
      { emailRedirectTo: expect.stringContaining('nouveau-mot-de-passe=1') },
    )
  })

  it('après la connexion : la page demandée, sinon l’espace du profil, jamais une adresse extérieure', () => {
    session.value = { user: { id: 'u1' } }
    const at = (url: string) => {
      const { unmount } = renderAt(url)
      const text = screen.getByText(/^ici/).textContent
      unmount()
      return text
    }
    expect(at('/connexion?suite=/panier')).toBe('ici /panier')
    expect(at('/connexion?suite=//pirate.bf')).toBe('ici /')
    expect(at('/connexion?suite=https://pirate.bf')).toBe('ici /')
    session.permissions = ['orders.read']
    expect(at('/connexion')).toBe('ici /console')
    localStorage.setItem('bb.espace', 'site')
    expect(at('/connexion')).toBe('ici /')
  })
})
