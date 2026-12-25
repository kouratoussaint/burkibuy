import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import type { ReactNode } from 'react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { PeekLinks } from './Peek'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ fetchCustomerPeek: vi.fn(), fetchOrderPeek: vi.fn() }))
vi.mock('./peekApi', async (orig) => ({ ...(await orig<typeof import('./peekApi')>()), ...api }))

function wrap(node: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>{node}</MemoryRouter>
    </QueryClientProvider>,
  )
}

const customer = {
  id: 'c1',
  name: 'Zongo Awa',
  since: '2026-12-01T10:00:00Z',
  city: 'Bobo-Dioulasso',
  whatsapp: '+22670000001',
  stats: { orders_count: 3, ordered_fcfa: 27000 },
  reviews_count: 2,
}
const order = {
  id: 'o1',
  number: 'BB-000001',
  status: 'delivered',
  fulfillment: 'delivery',
  created_at: '2026-12-15T09:00:00Z',
  total_fcfa: 9000,
  city: 'Bobo-Dioulasso',
  paid_fcfa: 4000,
  pay_method: 'cash',
  articles: 2,
  thumbs: [],
  customer_id: 'c1',
}

describe('Aperçus client et commande (D106, lot R1)', () => {
  beforeEach(() => {
    permissions.clear()
    api.fetchCustomerPeek.mockReset().mockResolvedValue(customer)
    api.fetchOrderPeek.mockReset().mockResolvedValue(order)
  })

  it('client : chiffres, WhatsApp et fiche ; un second clic ferme', async () => {
    permissions.add('customers.read')
    wrap(<PeekLinks customerName="Zongo Awa" customerId="c1" orderId="o1" orderNumber="BB-000001" />)
    const link = screen.getByRole('button', { name: /Zongo Awa/ })
    fireEvent.click(link)
    expect(await screen.findByText(/27\s000 FCFA/)).toBeTruthy()
    expect(api.fetchCustomerPeek).toHaveBeenCalledWith('c1', 'o1')
    expect(screen.getByRole('link', { name: /WhatsApp/ }).getAttribute('href')).toBe('https://wa.me/22670000001')
    expect(screen.getByRole('link', { name: /Fiche client/ }).getAttribute('href')).toBe('/clients?client=c1')
    fireEvent.click(link)
    await waitFor(() => expect(screen.queryByText(/27\s000 FCFA/)).toBeNull())
  })

  it('commande : étape, reste à payer, ouverture ; Échap ferme', async () => {
    permissions.add('orders.read')
    wrap(<PeekLinks customerName="Zongo Awa" orderId="o1" orderNumber="BB-000001" />)
    fireEvent.click(screen.getByRole('button', { name: /BB-000001/ }))
    expect(await screen.findByText(/reste 5\s000 FCFA/)).toBeTruthy()
    expect(screen.getByRole('link', { name: /Ouvrir la commande/ }).getAttribute('href')).toBe('/commandes/o1')
    fireEvent.keyDown(document, { key: 'Escape' })
    await waitFor(() => expect(screen.queryByText(/reste 5\s000 FCFA/)).toBeNull())
  })

  it('sans permission « Clients » : pas de lien vers la fiche', async () => {
    wrap(<PeekLinks customerName="Zongo Awa" orderId="o1" orderNumber="BB-000001" />)
    fireEvent.click(screen.getByRole('button', { name: /Zongo Awa/ }))
    expect(await screen.findByText(/27\s000 FCFA/)).toBeTruthy()
    expect(api.fetchCustomerPeek).toHaveBeenCalledWith(undefined, 'o1')
    expect(screen.queryByRole('link', { name: /Fiche client/ })).toBeNull()
  })
})
