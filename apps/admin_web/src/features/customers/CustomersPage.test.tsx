import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { CustomersPage } from './CustomersPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ listCustomers: vi.fn(), getCustomer: vi.fn(), setCustomerStatus: vi.fn() }))
vi.mock('./customersApi', async (orig) => ({ ...(await orig<typeof import('./customersApi')>()), ...api }))

const stats = {
  orders_count: 2,
  cancelled_count: 1,
  ordered_fcfa: 10000,
  paid_fcfa: 4000,
  balance_fcfa: 6000,
  last_order_at: '2026-12-14T09:00:00Z',
}
const row = {
  id: 'c1',
  name: 'Awa Zongo',
  email: 'awa@test.bf',
  whatsapp: '+22670000001',
  status: 'active',
  created_at: '2026-12-01T09:00:00Z',
  ...stats,
}
const detail = (over: Record<string, unknown> = {}) => ({
  ...row,
  profile_completed: true,
  is_staff: false,
  reviews_count: 1,
  can_manage: true,
  stats,
  addresses: [{ id: 'a1', label: 'Maison', city: 'Ouagadougou', district: 'Gounghin', is_default: true }],
  orders: [
    {
      id: 'o1',
      number: 'BB-000001',
      status: 'approved',
      total_fcfa: 10000,
      paid_fcfa: 4000,
      articles: 2,
      created_at: '2026-12-13T09:00:00Z',
    },
  ],
  ...over,
})

function renderPage(url = '/clients') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <CustomersPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Clients (lot 8.4)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listCustomers.mockResolvedValue({ total: 1, items: [row] })
    api.getCustomer.mockResolvedValue(detail())
    api.setCustomerStatus.mockResolvedValue(undefined)
  })

  it('sans permission : page fermée, aucun appel', () => {
    renderPage()
    expect(screen.getByText('Cette page demande la permission « Clients ».')).toBeTruthy()
    expect(api.listCustomers).not.toHaveBeenCalled()
  })

  it('liste : indicateurs, recherche et tri', async () => {
    permissions.add('customers.read')
    renderPage()
    await screen.findByText('Awa Zongo')
    expect(screen.getByText('1 client')).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Rechercher un client'), { target: { value: 'BB-000001' } })
    await waitFor(() => expect(api.listCustomers).toHaveBeenLastCalledWith('BB-000001', 'recent', 0, 'all'))
    fireEvent.change(screen.getByLabelText('Trier'), { target: { value: 'amount' } })
    await waitFor(() => expect(api.listCustomers).toHaveBeenLastCalledWith('BB-000001', 'amount', 0, 'all'))
    fireEvent.click(screen.getByRole('button', { name: 'Reste à payer' }))
    await waitFor(() => expect(api.listCustomers).toHaveBeenLastCalledWith('BB-000001', 'amount', 0, 'owing'))
    fireEvent.click(screen.getByRole('button', { name: 'Voir Awa Zongo' }))
    expect(await screen.findByRole('dialog', { name: 'Fiche client' })).toBeTruthy()
  })

  it('fiche : chiffres, adresses, commandes ; lecture seule sans customers.manage', async () => {
    permissions.add('customers.read')
    api.getCustomer.mockResolvedValue(detail({ can_manage: false }))
    renderPage('/clients?client=c1')
    await screen.findByLabelText('Fiche de Awa Zongo')
    expect(screen.getByText(/dont 1 annulée/)).toBeTruthy()
    expect(screen.getByText(/Gounghin/)).toBeTruthy()
    expect(screen.getByTestId('peek-order-o1').textContent).toBe('BB-000001')
    expect(screen.queryByRole('button', { name: 'Suspendre le compte' })).toBeNull()
  })

  it('suspension avec confirmation', async () => {
    permissions.add('customers.read')
    permissions.add('customers.manage')
    renderPage('/clients?client=c1')
    fireEvent.click(await screen.findByRole('button', { name: 'Suspendre le compte' }))
    expect(screen.getByText(/ne pourra plus commander/)).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Confirmer la suspension' }))
    await waitFor(() => expect(api.setCustomerStatus).toHaveBeenCalledWith('c1', true))
  })
})
