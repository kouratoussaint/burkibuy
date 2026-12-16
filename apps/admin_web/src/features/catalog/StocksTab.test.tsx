import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { StocksTab } from './StocksTab'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({ useSession: () => ({ permissions }) }))
const stock = vi.hoisted(() => ({ stockOverview: vi.fn(), stockApplyMany: vi.fn() }))
vi.mock('./stockApi', async (orig) => ({ ...(await orig<typeof import('./stockApi')>()), ...stock }))

const P = '20000000-0000-4000-8000-000000000001'
const v = (i: number, size: string, on: number, alert: string) => ({
  variant_id: `30000000-0000-4000-8000-00000000000${i}`,
  product_id: P,
  product_name: 'T-shirt Ouaga Vibes',
  sku: `TST-02-BLANC-${size}`,
  size,
  color_name: 'Blanc',
  color_hex: '#FFFFFF',
  on_hand: on,
  reserved: 0,
  available: on,
  reorder_threshold: 3,
  alert,
})

const renderTab = () =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <StocksTab />
    </QueryClientProvider>,
  )

describe('Stock v3 : groupé par produit', () => {
  beforeEach(() => {
    permissions.clear()
    permissions.add('stock.read')
    vi.clearAllMocks()
    stock.stockOverview.mockResolvedValue([v(1, 'S', 2, 'reorder'), v(2, 'M', 8, 'ok'), v(3, 'L', 0, 'out')])
    stock.stockApplyMany.mockResolvedValue(3)
  })

  it('un produit par ligne, pire état en pastille, variantes au dépli', async () => {
    renderTab()
    const head = await screen.findByRole('button', { name: /T-shirt Ouaga Vibes/ })
    expect(head.textContent).toContain('3 variantes')
    expect(head.textContent).toContain('Épuisé')
    expect(screen.queryByText('TST-02-BLANC-S')).toBeNull()
    fireEvent.click(head)
    expect(screen.getByText('TST-02-BLANC-S')).toBeTruthy()
    // Lecture seule sans stock.manage : ni réglage groupé ni boutons +/−.
    expect(screen.queryByText('Pour toutes les variantes')).toBeNull()
    expect(screen.queryByRole('button', { name: /Ajouter 1/ })).toBeNull()
  })

  it('réglage pour toutes les variantes d’un coup', async () => {
    permissions.add('stock.manage')
    renderTab()
    fireEvent.click(await screen.findByRole('button', { name: /T-shirt Ouaga Vibes/ }))
    fireEvent.change(screen.getByLabelText('Quantité à ajouter à chaque variante'), { target: { value: '10' } })
    fireEvent.click(screen.getByRole('button', { name: 'Appliquer' }))
    await waitFor(() =>
      expect(stock.stockApplyMany).toHaveBeenCalledWith(
        [1, 2, 3].map((i) => ({ variant_id: `30000000-0000-4000-8000-00000000000${i}`, mode: 'add', quantity: 10 })),
        null,
      ),
    )
    expect(await screen.findByText('T-shirt Ouaga Vibes : 3 variantes mises à jour.')).toBeTruthy()
  })

  it('réglage d’une variante : + puis Enregistrer (inventaire)', async () => {
    permissions.add('stock.manage')
    stock.stockApplyMany.mockResolvedValue(1)
    renderTab()
    fireEvent.click(await screen.findByRole('button', { name: /T-shirt Ouaga Vibes/ }))
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter 1 · Blanc · S' }))
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter 1 · Blanc · S' }))
    expect(screen.getByText('1 variante modifiée (inventaire)')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(stock.stockApplyMany).toHaveBeenCalledWith(
        [{ variant_id: '30000000-0000-4000-8000-000000000001', mode: 'set', quantity: 4 }],
        null,
      ),
    )
  })

  it('filtre Épuisés', async () => {
    stock.stockOverview.mockResolvedValue([
      v(1, 'S', 5, 'ok'),
      { ...v(4, 'U', 6, 'ok'), product_id: 'p2', product_name: 'Casquette' },
    ])
    renderTab()
    await screen.findByRole('button', { name: /Casquette/ })
    fireEvent.click(screen.getByRole('button', { name: /Épuisés/ }))
    expect(screen.queryByRole('button', { name: /Casquette/ })).toBeNull()
    expect(within(document.body).getByText('Aucun produit ici.')).toBeTruthy()
  })
})
