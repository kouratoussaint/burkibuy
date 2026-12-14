import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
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
  listAllVariants: vi.fn(),
  saveCategory: vi.fn(),
  deleteCategory: vi.fn(),
  setVariantAvailability: vi.fn(),
}))
const stock = vi.hoisted(() => ({ stockByProduct: vi.fn(), stockOverview: vi.fn() }))
vi.mock('./stockApi', async (importOriginal) => ({ ...(await importOriginal<typeof import('./stockApi')>()), ...stock }))
vi.mock('./api', () => ({ ...api, PRODUCTS_PAGE_SIZE: 25, publicUrl: (p: string) => `https://cdn.test/${p}` }))

const tshirt = {
  id: '20000000-0000-4000-8000-000000000001',
  slug: 't-shirt-unisexe',
  name: 'T-shirt unisexe',
  status: 'draft' as const,
  category_id: null,
  updated_at: '2026-12-13T10:00:00Z',
  categories: { name: 'T-shirts' },
  product_media: [{ path: 'products/x/a.webp', position: 1 }],
  product_variants: [{ count: 3 }],
}

function renderPage(url = '/catalogue') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <CatalogPage />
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
    expect(screen.getByRole('tab', { name: 'Stocks' })).toBeInTheDocument()
    expect(screen.getByText('T-shirts')).toBeInTheDocument()
    expect(screen.getByText('3 variantes')).toBeInTheDocument()
    expect(screen.getByTitle('Défini dans la Tarification (jalon 6)')).toBeInTheDocument()
  })

  it('publie un produit avec l\'interrupteur de statut', async () => {
    renderPage()
    fireEvent.click(await screen.findByRole('switch', { name: 'Publier T-shirt unisexe' }))
    await waitFor(() => expect(api.setProductStatus).toHaveBeenCalledWith(tshirt.id, 'published'))
  })

  it('responsable production (stock.read sans catalog.manage) : seul l\'onglet Stocks', async () => {
    permissions.clear()
    permissions.add('stock.read')
    renderPage()
    expect(await screen.findByText('TS-M-BLANC')).toBeInTheDocument()
    expect(screen.queryByRole('tab', { name: /Produits/ })).not.toBeInTheDocument()
    expect(api.listProducts).not.toHaveBeenCalled()
    // Lecture seule : pas de bouton d'entrée sans stock.manage.
    expect(screen.queryByRole('button', { name: '+ Entrée' })).not.toBeInTheDocument()
  })

  it('Stocks : disponible négatif signalé « Articles à commander » (règle S3)', async () => {
    permissions.add('stock.read')
    permissions.add('stock.manage')
    renderPage('/catalogue?onglet=stocks')
    expect(await screen.findByText('Articles à commander')).toBeInTheDocument()
    expect(screen.getByText('-4')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: '+ Entrée' })).toBeInTheDocument()
  })

  it('Produits : colonne Stock remplie quand l\'équipe peut consulter le stock', async () => {
    permissions.add('stock.read')
    renderPage()
    expect(await screen.findByText('1 alerte')).toBeInTheDocument()
  })
})
