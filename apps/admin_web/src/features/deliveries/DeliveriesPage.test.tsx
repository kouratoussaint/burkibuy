import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { DeliveriesPage } from './DeliveriesPage'
import { dayLabel } from './deliveriesApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  listDeliveries: vi.fn(),
  listCouriers: vi.fn(),
  setDelivery: vi.fn(),
  moveDelivery: vi.fn(),
}))
vi.mock('./deliveriesApi', async (orig) => ({ ...(await orig<typeof import('./deliveriesApi')>()), ...api }))

const row = {
  id: 'o1',
  number: 'MM-000001',
  status: 'out_for_delivery',
  contact_phone: '+22670000001',
  total_fcfa: 6000,
  articles: 1,
  address: { city: 'Ouagadougou', district: 'Gounghin' },
  delivery_date: '2026-12-16',
  courier_id: 'd1',
  courier_name: 'Ali Ouédraogo',
  customer_name: 'Awa Zongo',
  transitions: [
    { to_status: 'delivered', requires_comment: false },
    { to_status: 'delivery_failed', requires_comment: true },
    { to_status: 'cancelled', requires_comment: true },
  ],
}

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <DeliveriesPage />
    </QueryClientProvider>,
  )
}

describe('Livraisons (lot 8.2)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listDeliveries.mockResolvedValue([row])
    api.listCouriers.mockResolvedValue([
      { id: 'd1', name: 'Ali Ouédraogo' },
      { id: 'd2', name: 'Moussa' },
    ])
    api.setDelivery.mockResolvedValue(undefined)
    api.moveDelivery.mockResolvedValue(undefined)
  })

  it('date affichée', () => expect(dayLabel('2026-12-16')).toBe('16/12/2026'))

  it('livreur : échec avec motif obligatoire, pas d’annulation proposée', async () => {
    permissions.add('deliveries.manage')
    renderPage()
    expect(await screen.findByText(/Awa Zongo/)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Toutes' })).toBeNull()
    expect(screen.queryByText(/Annul/)).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Échec de livraison' }))
    const validate = screen.getByRole('button', { name: /Valider/ })
    expect(validate).toBeDisabled()
    fireEvent.change(screen.getByLabelText('Motif'), { target: { value: 'Client absent' } })
    fireEvent.click(validate)
    await waitFor(() => expect(api.moveDelivery).toHaveBeenCalledWith(row, 'delivery_failed', 'Client absent'))
  })

  it('responsable : toutes les livraisons, changement de livreur', async () => {
    permissions.add('orders.manage')
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Toutes' }))
    await waitFor(() => expect(api.listDeliveries).toHaveBeenCalledWith(true))
    await screen.findByRole('option', { name: 'Moussa' })
    fireEvent.change(screen.getByLabelText('Livreur'), { target: { value: 'd2' } })
    await waitFor(() => expect(api.setDelivery).toHaveBeenCalledWith('o1', 'd2', '2026-12-16'))
  })
})
