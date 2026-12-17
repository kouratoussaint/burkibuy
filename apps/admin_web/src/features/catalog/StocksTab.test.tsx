import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { StocksTab } from './StocksTab'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({ useSession: () => ({ permissions }) }))
const stock = vi.hoisted(() => ({ stockOverview: vi.fn(), stockApplyMany: vi.fn(), stockReceive: vi.fn() }))
vi.mock('./stockApi', async (orig) => ({ ...(await orig<typeof import('./stockApi')>()), ...stock }))
const purchases = vi.hoisted(() => ({ listSuppliers: vi.fn(), receiveStock: vi.fn(), getProductCosts: vi.fn() }))
vi.mock('../purchases/purchasesApi', async (orig) => ({
  ...(await orig<typeof import('../purchases/purchasesApi')>()),
  ...purchases,
}))

const row = (i: number, name: string, on: number, reserved: number, alert: string, colors = 3, sizes = 5) => ({
  product_id: `20000000-0000-4000-8000-00000000000${i}`,
  product_name: name,
  status: 'published',
  thumb_path: null,
  colors,
  sizes,
  on_hand: on,
  reserved,
  available: on - reserved,
  reorder_threshold: 5,
  alert,
})

const renderTab = () =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter>
        <StocksTab />
      </MemoryRouter>
    </QueryClientProvider>,
  )

describe('Stock global par article (SG-W-Stock, D73)', () => {
  beforeEach(() => {
    permissions.clear()
    permissions.add('stock.read')
    vi.clearAllMocks()
    stock.stockOverview.mockResolvedValue([
      row(1, 'T-shirt Ouaga Vibes', 9, 2, 'reorder'),
      row(2, 'T-shirt Burkina Fière', 42, 3, 'ok'),
      row(3, 'Tote bag MON MOOD.', 0, 0, 'out', 2, 0),
    ])
    stock.stockApplyMany.mockResolvedValue(1)
    stock.stockReceive.mockResolvedValue(undefined)
    purchases.listSuppliers.mockResolvedValue({
      can_manage: true,
      can_finance: false,
      items: [
        {
          id: 's1',
          name: 'Atelier Wend Panga',
          phone: null,
          city: 'Ouagadougou',
          note: null,
          active: true,
          receipts: 0,
          last_at: null,
          total_fcfa: null,
        },
      ],
    })
    purchases.receiveStock.mockResolvedValue(undefined)
  })

  it('une ligne par article : couleurs et tailles, stock, réservé, disponible, état', async () => {
    renderTab()
    expect(await screen.findByText('T-shirt Ouaga Vibes')).toBeTruthy()
    expect(screen.getAllByText('3 couleurs · 5 tailles')).toHaveLength(2)
    expect(screen.getByText('2 couleurs · taille unique')).toBeTruthy()
    expect(screen.getByText('39')).toBeTruthy()
    expect(screen.getAllByText('Stock bas')).toHaveLength(2) // filtre + pastille
    // Lecture seule sans stock.manage.
    expect(screen.queryByRole('button', { name: /Réception/ })).toBeNull()
  })

  it('réception sur un article', async () => {
    permissions.add('stock.manage')
    renderTab()
    await screen.findByText('T-shirt Burkina Fière')
    fireEvent.click(screen.getAllByRole('button', { name: /Réception/ })[1]!)
    fireEvent.change(screen.getByLabelText('Quantité reçue'), { target: { value: '10' } })
    // P2-B : sans « Statistiques financières », pas de coût unitaire.
    expect(screen.queryByLabelText('Coût unitaire (FCFA)')).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer la réception' }))
    await waitFor(() =>
      expect(purchases.receiveStock).toHaveBeenCalledWith({
        productId: '20000000-0000-4000-8000-000000000002',
        quantity: 10,
        supplierId: null,
        unitCost: null,
        invoiceRef: '',
        invoicePath: null,
      }),
    )
  })

  it('P2-B : réception avec fournisseur et coût, aperçu du coût moyen pondéré', async () => {
    permissions.add('stock.manage')
    permissions.add('stats.finance')
    purchases.getProductCosts.mockResolvedValue({ cost_fcfa: 2400 })
    renderTab()
    await screen.findByText('T-shirt Burkina Fière')
    fireEvent.click(screen.getAllByRole('button', { name: /Réception/ })[1]!)
    await screen.findByRole('option', { name: 'Atelier Wend Panga' })
    fireEvent.change(screen.getByLabelText('Fournisseur'), { target: { value: 's1' } })
    fireEvent.change(screen.getByLabelText('Quantité reçue'), { target: { value: '20' } })
    fireEvent.change(screen.getByLabelText('Coût unitaire (FCFA)'), { target: { value: '2700' } })
    expect(await screen.findByText(/Nouveau prix d’achat : 2 497 F/)).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer la réception' }))
    await waitFor(() =>
      expect(purchases.receiveStock).toHaveBeenCalledWith(
        expect.objectContaining({ supplierId: 's1', unitCost: 2700, quantity: 20 }),
      ),
    )
  })

  it('ligne choisie : + puis Enregistrer (inventaire de l’article)', async () => {
    permissions.add('stock.manage')
    renderTab()
    fireEvent.click(await screen.findByText('9'))
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter 1 · T-shirt Ouaga Vibes' }))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(stock.stockApplyMany).toHaveBeenCalledWith(
        [{ product_id: '20000000-0000-4000-8000-000000000001', mode: 'set', quantity: 10 }],
        'Inventaire',
      ),
    )
  })

  it('filtre Épuisés', async () => {
    renderTab()
    await screen.findByText('T-shirt Ouaga Vibes')
    fireEvent.click(screen.getByRole('button', { name: /Épuisés/ }))
    expect(screen.queryByText('T-shirt Ouaga Vibes')).toBeNull()
    expect(screen.getByText('Tote bag MON MOOD.')).toBeTruthy()
  })
})
