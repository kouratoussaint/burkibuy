import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { templateSchema } from './notificationsApi'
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
const ann = vi.hoisted(() => ({ previewAnnouncement: vi.fn(), sendAnnouncement: vi.fn(), listAnnouncements: vi.fn(), cancelAnnouncement: vi.fn() }))
vi.mock('./announcementsApi', async (orig) => ({ ...(await orig<typeof import('./announcementsApi')>()), ...ann }))

function renderPage(tab = '') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[`/notifications?onglet=${tab}`]}>
        <NotificationsAdminPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Notifications (lot 6.6)', () => {
  it('toutes les catégories de messages sont lues', () => {
    const t = { code: 'shop.suspended', audience: 'client', title_tpl: 'a', body_tpl: 'b', push_body_tpl: 'c', active: true, description: 'd' }
    for (const category of ['orders', 'promotions', 'account', 'system']) expect(templateSchema.parse({ ...t, category }).category).toBe(category)
  })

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
    renderPage('canaux')
    await waitFor(() => expect(api.getChannels).toHaveBeenCalled())
    await new Promise((r) => setTimeout(r))
    fireEvent.click(await screen.findByRole('switch', { name: 'SMS' }))
    await waitFor(() =>
      expect(api.setChannels).toHaveBeenCalledWith({ push: false, whatsapp: false, sms: true, email: false }),
    )
  })

  it('modèle modifié et désactivé', async () => {
    permissions.add('notifications.manage')
    renderPage('messages')
    fireEvent.click(await screen.findByRole('button', { name: 'Modifier Commande prête' }))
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

  it('annonce (lot 3) : modèle, page ouverte, confirmation, envoi', async () => {
    permissions.add('notifications.manage')
    renderPage()
    expect(await screen.findByText(/12 personnes peuvent la recevoir. 0 annonce sur 2/)).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Promo' }))
    expect(screen.getByLabelText('Ouvre')).toHaveProperty('value', 'promo')
    fireEvent.change(screen.getByLabelText('Titre'), { target: { value: 'Nouvelle collection' } })
    fireEvent.change(screen.getByLabelText(/^Message/), { target: { value: 'Les T-shirts sont arrivés !' } })
    // L'aperçu du téléphone suit le texte.
    expect(screen.getByLabelText('Sur le téléphone du client').textContent).toContain('Les T-shirts sont arrivés !')
    fireEvent.click(screen.getByRole('button', { name: 'Envoyer l’annonce' }))
    expect(ann.sendAnnouncement).not.toHaveBeenCalled()
    fireEvent.click(screen.getByRole('button', { name: 'Envoyer' }))
    await waitFor(() =>
      expect(ann.sendAnnouncement).toHaveBeenCalledWith({
        title: 'Nouvelle collection',
        message: 'Les T-shirts sont arrivés !',
        audience: 'all',
        productId: null,
        target: 'promo',
        at: null,
      }),
    )
    expect(await screen.findByText('Annonce envoyée à 12 personnes.')).toBeTruthy()
  })

  it('annonce programmée : date envoyée au serveur, puis annulée depuis les envois', async () => {
    permissions.add('notifications.manage')
    ann.listAnnouncements.mockResolvedValue([
      { id: 'a1', title: 'Bonne année', message: 'Merci.', audience: 'all', product: null, recipients: 0, sent_by: null, sent_at: '2026-12-31T09:00:00Z', target: 'home', scheduled: true, received: 0, read: 0 },
    ])
    ann.cancelAnnouncement.mockResolvedValue(undefined)
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Fêtes' }))
    fireEvent.change(screen.getByLabelText('Quand ?'), { target: { value: 'later' } })
    fireEvent.change(screen.getByLabelText(/Date et heure/), { target: { value: '2027-01-01T08:00' } })
    fireEvent.click(screen.getByRole('button', { name: 'Programmer l’annonce' }))
    fireEvent.click(screen.getByRole('button', { name: 'Programmer' }))
    await waitFor(() => expect(ann.sendAnnouncement).toHaveBeenCalledWith(expect.objectContaining({ at: new Date('2027-01-01T08:00').toISOString() })))
    fireEvent.click(screen.getByRole('tab', { name: 'Envois' }))
    fireEvent.click(await screen.findByRole('button', { name: 'Annuler l’annonce Bonne année' }))
    await waitFor(() => expect(ann.cancelAnnouncement).toHaveBeenCalledWith('a1', expect.anything()))
  })
})
