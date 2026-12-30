import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { LegalAdminPage } from './LegalAdminPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({ useSession: () => ({ permissions }) }))
const api = vi.hoisted(() => ({
  listLegal: vi.fn(),
  getLegal: vi.fn(),
  getLegalVersion: vi.fn(),
  saveLegalDraft: vi.fn(),
  discardLegalDraft: vi.fn(),
  publishLegal: vi.fn(),
}))
vi.mock('./legalApi', async (orig) => ({ ...(await orig<typeof import('./legalApi')>()), ...api }))

const detail = {
  id: 'cgu' as const,
  title: 'Conditions générales',
  body: '## Objet\n\nTexte **publié**.',
  version: '2026-12-16',
  requires_acceptance: true,
  published_at: '2026-12-16T10:00:00Z',
  published_by: null,
  draft: null,
  versions: [
    {
      id: 'v1',
      version: '2026-12-16',
      title: 'Conditions générales',
      minor: false,
      note: 'Version de départ (docs/legal)',
      published_at: '2026-12-16T10:00:00Z',
      published_by: null,
    },
  ],
}
const renderPage = () =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter>
        <LegalAdminPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )

describe('Textes juridiques (P2-D, C12)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listLegal.mockResolvedValue([])
    api.getLegal.mockResolvedValue(detail)
    api.saveLegalDraft.mockResolvedValue('2026-12-17T18:00:00Z')
    api.publishLegal.mockResolvedValue({ version: '2026-12-16', acceptance: false })
  })

  it('réservée à « Paramètres »', () => {
    renderPage()
    expect(screen.getByText(/permission « Paramètres »/)).toBeTruthy()
  })

  it('aperçu en direct, mise en forme, enregistrement du brouillon', async () => {
    permissions.add('settings.manage')
    renderPage()
    const text = (await screen.findByLabelText('Texte')) as HTMLTextAreaElement
    expect(screen.getByText(/Version en ligne : 16\/12\/2026/)).toBeTruthy()
    expect(screen.getByRole('heading', { level: 2, name: 'Objet' })).toBeTruthy()
    expect(screen.getByRole('button', { name: 'Publier…' })).toHaveProperty('disabled', true)
    fireEvent.change(text, { target: { value: 'Ligne' } })
    text.setSelectionRange(0, 5)
    fireEvent.click(screen.getByRole('button', { name: 'Intertitre' }))
    expect(text.value).toBe('## Ligne')
    expect(screen.getByRole('heading', { level: 2, name: 'Ligne' })).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer le brouillon' }))
    await waitFor(() => expect(api.saveLegalDraft).toHaveBeenCalledWith('cgu', 'Conditions générales', '## Ligne'))
  })

  it('publier une correction mineure : brouillon enregistré puis publié sans nouvelle acceptation', async () => {
    permissions.add('settings.manage')
    renderPage()
    const text = await screen.findByLabelText('Texte')
    fireEvent.change(text, { target: { value: 'Texte corrigé.' } })
    fireEvent.click(screen.getByRole('button', { name: 'Publier…' }))
    expect(screen.getByText(/devra accepter ce texte/)).toBeTruthy()
    fireEvent.click(screen.getByLabelText(/Correction mineure/))
    fireEvent.change(screen.getByLabelText(/Note pour l’historique/), { target: { value: 'Coquille' } })
    fireEvent.click(screen.getByRole('button', { name: 'Publier' }))
    await waitFor(() => expect(api.publishLegal).toHaveBeenCalledWith('cgu', true, 'Coquille'))
    expect(api.saveLegalDraft).toHaveBeenCalledWith('cgu', 'Conditions générales', 'Texte corrigé.')
  })

  it('historique : voir une version passée', async () => {
    permissions.add('settings.manage')
    api.getLegalVersion.mockResolvedValue({ title: 'Ancien titre', body: 'Ancien **texte**.', version: '2026-12-16' })
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Versions précédentes' }))
    fireEvent.click(await screen.findByRole('button', { name: 'Voir' }))
    expect(await screen.findByRole('heading', { level: 1, name: 'Ancien titre' })).toBeTruthy()
    expect(api.getLegalVersion).toHaveBeenCalledWith('v1')
  })
})
