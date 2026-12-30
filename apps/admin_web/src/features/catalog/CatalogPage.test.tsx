import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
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
  deletePreview: vi.fn(),
  saveCategory: vi.fn(),
  deleteCategory: vi.fn(),
  bulkProducts: vi.fn(),
}))
vi.mock('./api', () => ({
  ...api,
  publicUrl: (p: string) => `https://cdn.test/${p}`,
}))

const tshirt = {
  id: '20000000-0000-4000-8000-000000000001',
  name: 'T-shirt unisexe',
  status: 'draft' as const,
  category_id: null,
  category: 'T-shirts',
  shop_id: 's0',
  shop_name: 'BurkiBuy',
  updated_at: '2026-12-13T10:00:00Z',
  price_fcfa: 5000,
  available: 4,
  withdrawn: false,
  can_edit: true,
  thumb: 'products/x/a.webp',
  colors: 2,
  sizes: 2,
}
/** Article d'un vendeur que l'équipe n'a pas le droit de modifier. */
const robe = { ...tshirt, id: '20000000-0000-4000-8000-000000000002', name: 'Robe pagne', status: 'published' as const, shop_id: 's1', shop_name: 'Awa Mode', available: 0, can_edit: false }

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
    api.listProducts.mockResolvedValue({
      total: 2,
      counts: { all: 2, draft: 1, published: 1, out: 1 },
      shops: [{ id: 's0', name: 'BurkiBuy', products: 1 }, { id: 's1', name: 'Awa Mode', products: 1 }],
      items: [tshirt, robe],
    })
    api.listCategories.mockResolvedValue([])
  })

  it('articles de toutes les boutiques : onglets, prix, stock, état', async () => {
    renderPage()
    expect(await screen.findByText('T-shirt unisexe')).toBeInTheDocument()
    expect(await screen.findByRole('tab', { name: 'Articles (2)' })).toHaveAttribute('aria-selected', 'true')
    expect(screen.getByRole('button', { name: /^Brouillons\s*1$/ })).toBeInTheDocument()
    expect(screen.getAllByText('5 000 F')).toHaveLength(2)
    expect(screen.getByText('Rupture')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Modifier T-shirt unisexe' })).toHaveAttribute('href', `/catalogue/produits/${tshirt.id}`)
    // Article d'un vendeur : aucune icône pour y toucher.
    expect(screen.getByText('Géré par son vendeur')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Supprimer Robe pagne' })).toBeNull()
  })

  it('tri et filtre par boutique : le serveur cherche', async () => {
    renderPage()
    await screen.findByText('T-shirt unisexe')
    fireEvent.change(screen.getByLabelText('Trier'), { target: { value: 'price_desc' } })
    fireEvent.click(screen.getByRole('button', { name: /Filtres/ }))
    fireEvent.click(screen.getByLabelText(/Awa Mode/))
    await waitFor(() => expect(api.listProducts).toHaveBeenLastCalledWith(expect.objectContaining({ sort: 'price_desc', shops: ['s1'] })))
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

  it('sélection : mettre en ligne, sans toucher à l’article du vendeur', async () => {
    api.bulkProducts.mockResolvedValue({ done: 1, archived: 0, skipped: [] })
    renderPage()
    await screen.findByText('T-shirt unisexe')
    fireEvent.click(screen.getByRole('button', { name: 'Tout sélectionner' }))
    const bar = within(screen.getByRole('region', { name: 'Actions sur la sélection' }))
    expect(bar.getByText('2 articles, dont 1 géré par son vendeur')).toBeInTheDocument()
    fireEvent.click(bar.getByRole('button', { name: 'En ligne' }))
    await waitFor(() => expect(api.bulkProducts).toHaveBeenCalledWith([tshirt.id], 'publish', null))
    expect(await screen.findByText('1 article mis en ligne.')).toBeInTheDocument()
  })

  it('supprimer : annonce ce qui sera archivé, puis confirme', async () => {
    api.deletePreview.mockResolvedValue({ deleted: 0, archived: 1, kept: 0 })
    api.bulkProducts.mockResolvedValue({ done: 0, archived: 1, skipped: [] })
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Supprimer T-shirt unisexe' }))
    const dialog = within(screen.getByRole('dialog', { name: 'Supprimer « T-shirt unisexe » ?' }))
    expect(api.bulkProducts).not.toHaveBeenCalled()
    fireEvent.click(await dialog.findByRole('button', { name: 'Archiver' }))
    await waitFor(() => expect(api.bulkProducts).toHaveBeenCalledWith([tshirt.id], 'delete', null))
    expect(await screen.findByText('1 article archivé.')).toBeInTheDocument()
  })
})
