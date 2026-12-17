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
const v2 = vi.hoisted(() => ({ fetchOverview: vi.fn(), fetchConsoleHeader: vi.fn() }))
vi.mock('../v2/v2Api', async (orig) => ({ ...(await orig<typeof import('../v2/v2Api')>()), ...v2 }))
const unpaid = vi.hoisted(() => ({ getUnpaidOrders: vi.fn() }))
vi.mock('./unpaidApi', () => unpaid)
const pay = vi.hoisted(() => ({ getJournal: vi.fn() }))
vi.mock('../payments/paymentsApi', async (orig) => ({
  ...(await orig<typeof import('../payments/paymentsApi')>()),
  ...pay,
}))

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
    items: [{ product_name: 'Casquette', sku: null, size: null, color_name: null, available: 0, threshold: 10 }],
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

describe('Tableau de bord v3', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getDashboard.mockResolvedValue(full)
    v2.fetchOverview.mockResolvedValue({ to_confirm: 3, proofs: 2, low_stock: 1 })
    v2.fetchConsoleHeader.mockResolvedValue({ name: 'Koura Moussa', roles: ['Administrateur'], returns_open: null })
    unpaid.getUnpaidOrders.mockResolvedValue({
      count: 2,
      total_fcfa: 9000,
      handed_over_count: 1,
      handed_over_fcfa: 6000,
      items: [
        {
          id: 'o1',
          number: 'MM-000098',
          customer: 'Zongo Awa',
          status: 'collected',
          created_at: '2026-12-02T10:00:00Z',
          fulfillment: 'pickup',
          total_fcfa: 10000,
          paid_fcfa: 4000,
          balance_fcfa: 6000,
          handed_over: true,
        },
        {
          id: 'o2',
          number: 'MM-000131',
          customer: 'Kaboré Issa',
          status: 'received',
          created_at: '2026-12-15T10:00:00Z',
          fulfillment: 'delivery',
          total_fcfa: 3000,
          paid_fcfa: 0,
          balance_fcfa: 3000,
          handed_over: false,
        },
      ],
    })
    pay.getJournal.mockResolvedValue({
      items: [],
      total_fcfa: 4000,
      by_method: { orange_money: 3000, cash: 1000 },
      can_void: false,
    })
  })

  it('commandes pas encore encaissées : liste, filtre « Déjà remises », lien vers la commande', async () => {
    permissions.add('stats.read')
    permissions.add('payments.record')
    renderPage()
    expect(await screen.findByText('Pas encore encaissées (2)')).toBeTruthy()
    expect(screen.getByRole('link', { name: 'MM-000098' }).getAttribute('href')).toBe('/commandes/o1')
    expect(screen.getByText('Kaboré Issa')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Déjà remises/ }))
    expect(screen.queryByText('Kaboré Issa')).toBeNull()
  })

  it('sans permission d’encaissement ni financière : pas de liste à encaisser', async () => {
    permissions.add('orders.read')
    renderPage()
    await screen.findByText(/Sur la période/)
    expect(screen.queryByText(/Pas encore encaissées/)).toBeNull()
    expect(unpaid.getUnpaidOrders).not.toHaveBeenCalled()
  })

  it('sans permission : page fermée, aucun appel', () => {
    permissions.add('catalog.manage')
    renderPage()
    expect(screen.getByText(/Cette page demande la permission/)).toBeTruthy()
    expect(api.getDashboard).not.toHaveBeenCalled()
  })

  it('responsable : à faire, indicateurs, encaissé par moyen, stock, définitions', async () => {
    permissions.add('stats.read')
    permissions.add('payments.record')
    renderPage()
    expect(await screen.findByText('Bonjour Koura Moussa, voici le travail du jour')).toBeTruthy()
    await screen.findByText('Sur la période : du 09/12 au 15/12')
    expect(screen.getByRole('link', { name: /Commandes à confirmer/ }).getAttribute('href')).toBe(
      '/commandes?onglet=received',
    )
    expect(screen.getByRole('link', { name: /Captures à vérifier/ }).getAttribute('href')).toBe('/paiements')
    expect(screen.queryByText('Retours à traiter')).toBeNull()
    expect(screen.getByText('Montant commandé', { selector: '.v3-stat__label' })).toBeTruthy()
    expect(screen.getByText('22 % du commandé')).toBeTruthy()
    expect(await screen.findByText('Orange Money')).toBeTruthy()
    expect(screen.getByText('Espèces')).toBeTruthy()
    expect(screen.getByText('Maximum : 2 commandes le 15/12')).toBeTruthy()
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
    await screen.findByText(/^Sur la période/)
    expect(screen.queryByText('Montant commandé', { selector: '.v3-stat__label' })).toBeNull()
    expect(screen.queryByText('Encaissé par moyen')).toBeNull()
    expect(screen.queryByText(/ F$/)).toBeNull()
    expect(screen.queryByText(/Stock en alerte/, { selector: 'h2' })).toBeNull()
    expect(screen.getByText('Clients acheteurs', { selector: '.v3-stat__label' })).toBeTruthy()
  })

  it('changement de période', async () => {
    permissions.add('stats.read')
    renderPage()
    await screen.findByText(/^Sur la période/)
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
    await screen.findByText(/^Sur la période/)
    expect(screen.queryByRole('button', { name: /Exporter le rapport/ })).toBeNull()
  })
})
