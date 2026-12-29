import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ProductEditorPage } from './ProductEditorPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  createProductFull: vi.fn(),
  setProductChoices: vi.fn(),
  setProductFeatures: vi.fn(),
  getTypeTemplate: vi.fn(),
  updateProduct: vi.fn(),
  getProduct: vi.fn(),
  getProductOptions: vi.fn(),
  listCategories: vi.fn(),
  listMedia: vi.fn(),
  listVariants: vi.fn(),
  deleteMediaMany: vi.fn(),
  reorderMedia: vi.fn(),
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

describe('Fiche article : stock global, choix du client selon le type, prix par combinaison (D73, B72)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listCategories.mockResolvedValue([
      { id: 'c-tel', parent_id: null, slug: 'telephone', name: 'Téléphone', description: null, position: 1, status: 'published', image_path: null },
      { id: 'c-phone', parent_id: 'c-tel', slug: 'smartphones', name: 'Smartphones', description: null, position: 1, status: 'published', image_path: null },
    ])
    api.getTypeTemplate.mockResolvedValue({
      inherited_from: null,
      choices: [
        { name: 'Stockage', color: false, price: true, values: [{ value: '256 Go', hex: null }, { value: '512 Go', hex: null }] },
        { name: 'RAM', color: false, price: true, values: [{ value: '8 Go', hex: null }, { value: '12 Go', hex: null }] },
        { name: 'Couleur', color: true, price: false, values: [{ value: 'Noir', hex: '#111827' }] },
      ],
      features: [
        { name: 'État', list: true, required: true, values: ['Neuf', 'Reconditionné', 'Occasion'] },
        { name: 'Garantie', list: false, required: false, values: [] },
      ],
    })
    api.listMedia.mockResolvedValue([])
    api.listVariants.mockResolvedValue([])
    api.createProductFull.mockResolvedValue('p-new')
    api.updateProduct.mockResolvedValue(undefined)
    api.getProduct.mockResolvedValue({
      id: P,
      slug: 't-shirt-faso',
      name: 'T-shirt Faso',
      status: 'draft',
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
      colors: [{ name: 'Noir', hex: '#111827', photos: 2 }],
      sizes: ['M', 'XXL'],
      size_prices: { XXL: 5500 },
      stock: { on_hand: 42, reserved: 3, available: 39, reorder_threshold: 5 },
      choices: [
        { name: 'Taille', color: false, price: true, values: [{ value: 'M', hex: null }, { value: 'XXL', hex: null }] },
        { name: 'Couleur', color: true, price: false, values: [{ value: 'Noir', hex: '#111827' }] },
      ],
      prices: [
        { values: ['M'], price: null, available: true },
        { values: ['XXL'], price: 5500, available: true },
      ],
      features: [],
    })
    api.setProductChoices.mockResolvedValue(undefined)
    api.setProductFeatures.mockResolvedValue(undefined)
  })

  it('création : choix proposés par le type, prix par combinaison, caractéristique obligatoire, stock de départ', async () => {
    permissions.add('catalog.manage').add('stock.manage')
    renderAt('/catalogue/produits/nouveau')
    expect(await screen.findByText('Aucun choix proposé pour ce type : l’article se vend tel quel.')).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Nom du produit'), { target: { value: 'Samsung Galaxy S22 Ultra' } })
    fireEvent.change(screen.getByLabelText('Prix de l’article (FCFA)'), { target: { value: '250000' } })
    await screen.findByRole('option', { name: /Smartphones/ })
    fireEvent.change(screen.getByLabelText('Type de produit'), { target: { value: 'c-phone' } })
    fireEvent.click(await screen.findByLabelText('512 Go'))
    fireEvent.click(screen.getByLabelText('8 Go'))
    fireEvent.click(screen.getByLabelText('12 Go'))
    fireEvent.click(screen.getByLabelText('Noir'))
    fireEvent.change(screen.getByLabelText('Prix 512 Go + 12 Go'), { target: { value: '340 000' } })
    fireEvent.change(screen.getByLabelText('Prix 512 Go + 8 Go'), { target: { value: '300000' } })
    expect(screen.getByRole('alert').textContent).toContain('Indiquez « État » : obligatoire pour ce type de produit.')
    fireEvent.click(screen.getByLabelText('Neuf'))
    fireEvent.change(screen.getByLabelText('Stock de départ'), { target: { value: '30' } })
    fireEvent.change(screen.getByLabelText('Seuil d’alerte'), { target: { value: '5' } })
    fireEvent.click(screen.getByRole('button', { name: /Créer le produit/ }))
    await waitFor(() => expect(api.createProductFull).toHaveBeenCalled())
    const [product, choices, stock, threshold] = api.createProductFull.mock.calls[0]!
    expect(product).toMatchObject({ name: 'Samsung Galaxy S22 Ultra', category_id: 'c-phone', status: 'draft', price_fcfa: 250000 })
    expect(choices.choices.map((c: { name: string; values: { value: string }[] }) => `${c.name}: ${c.values.map((v) => v.value).join(', ')}`)).toEqual([
      'Stockage: 512 Go',
      'RAM: 8 Go, 12 Go',
      'Couleur: Noir',
    ])
    expect(choices.prices).toEqual([
      { values: ['512 Go', '8 Go'], price: 300000, available: true },
      { values: ['512 Go', '12 Go'], price: 340000, available: true },
    ])
    expect(choices.features).toEqual([{ name: 'État', value: 'Neuf' }])
    expect([stock, threshold]).toEqual([30, 5])
  })

  it('catégorie obligatoire (lot C3) : un brouillon ne se publie pas sans elle ; un article en ligne la demande', async () => {
    permissions.add('catalog.manage')
    renderAt(`/catalogue/produits/${P}`)
    fireEvent.click(await screen.findByRole('button', { name: 'Publier' }))
    expect(await screen.findByText('Choisissez une catégorie (type de produit) pour publier cet article.')).toBeTruthy()
    expect(api.updateProduct).not.toHaveBeenCalled()
    const draft = await api.getProduct.mock.results[0]!.value
    api.getProduct.mockResolvedValue({ ...draft, status: 'published' })
    cleanup()
    renderAt(`/catalogue/produits/${P}`)
    expect(await screen.findByText('Choisissez une catégorie (type de produit) pour publier cet article.')).toBeTruthy()
    expect((screen.getByRole('button', { name: /Enregistrer/ }) as HTMLButtonElement).disabled).toBe(true)
  })

  it('modification : choix repris, combinaison coupée, valeur ajoutée', async () => {
    permissions.add('catalog.manage').add('stock.manage')
    renderAt(`/catalogue/produits/${P}`)
    expect(await screen.findByText('39')).toBeTruthy()
    expect(screen.getByRole('button', { name: /Réception/ })).toBeTruthy()
    fireEvent.click(screen.getAllByRole('button', { name: '+ Autre' })[0]!)
    fireEvent.change(screen.getByLabelText('Autre valeur pour Taille'), { target: { value: 'L' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter' }))
    fireEvent.click(screen.getAllByLabelText('En vente')[0]!)
    fireEvent.click(screen.getByRole('button', { name: /Enregistrer/ }))
    await waitFor(() => expect(api.setProductChoices).toHaveBeenCalled())
    const [id, choices, prices] = api.setProductChoices.mock.calls[0]!
    expect(id).toBe(P)
    expect(choices.map((c: { name: string; values: { value: string }[] }) => `${c.name}: ${c.values.map((v) => v.value).join(', ')}`)).toEqual(['Taille: M, XXL, L', 'Couleur: Noir'])
    expect(prices).toEqual([
      { values: ['M'], price: null, available: false },
      { values: ['XXL'], price: 5500, available: true },
      { values: ['L'], price: null, available: true },
    ])
    expect(api.setProductFeatures).toHaveBeenCalledWith(P, [])
  })

  it('trop de combinaisons : enregistrement bloqué ; sans stock.manage : stock en lecture seule', async () => {
    permissions.add('catalog.manage')
    api.getProductOptions.mockResolvedValue({
      colors: [],
      sizes: [],
      size_prices: {},
      stock: { on_hand: 42, reserved: 3, available: 39, reorder_threshold: 5 },
      choices: ['A', 'B', 'C', 'D', 'E'].map((n) => ({ name: n, color: false, price: false, values: ['1', '2', '3', '4'].map((value) => ({ value, hex: null })) })),
      prices: [],
      features: [],
    })
    renderAt(`/catalogue/produits/${P}`)
    await screen.findByText('39')
    expect(screen.getByRole('alert').textContent).toContain('Trop de combinaisons : 300 au plus.')
    expect((screen.getByRole('button', { name: /Enregistrer/ }) as HTMLButtonElement).disabled).toBe(true)
    expect(screen.queryByRole('button', { name: /Réception/ })).toBeNull()
  })
})

describe('Photos : sélection multiple et glisser-déposer', () => {
  const photo = (id: string, n: number) => ({
    id,
    product_id: P,
    variant_id: null,
    kind: 'photo' as const,
    path: `products/${P}/${id}.webp`,
    alt_text: `photo ${n}`,
    position: n,
  })
  const ids = [
    '30000000-0000-4000-8000-00000000000a',
    '30000000-0000-4000-8000-00000000000b',
    '30000000-0000-4000-8000-00000000000c',
  ]
  beforeEach(() => {
    permissions.clear()
    permissions.add('catalog.manage')
    vi.clearAllMocks()
    api.listCategories.mockResolvedValue([])
    api.listVariants.mockResolvedValue([])
    api.listMedia.mockResolvedValue(ids.map((id, i) => photo(id, i + 1)))
    api.getProduct.mockResolvedValue({
      id: P,
      slug: 't-shirt-faso',
      name: 'T-shirt Faso',
      status: 'draft',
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
    api.getProductOptions.mockResolvedValue({ colors: [], sizes: [], size_prices: {}, stock: null, choices: [], prices: [], features: [] })
    api.deleteMediaMany.mockResolvedValue(2)
    api.reorderMedia.mockResolvedValue(undefined)
  })

  it('cocher deux photos puis les supprimer en une fois', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    renderAt(`/catalogue/produits/${P}`)
    fireEvent.click(await screen.findByLabelText('Sélectionner la photo 1'))
    fireEvent.click(screen.getByLabelText('Sélectionner la photo 3'))
    expect(screen.getByText('2 sélectionnées')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Supprimer la sélection/ }))
    await waitFor(() => expect(api.deleteMediaMany).toHaveBeenCalledWith(P, [ids[0], ids[2]]))
    expect(await screen.findByText('2 photos supprimées.')).toBeTruthy()
  })

  it('glisser la 3e photo sur la 1re : nouvel ordre enregistré', async () => {
    renderAt(`/catalogue/produits/${P}`)
    await screen.findByLabelText('Sélectionner la photo 1')
    const items = () => [...document.querySelectorAll('.sg-photo')]
    const data = { effectAllowed: '', setData: vi.fn() }
    fireEvent.dragStart(items()[2]!, { dataTransfer: data })
    fireEvent.dragOver(items()[0]!, { dataTransfer: data })
    fireEvent.drop(items()[0]!, { dataTransfer: data })
    await waitFor(() => expect(api.reorderMedia).toHaveBeenCalledWith(P, [ids[2], ids[0], ids[1]]))
  })
})
