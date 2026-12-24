import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { vi } from 'vitest'
import { LoginPage } from './LoginPage'

const auth = vi.hoisted(() => ({
  signInWithPassword: vi.fn(),
  resetPasswordForEmail: vi.fn(),
  updateUser: vi.fn(),
}))
vi.mock('../../lib/supabase', () => ({ supabase: { auth } }))
const session = vi.hoisted(() => ({ value: null as null | { user: { id: string } } }))
vi.mock('../../app/session-context', () => ({ useSession: () => ({ session: session.value }) }))

const renderAt = (url = '/connexion') =>
  render(
    <MemoryRouter initialEntries={[url]}>
      <LoginPage />
    </MemoryRouter>,
  )

describe('Connexion v3', () => {
  beforeEach(() => {
    session.value = null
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
    expect(screen.getByRole('alert')).toHaveTextContent('au moins 8 caractères')
    fireEvent.change(field, { target: { value: 'Nouveau-mot-2026' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(screen.getByText('Mot de passe changé')).toBeInTheDocument())
    expect(auth.updateUser).toHaveBeenCalledWith({ password: 'Nouveau-mot-2026' })
  })
})
