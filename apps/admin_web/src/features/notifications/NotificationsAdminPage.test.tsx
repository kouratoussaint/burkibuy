import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { NotificationsAdminPage } from './NotificationsAdminPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  listTemplates: vi.fn(),
  updateTemplate: vi.fn(),
  getChannels: vi.fn(),
  setChannels: vi.fn(),
}))
vi.mock('./notificationsApi', async (orig) => ({ ...(await orig<typeof import('./notificationsApi')>()), ...api }))
const ann = vi.hoisted(() => ({ previewAnnouncement: vi.fn(), sendAnnouncement: vi.fn(), listAnnouncements: vi.fn() }))
vi.mock('./announcementsApi', async (orig) => ({ ...(await orig<typeof import('./announcementsApi')>()), ...ann }))

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <NotificationsAdminPage />
    </QueryClientProvider>,
  )
}

describe('Notifications (lot 6.6)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getChannels.mockResolvedValue({ push: false, whatsapp: false, sms: false, email: false })
    ann.previewAnnouncement.mockResolvedValue({ recipients: 12, weekly_max: 2, sent_this_week: 0 })
    ann.sendAnnouncement.mockResolvedValue({ recipients: 12 })
    ann.listAnnouncements.mockResolvedValue([])
    api.setChannels.mockResolvedValue(undefined)
    api.updateTemplate.mockResolvedValue(undefined)
    api.listTemplates.mockResolvedValue([
      {
        code: 'order.ready',
        category: 'orders',
        audience: 'client',
        title_tpl: 'Commande prête',
        body_tpl: 'La commande {{numero}} est prête.',
        push_body_tpl: 'Votre commande est prête.',
        active: true,
        description: 'Client : fabrication terminée',
      },
    ])
  })

  it('réservé à notifications.manage', () => {
    renderPage()
    expect(screen.getByRole('status').textContent).toContain('Gérer les modèles et canaux')
    expect(api.listTemplates).not.toHaveBeenCalled()
  })

  it('canal activé', async () => {
    permissions.add('notifications.manage')
    renderPage()
    const sms = await screen.findByRole('checkbox', { name: /SMS/ })
    await waitFor(() => expect((sms as HTMLInputElement).disabled).toBe(false))
    fireEvent.click(sms)
    await waitFor(() =>
      expect(api.setChannels).toHaveBeenCalledWith({ push: false, whatsapp: false, sms: true, email: false }),
    )
  })

  it('modèle modifié et désactivé', async () => {
    permissions.add('notifications.manage')
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Modifier' }))
    fireEvent.change(screen.getByLabelText('Message'), { target: { value: 'Prête : {{numero}}' } })
    fireEvent.click(screen.getByLabelText('Modèle actif'))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(api.updateTemplate).toHaveBeenCalledWith('order.ready', {
        title_tpl: 'Commande prête',
        body_tpl: 'Prête : {{numero}}',
        push_body_tpl: 'Votre commande est prête.',
        active: false,
      }),
    )
    expect(await screen.findByText('Modèle enregistré.')).toBeTruthy()
  })

  it('annonce aux clients (C5) : destinataires, envoi', async () => {
    permissions.add('notifications.manage')
    renderPage()
    expect(await screen.findByText(/12 destinataires · 0 annonce sur 2/)).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Titre'), { target: { value: 'Nouvelle collection' } })
    fireEvent.change(screen.getByLabelText(/Message \(/), { target: { value: 'Les T-shirts sont arrivés !' } })
    fireEvent.click(screen.getByRole('button', { name: 'Envoyer l’annonce' }))
    await waitFor(() =>
      expect(ann.sendAnnouncement).toHaveBeenCalledWith(
        'Nouvelle collection',
        'Les T-shirts sont arrivés !',
        'all',
        null,
      ),
    )
    expect(await screen.findByText('Annonce envoyée à 12 clients.')).toBeTruthy()
  })
})
