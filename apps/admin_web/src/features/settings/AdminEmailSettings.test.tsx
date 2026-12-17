import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { AdminEmailSettingsTab } from './AdminEmailSettings'
import { parseRecipients } from './adminEmailApi'

const api = vi.hoisted(() => ({ getAdminEmail: vi.fn(), saveAdminEmail: vi.fn(), sendTestEmail: vi.fn() }))
vi.mock('./adminEmailApi', async (orig) => ({ ...(await orig<typeof import('./adminEmailApi')>()), ...api }))

function renderTab() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <AdminEmailSettingsTab />
    </QueryClientProvider>,
  )
}

describe('E-mails à l’administrateur', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getAdminEmail.mockResolvedValue({
      recipients: [],
      sender: null,
      configured: false,
      events: [
        { code: 'order.new', label: 'Nouvelle commande d’un client', group: 'Commandes', enabled: true },
        { code: 'order.status', label: 'Changement d’étape d’une commande', group: 'Commandes', enabled: true },
      ],
      sent_7d: 0,
      pending: 0,
      failed_7d: 0,
      last_sent_at: null,
      last_error: null,
    })
    api.saveAdminEmail.mockResolvedValue(undefined)
  })

  it('adresses : une par ligne ou séparées par des virgules', () => {
    expect(parseRecipients('a@x.bf\nb@x.bf, c@x.bf ; ')).toEqual(['a@x.bf', 'b@x.bf', 'c@x.bf'])
  })

  it('réglages enregistrés : adresses, expéditeur, action décochée', async () => {
    renderTab()
    expect(await screen.findByText(/Envoi pas encore activé/)).toBeTruthy()
    fireEvent.change(screen.getByLabelText(/Destinataires/), { target: { value: 'patron@fasosoft.com' } })
    fireEvent.change(screen.getByLabelText(/Adresse d’expédition/), { target: { value: 'notifications@fasosoft.com' } })
    fireEvent.click(screen.getByLabelText('Changement d’étape d’une commande'))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer les e-mails' }))
    await waitFor(() =>
      expect(api.saveAdminEmail).toHaveBeenCalledWith({
        recipients: 'patron@fasosoft.com',
        sender: 'notifications@fasosoft.com',
        events: { 'order.new': true, 'order.status': false },
      }),
    )
  })
})
