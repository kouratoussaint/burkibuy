import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { detail, ID } from './fixtures'
import { OrdersPage } from './OrdersPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ listOrders: vi.fn(), getOrder: vi.fn(), transitionOrder: vi.fn() }))
vi.mock('./ordersApi', async (orig) => ({ ...(await orig<typeof import('./ordersApi')>()), ...api }))
const v2 = vi.hoisted(() => ({ fetchOverview: vi.fn(), reviewProof: vi.fn() }))
vi.mock('../v2/v2Api', async (orig) => ({ ...(await orig<typeof import('../v2/v2Api')>()), ...v2 }))
const deliveries = vi.hoisted(() => ({ listCouriers: vi.fn(), setDelivery: vi.fn() }))
vi.mock('../deliveries/deliveriesApi', async (orig) => ({
  ...(await orig<typeof import('../deliveries/deliveriesApi')>()),
  ...deliveries,
}))

const ID2 = '70000000-0000-4000-8000-000000000002'
const row = (over: Record<string, unknown>) => ({
  id: ID,
  number: 'MM-000001',
  status: 'received',
  fulfillment: 'delivery',
  total_fcfa: 9000,
  created_at: '2026-12-15T09:30:00Z',
  is_sample_pricing: false,
  customer_name: 'Awa Zongo',
  articles: 2,
  pending_change: false,
  city: 'Ouagadougou',
  thumbs: [],
  paid_fcfa: 0,
  pay_method: 'orange_money',
  proof_pending: true,
  ...over,
})

function renderPage(url = '/commandes') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <OrdersPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Commandes v3 : liste et aperçu', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listOrders.mockResolvedValue({
      items: [
        row({}),
        row({
          id: ID2,
          number: 'MM-000002',
          customer_name: 'Issa Kaboré',
          status: 'delivered',
          proof_pending: false,
          paid_fcfa: 9000,
          pay_method: 'cash',
          fulfillment: 'pickup',
        }),
      ],
      counts: { received: 1, delivered: 1 },
    })
    api.getOrder.mockResolvedValue({
      ...detail,
      status: 'received',
      transitions: [
        { to_status: 'approved', requires_comment: false, blocked_reason: null },
        { to_status: 'cancelled', requires_comment: true, blocked_reason: null },
      ],
    })
    api.transitionOrder.mockResolvedValue(undefined)
    v2.fetchOverview.mockResolvedValue({ proofs: 1 })
    v2.reviewProof.mockResolvedValue({ receipt_number: 'R-0007' })
  })

  it('réservé à orders.read', () => {
    renderPage()
    expect(screen.getByRole('status').textContent).toContain('Consulter les commandes')
  })

  it('onglets à compteurs, paiement et étape lisibles, recherche', async () => {
    permissions.add('orders.read')
    renderPage()
    const list = await screen.findByRole('list', { name: 'Commandes' })
    expect(await within(list).findByText('Awa Zongo')).toBeTruthy()
    expect(within(list).getByText('Capture à vérifier')).toBeTruthy()
    expect(within(list).getByText('Payé')).toBeTruthy()
    expect(within(list).getByText('Livraison · Ouagadougou')).toBeTruthy()
    expect(screen.getByRole('tab', { name: /Toutes\s*2/ })).toBeTruthy()
    fireEvent.click(screen.getByRole('tab', { name: /Captures/ }))
    expect(within(list).queryByText('Issa Kaboré')).toBeNull()
    fireEvent.click(screen.getByRole('tab', { name: /Terminées/ }))
    expect(within(list).getByText('Issa Kaboré')).toBeTruthy()
    expect(within(list).queryByText('Awa Zongo')).toBeNull()
    fireEvent.change(screen.getByLabelText('Rechercher'), { target: { value: 'zongo' } })
    fireEvent.click(screen.getByRole('button', { name: 'Rechercher' }))
    await waitFor(() => expect(api.listOrders).toHaveBeenLastCalledWith(null, 'zongo', 200))
  })

  it('reprend la recherche globale (?q=)', async () => {
    permissions.add('orders.read')
    renderPage('/commandes?q=MM-0001')
    await waitFor(() => expect(api.listOrders).toHaveBeenCalledWith(null, 'MM-0001', 200))
    expect((screen.getByLabelText('Rechercher') as HTMLInputElement).value).toBe('MM-0001')
  })

  it('aperçu : valide la capture et confirme sans quitter la liste', async () => {
    permissions.add('orders.read')
    renderPage()
    const preview = await screen.findByLabelText('Aperçu de MM-000001')
    const p = within(preview)
    expect(p.getByText('Capture reçue')).toBeTruthy()
    fireEvent.click(p.getByRole('button', { name: /Valider 6/ }))
    await waitFor(() => expect(v2.reviewProof).toHaveBeenCalledWith('pf1', true, 6312, undefined))
    expect(await screen.findByText('Paiement enregistré : reçu R-0007.')).toBeTruthy()
    fireEvent.click(p.getByRole('button', { name: 'Confirmer la commande' }))
    await waitFor(() => expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'received', 'approved', null))
    expect(p.getByRole('link', { name: /Ouvrir/ }).getAttribute('href')).toBe(`/commandes/${ID}`)
  })

  it('actions groupées : confirme les commandes reçues sélectionnées', async () => {
    permissions.add('orders.read')
    permissions.add('orders.manage')
    renderPage()
    fireEvent.click(await screen.findByLabelText('Sélectionner MM-000001'))
    const bar = screen.getByRole('region', { name: 'Actions groupées' })
    expect(within(bar).getByText('1 sélectionnée')).toBeTruthy()
    fireEvent.click(within(bar).getByRole('button', { name: /Confirmer/ }))
    await waitFor(() => expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'received', 'approved', null))
    expect(await screen.findByText('1 commande confirmée.')).toBeTruthy()
  })

  it('↓ passe à la commande suivante', async () => {
    permissions.add('orders.read')
    renderPage()
    await screen.findByLabelText('Aperçu de MM-000001')
    fireEvent.keyDown(window, { key: 'ArrowDown' })
    await waitFor(() => expect(api.getOrder).toHaveBeenCalledWith(ID2))
  })
})
