import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { builderVariants } from './helpers'
import { ProductEditorPage } from './ProductEditorPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
vi.mock('../../lib/features', () => ({ usePersonalizationEnabled: () => false }))
const api = vi.hoisted(() => ({
  createProductWithVariants: vi.fn(),
  listCategories: vi.fn(),
}))
vi.mock('./api', async (orig) => ({ ...(await orig<typeof import('./api')>()), ...api }))

function renderNew() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={['/catalogue/produits/nouveau']}>
        <Routes>
          <Route path="/catalogue/produits/:id" element={<ProductEditorPage />} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Article : tailles, couleurs et stock à la création (D72)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listCategories.mockResolvedValue([])
    api.createProductWithVariants.mockResolvedValue({ id: 'p-new', added: 4, units: 10 })
  })

  it('combinaisons taille × couleur, quantités, sans taille ni couleur', () => {
    const colors = [
      { name: 'Noir', hex: '#111827' },
      { name: ' noir ', hex: '#000000' },
      { name: '', hex: '#FFFFFF' },
      { name: 'Blanc', hex: 'zz' },
    ]
    expect(builderVariants(['M', 'L'], colors, { 'M|noir': 5, 'L|blanc': 2 })).toEqual([
      { size: 'M', color_name: 'Noir', color_hex: '#111827', quantity: 5 },
      { size: 'L', color_name: 'Noir', color_hex: '#111827', quantity: 0 },
      { size: 'M', color_name: 'Blanc', color_hex: null, quantity: 0 },
      { size: 'L', color_name: 'Blanc', color_hex: null, quantity: 2 },
    ])
    expect(builderVariants([], [], { '|': 7 })).toEqual([
      { size: null, color_name: null, color_hex: null, quantity: 7 },
    ])
  })

  it('crée l’article avec ses tailles, couleurs et quantités en une fois', async () => {
    permissions.add('catalog.manage').add('stock.manage')
    renderNew()
    fireEvent.change(screen.getByLabelText('Nom du produit'), { target: { value: 'T-shirt Faso' } })
    fireEvent.click(screen.getByRole('button', { name: 'M' }))
    fireEvent.click(screen.getByRole('button', { name: 'L' }))
    fireEvent.change(screen.getByLabelText('Nom de la couleur 1'), { target: { value: 'Noir' } })
    fireEvent.click(screen.getByRole('button', { name: '+ Ajouter une couleur' }))
    fireEvent.change(screen.getByLabelText('Nom de la couleur 2'), { target: { value: 'Blanc' } })
    fireEvent.change(screen.getByLabelText('Même quantité partout'), { target: { value: '3' } })
    fireEvent.click(screen.getByRole('button', { name: 'Même quantité partout' }))
    fireEvent.change(screen.getByLabelText('Quantité Noir M'), { target: { value: '5' } })
    expect(screen.getByText(/4 variantes, 14 pièces/)).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Créer le produit' }))
    await waitFor(() => expect(api.createProductWithVariants).toHaveBeenCalled())
    const [product, variants] = api.createProductWithVariants.mock.calls[0]!
    expect(product).toMatchObject({ name: 'T-shirt Faso', slug: 't-shirt-faso', status: 'draft' })
    expect(variants).toEqual([
      { size: 'M', color_name: 'Noir', color_hex: '#111827', quantity: 5 },
      { size: 'L', color_name: 'Noir', color_hex: '#111827', quantity: 3 },
      { size: 'M', color_name: 'Blanc', color_hex: '#FFFFFF', quantity: 3 },
      { size: 'L', color_name: 'Blanc', color_hex: '#FFFFFF', quantity: 3 },
    ])
  })

  it('sans la permission « Stock » : pas de quantités, variantes créées à 0', async () => {
    permissions.add('catalog.manage')
    renderNew()
    const section = screen.getByRole('region', { name: 'Tailles, couleurs et stock' })
    expect(within(section).queryByLabelText(/^Quantité/)).toBeNull()
    expect(within(section).getByText(/Les quantités se saisissent dans Stock/)).toBeTruthy()
  })
})
