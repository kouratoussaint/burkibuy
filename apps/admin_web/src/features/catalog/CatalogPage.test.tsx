import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { CatalogPage } from './CatalogPage'

const permissions = new Set<string>(['catalog.manage'])
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))

const api = vi.hoisted(() => ({
  listProducts: vi.fn(),
  listCategories: vi.fn(),
  setProductStatus: vi.fn(),
  deleteDraftProduct: vi.fn(),
  saveCategory: vi.fn(),
  deleteCategory: vi.fn(),
  bulkProducts: vi.fn(),
}))
const stock = vi.hoisted(() => ({ stockByProduct: vi.fn(), stockOverview: vi.fn() }))
vi.mock('./stockApi', async (importOriginal) => ({
  ...(await importOriginal<typeof import('./stockApi')>()),
  ...stock,
}))
vi.mock('./api', async (orig) => ({
  ...api,
  optionCounts: (await orig<typeof import('./api')>()).optionCounts,
  PRODUCTS_PAGE_SIZE: 25,
  publicUrl: (p: string) => `https://cdn.test/${p}`,
}))

const tshirt = {
  id: '20000000-0000-4000-8000-000000000001',
  slug: 't-shirt-unisexe',
  name: 'T-shirt unisexe',
  status: 'draft' as const,
  category_id: null,
  updated_at: '2026-12-13T10:00:00Z',
  categories: { name: 'T-shirts' },
  product_media: [{ path: 'products/x/a.webp', position: 1 }],
  product_variants: [
    { size: 'M', color_name: 'Noir', archived_at: null },
    { size: 'L', color_name: 'Noir', archived_at: null },
    { size: 'L', color_name: 'Blanc', archived_at: null },
    { size: 'S', color_name: 'Blanc', archived_at: '2026-12-16T10:00:00Z' },
  ],
}

function renderPage(url = '/catalogue') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <Routes>
          <Route path="/catalogue" element={<CatalogPage />} />
          <Route path="/stock" element={<p>Page Stock</p>} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Catalogue – Produits (maquette 09)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    permissions.clear()
    permissions.add('catalog.manage')
    api.listProducts.mockResolvedValue({ rows: [tshirt], total: 1 })
    api.listCategories.mockResolvedValue([])
    api.setProductStatus.mockResolvedValue(undefined)
    stock.stockByProduct.mockResolvedValue(new Map([[tshirt.id, { available: -4, alerts: 1 }]]))
    stock.stockOverview.mockResolvedValue([
      {
        variant_id: '30000000-0000-4000-8000-000000000001',
        product_id: tshirt.id,
        product_name: 'T-shirt unisexe',
        sku: 'TS-M-BLANC',
        size: 'M',
        color_name: 'Blanc',
        color_hex: '#FFFFFF',
        on_hand: 8,
        reserved: 12,
        available: -4,
        reorder_threshold: 5,
        alert: 'shortage',
      },
    ])
  })

  it('affiche les onglets, la vignette, la catégorie et les colonnes à venir', async () => {
    renderPage()
    expect(screen.getByRole('heading', { name: 'Catalogue – Produits' })).toBeInTheDocument()
    expect(await screen.findByText('T-shirt unisexe')).toBeInTheDocument()
    expect(screen.getByRole('tab', { name: 'Produits (1)' })).toHaveAttribute('aria-selected', 'true')
    expect(screen.queryByRole('tab', { name: 'Stocks' })).not.toBeInTheDocument()
    expect(screen.getByText('T-shirts')).toBeInTheDocument()
    expect(screen.getByText('2 couleurs · 2 tailles')).toBeInTheDocument()
    expect(screen.getByTitle('Défini dans la Tarification (jalon 6)')).toBeInTheDocument()
  })

  it("publie un produit avec l'interrupteur de statut", async () => {
    renderPage()
    fireEvent.click(await screen.findByRole('switch', { name: 'Publier T-shirt unisexe' }))
    await waitFor(() => expect(api.setProductStatus).toHaveBeenCalledWith(tshirt.id, 'published'))
  })

  it('stock.read sans catalog.manage, ou ancien onglet Stocks : renvoie vers la page Stock', async () => {
    permissions.delete('catalog.manage')
    permissions.add('stock.read')
    renderPage()
    expect(await screen.findByText('Page Stock')).toBeInTheDocument()
    expect(api.listProducts).not.toHaveBeenCalled()
  })

  it('ancienne adresse ?onglet=stocks : renvoie vers /stock', async () => {
    renderPage('/catalogue?onglet=stocks')
    expect(await screen.findByText('Page Stock')).toBeInTheDocument()
  })

  it("Produits : colonne Stock remplie quand l'équipe peut consulter le stock", async () => {
    permissions.add('stock.read')
    renderPage()
    expect(await screen.findByText('stock bas')).toBeInTheDocument()
  })

  it('actions groupées (C6) : sélection puis publication', async () => {
    api.bulkProducts.mockResolvedValue({ done: 1, skipped: [] })
    renderPage()
    fireEvent.click(await screen.findByRole('checkbox', { name: 'Sélectionner T-shirt unisexe' }))
    expect(screen.getByText('1 sélectionné')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Publier' }))
    await waitFor(() => expect(api.bulkProducts).toHaveBeenCalledWith([tshirt.id], 'publish', null))
    expect(await screen.findByText('1 article publié.')).toBeInTheDocument()
  })
})
