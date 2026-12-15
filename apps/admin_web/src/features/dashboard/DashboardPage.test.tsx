import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { reportToCsv, type Dashboard } from './dashboardApi'
import { DashboardPage } from './DashboardPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ getDashboard: vi.fn(), getOrdersReport: vi.fn() }))
vi.mock('./dashboardApi', async (orig) => ({ ...(await orig<typeof import('./dashboardApi')>()), ...api }))

const days = ['09', '10', '11', '12', '13', '14', '15'].map((d) => ({
  day: `2026-12-${d}`,
  orders: d === '15' ? 2 : d === '14' ? 1 : 0,
}))

const full: Dashboard = {
  from: '2026-12-09',
  to: '2026-12-15',
  can_finance: true,
  can_stock: true,
  orders: { placed: 3, cancelled: 1, handed_over: 0, by_status: { received: 1, approved: 1, cancelled: 1 } },
  to_handle: { to_confirm: 1, to_prepare: 1, ready_for_pickup: 0, out_for_delivery: 0, delivery_failed: 0 },
  finance: {
    ordered_fcfa: 18000,
    cashed_fcfa: 4000,
    average_basket_fcfa: 9000,
    outstanding_fcfa: 14000,
    handed_over_unpaid_fcfa: 0,
  },
  days: days.map((d) => ({ ...d, ordered_fcfa: d.orders * 5000, cashed_fcfa: 0 })),
  top_products: [{ product_id: 'p1', name: 'T-shirt', quantity: 3, amount_fcfa: 15000 }],
  customers: { new: 2, buyers: 2 },
  stock_alerts: {
    count: 1,
    items: [{ product_name: 'Casquette', sku: 'CA-U', size: 'U', color_name: null, available: 0, threshold: 10 }],
  },
}

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>
        <DashboardPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Tableau de bord (lot 8.5)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getDashboard.mockResolvedValue(full)
  })

  it('sans permission : page fermée, aucun appel', () => {
    permissions.add('catalog.manage')
    renderPage()
    expect(screen.getByText(/Cette page demande la permission/)).toBeTruthy()
    expect(api.getDashboard).not.toHaveBeenCalled()
  })

  it('responsable : indicateurs, montants, à traiter, stock, définitions', async () => {
    permissions.add('stats.read')
    renderPage()
    await screen.findByText('Sur la période')
    expect(screen.getByText('du 09/12 au 15/12')).toBeTruthy()
    expect(screen.getByText('Montant commandé', { selector: 'dt' })).toBeTruthy()
    expect(screen.getByText('Reste à encaisser', { selector: 'dt' })).toBeTruthy()
    expect(screen.getByRole('link', { name: /À confirmer/ }).getAttribute('href')).toBe('/commandes?statut=received')
    expect(screen.getByText('Maximum : 2 le 15/12')).toBeTruthy()
    expect(screen.getByText('rupture')).toBeTruthy()
    expect(screen.getByText(/quelle que soit la date de la commande/)).toBeTruthy()
  })

  it('sans stats.finance ni stock.read : ni montants ni stock', async () => {
    permissions.add('orders.read')
    api.getDashboard.mockResolvedValue({
      ...full,
      can_finance: false,
      can_stock: false,
      finance: null,
      stock_alerts: null,
      days,
      top_products: [{ product_id: 'p1', name: 'T-shirt', quantity: 3 }],
    })
    renderPage()
    await screen.findByText('Sur la période')
    expect(screen.queryByText('Montant commandé', { selector: 'dt' })).toBeNull()
    expect(screen.queryByText(/FCFA/)).toBeNull()
    expect(screen.queryByText(/Stock en alerte/, { selector: 'h2' })).toBeNull()
  })

  it('changement de période', async () => {
    permissions.add('stats.read')
    renderPage()
    await screen.findByText('Sur la période')
    fireEvent.click(screen.getByRole('button', { name: 'Aujourd’hui' }))
    await waitFor(() => {
      const [from, to] = api.getDashboard.mock.lastCall!
      expect(from).toBe(to)
    })
    fireEvent.click(screen.getByRole('button', { name: 'Dates choisies' }))
    fireEvent.change(screen.getByLabelText('Du'), { target: { value: '2026-12-01' } })
    await waitFor(() => expect(api.getDashboard.mock.lastCall![0]).toBe('2026-12-01'))
  })

  it('export CSV : commandé, encaissé, reste à payer et totaux', () => {
    const csv = reportToCsv(
      [
        {
          number: 'MM-000001',
          day: '2026-12-15',
          customer: 'Awa; Zongo',
          status: 'closed',
          fulfillment: 'delivery',
          total_fcfa: 11000,
          ordered_fcfa: 11000,
          paid_fcfa: 11000,
          balance_fcfa: 0,
        },
        {
          number: 'MM-000002',
          day: '2026-12-15',
          customer: '+22670000002',
          status: 'cancelled',
          fulfillment: 'pickup',
          total_fcfa: 5000,
          ordered_fcfa: 0,
          paid_fcfa: 0,
          balance_fcfa: 0,
        },
      ],
      (s) => (s === 'closed' ? 'Clôturée' : 'Annulée'),
    )
    const lines = csv.replace('\uFEFF', '').trim().split('\r\n')
    expect(csv.startsWith('\uFEFF')).toBe(true)
    expect(lines[0]).toBe(
      'Commande;Date;Client;Statut;Mode;Total (FCFA);Commandé (FCFA);Encaissé (FCFA);Reste à payer (FCFA)',
    )
    expect(lines[1]).toBe('MM-000001;15/12/2026;"Awa; Zongo";Clôturée;Livraison;11000;11000;11000;0')
    expect(lines[3]).toBe('Total;;;;;;11000;11000;0')
  })

  it('bouton d’export réservé aux indicateurs financiers', async () => {
    permissions.add('orders.read')
    api.getDashboard.mockResolvedValue({ ...full, can_finance: false, finance: null })
    renderPage()
    await screen.findByText('Sur la période')
    expect(screen.queryByRole('button', { name: 'Exporter les commandes (CSV)' })).toBeNull()
  })
})
