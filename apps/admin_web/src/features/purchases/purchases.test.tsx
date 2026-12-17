import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ProductCostCard } from './ProductCostCard'
import { margin, weightedCost } from './purchasesApi'
import { SuppliersPage } from './SuppliersPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({ useSession: () => ({ permissions }) }))
const api = vi.hoisted(() => ({
  getProductCosts: vi.fn(),
  saveProductCosts: vi.fn(),
  listSuppliers: vi.fn(),
  listPurchases: vi.fn(),
  saveSupplier: vi.fn(),
}))
vi.mock('./purchasesApi', async (orig) => ({ ...(await orig<typeof import('./purchasesApi')>()), ...api }))

const wrap = (ui: React.ReactNode) =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter>{ui}</MemoryRouter>
    </QueryClientProvider>,
  )

const costs = {
  product_id: 'p1',
  price_fcfa: 5000,
  promo_price_fcfa: 4000,
  cost_fcfa: 2497,
  updated_at: '2026-12-17T10:00:00Z',
  can_edit: true,
  on_hand: 62,
  sizes: [
    { size: 'M', price_fcfa: 5000, cost_fcfa: null },
    { size: 'XL', price_fcfa: 5500, cost_fcfa: 2800 },
  ],
  unknown_sold: 0,
  receipts: [
    { created_at: '2026-12-17T10:00:00Z', quantity: 20, unit_cost_fcfa: 2700, supplier: 'Atelier Wend Panga' },
  ],
}

describe('P2-B : prix d’achat, fournisseurs', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getProductCosts.mockResolvedValue(costs)
    api.saveProductCosts.mockResolvedValue({ ...costs, updated_at: '2026-12-17T11:00:00Z' })
  })

  it('calculs : marge et coût moyen pondéré (mêmes règles que le serveur)', () => {
    expect(margin(5000, 2497)).toEqual({ amount: 2503, pct: 50 })
    expect(margin(5000, null)).toBeNull()
    expect(weightedCost(42, 2400, 20, 2700)).toBe(2497)
    expect(weightedCost(0, 2400, 20, 2700)).toBe(2700)
    expect(weightedCost(10, null, 5, 1000)).toBe(1000)
  })

  it('fiche article : invisible sans « Statistiques financières »', () => {
    wrap(<ProductCostCard productId="p1" />)
    expect(screen.queryByText('Prix d’achat et marge')).toBeNull()
    expect(api.getProductCosts).not.toHaveBeenCalled()
  })

  it('fiche article : marges, prix par taille, enregistrement', async () => {
    permissions.add('stats.finance')
    wrap(<ProductCostCard productId="p1" />)
    expect(await screen.findByText('2 503 F · 50 %')).toBeTruthy()
    expect(screen.getByText('1 503 F · 38 %')).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Prix d’achat M'), { target: { value: '2600' } })
    fireEvent.click(screen.getByRole('button', { name: /Enregistrer le prix d’achat/ }))
    await waitFor(() => expect(api.saveProductCosts).toHaveBeenCalledWith('p1', 2497, { M: '2600', XL: '2800' }))
    expect(await screen.findByText('Prix d’achat enregistré.')).toBeTruthy()
  })

  it('fournisseurs : liste, historique et total', async () => {
    permissions.add('stock.read')
    api.listSuppliers.mockResolvedValue({
      can_manage: false,
      can_finance: true,
      items: [
        {
          id: 's1',
          name: 'Atelier Wend Panga',
          phone: '+226 70 11 22 33',
          city: 'Ouagadougou',
          note: 'Livre sous 5 jours',
          active: true,
          receipts: 1,
          last_at: '2026-12-17T10:00:00Z',
          total_fcfa: 54000,
        },
      ],
    })
    api.listPurchases.mockResolvedValue({
      can_finance: true,
      pieces: 20,
      total_fcfa: 54000,
      avg_cost_fcfa: 2700,
      items: [
        {
          id: 'r1',
          created_at: '2026-12-17T10:00:00Z',
          product_id: 'p1',
          product_name: 'T-shirt Burkina Fière',
          thumb: null,
          supplier_id: 's1',
          supplier_name: 'Atelier Wend Panga',
          quantity: 20,
          invoice_ref: 'FAC-2026-118',
          invoice_path: null,
          unit_cost_fcfa: 2700,
          total_fcfa: 54000,
          cost_after: 2497,
        },
      ],
    })
    wrap(<SuppliersPage />)
    expect(await screen.findByText('T-shirt Burkina Fière')).toBeTruthy()
    expect(screen.getByText(/Livre sous 5 jours/)).toBeTruthy()
    expect(screen.getAllByText('54 000 F').length).toBeGreaterThan(1)
    expect(api.listPurchases).toHaveBeenCalledWith(expect.objectContaining({ supplierId: 's1', productId: null }))
    expect(screen.queryByRole('button', { name: /Nouveau fournisseur/ })).toBeNull()
  })
})
