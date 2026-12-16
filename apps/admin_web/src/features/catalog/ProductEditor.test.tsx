import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ProductEditorPage } from './ProductEditorPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
vi.mock('../../lib/features', () => ({ usePersonalizationEnabled: () => false }))
const api = vi.hoisted(() => ({
  createProductFull: vi.fn(),
  setProductOptions: vi.fn(),
  updateProduct: vi.fn(),
  getProduct: vi.fn(),
  getProductOptions: vi.fn(),
  listCategories: vi.fn(),
  listMedia: vi.fn(),
  listVariants: vi.fn(),
}))
vi.mock('./api', async (orig) => ({ ...(await orig<typeof import('./api')>()), ...api }))

const P = '20000000-0000-4000-8000-000000000001'
function renderAt(path: string) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[path]}>
        <Routes>
          <Route path="/catalogue/produits/:id" element={<ProductEditorPage />} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Fiche article : stock global, couleurs, tailles, prix par taille (D73)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listCategories.mockResolvedValue([])
    api.listMedia.mockResolvedValue([])
    api.listVariants.mockResolvedValue([])
    api.createProductFull.mockResolvedValue('p-new')
    api.updateProduct.mockResolvedValue(undefined)
    api.getProduct.mockResolvedValue({
      id: P,
      slug: 't-shirt-faso',
      name: 'T-shirt Faso',
      status: 'published',
      category_id: null,
      description: null,
      product_kind: null,
      position: 0,
      price_fcfa: 5000,
      promo_price_fcfa: null,
      promo_starts_at: null,
      promo_ends_at: null,
      published_at: null,
    })
    api.getProductOptions.mockResolvedValue({
      colors: [
        { name: 'Noir', hex: '#111827', photos: 2 },
        { name: 'Blanc', hex: '#FFFFFF', photos: 0 },
      ],
      sizes: ['M', 'XXL'],
      size_prices: { XXL: 5500 },
      stock: { on_hand: 42, reserved: 3, available: 39, reorder_threshold: 5 },
    })
    api.setProductOptions.mockResolvedValue(undefined)
  })

  it('création : couleurs, tailles, prix par taille et stock de départ en une fois', async () => {
    permissions.add('catalog.manage').add('stock.manage')
    renderAt('/catalogue/produits/nouveau')
    fireEvent.change(screen.getByLabelText('Nom du produit'), { target: { value: 'T-shirt Faso' } })
    fireEvent.change(screen.getByLabelText('Prix de l’article (FCFA)'), { target: { value: '5000' } })
    fireEvent.click(screen.getByRole('button', { name: 'M' }))
    fireEvent.click(screen.getByRole('button', { name: 'XXL' }))
    fireEvent.change(screen.getByLabelText('Prix de la taille XXL'), { target: { value: '5500' } })
    fireEvent.click(screen.getByRole('button', { name: /Ajouter une couleur/ }))
    fireEvent.change(screen.getByLabelText('Nom de la couleur 1'), { target: { value: 'Noir' } })
    fireEvent.change(screen.getByLabelText('Stock de départ'), { target: { value: '30' } })
    fireEvent.change(screen.getByLabelText('Seuil d’alerte'), { target: { value: '5' } })
    fireEvent.click(screen.getByRole('button', { name: /Créer le produit/ }))
    await waitFor(() => expect(api.createProductFull).toHaveBeenCalled())
    const [product, colors, sizes, prices, stock, threshold] = api.createProductFull.mock.calls[0]!
    expect(product).toMatchObject({ name: 'T-shirt Faso', slug: 't-shirt-faso', status: 'draft', price_fcfa: 5000 })
    expect(colors).toEqual([{ name: 'Noir', hex: '#FFFFFF', from: null }])
    expect(sizes).toEqual(['M', 'XXL'])
    expect(prices).toEqual({ XXL: 5500 })
    expect([stock, threshold]).toEqual([30, 5])
  })

  it('modification : stock de l’article, couleur renommée (ses photos la suivent), taille retirée', async () => {
    permissions.add('catalog.manage').add('stock.manage')
    renderAt(`/catalogue/produits/${P}`)
    expect(await screen.findByText('39')).toBeTruthy()
    expect(screen.getByText('2 photos')).toBeTruthy()
    expect(screen.getByRole('button', { name: /Réception/ })).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Nom de la couleur 1'), { target: { value: 'Noir mat' } })
    fireEvent.click(screen.getByRole('button', { name: 'M' }))
    fireEvent.click(screen.getByRole('button', { name: /Enregistrer/ }))
    await waitFor(() => expect(api.setProductOptions).toHaveBeenCalled())
    expect(api.setProductOptions).toHaveBeenCalledWith(
      P,
      [
        { name: 'Noir mat', hex: '#111827', from: 'Noir' },
        { name: 'Blanc', hex: '#FFFFFF', from: 'Blanc' },
      ],
      ['XXL'],
      { XXL: 5500 },
    )
  })

  it('deux couleurs du même nom : enregistrement bloqué', async () => {
    permissions.add('catalog.manage')
    renderAt(`/catalogue/produits/${P}`)
    await screen.findByText('39')
    fireEvent.change(screen.getByLabelText('Nom de la couleur 2'), { target: { value: 'noir' } })
    expect(screen.getByRole('alert').textContent).toContain('Deux couleurs portent le même nom.')
    expect((screen.getByRole('button', { name: /Enregistrer/ }) as HTMLButtonElement).disabled).toBe(true)
    // Sans stock.manage : stock en lecture seule.
    expect(screen.queryByRole('button', { name: /Réception/ })).toBeNull()
  })
})
