import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { Brand } from './api'
import { BrandsPage } from './BrandsPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({ useSession: () => ({ permissions }) }))
const api = vi.hoisted(() => ({ listBrands: vi.fn(), saveBrand: vi.fn(), deleteBrand: vi.fn(), decideBrand: vi.fn(), uploadCatalogImage: vi.fn() }))
vi.mock('./api', () => ({ ...api, publicUrl: (p: string) => `https://img/${p}` }))

const brand = (over: Partial<Brand>): Brand => ({
  id: 'b1', slug: 'adidas', name: 'Adidas', logo_path: null, status: 'published', pending: false, position: 0, created_at: '2026-12-25T10:00:00Z', products: 3, shop: null, ...over,
})
const click = (name: string | RegExp, root = screen as Pick<typeof screen, 'getByRole'>) => fireEvent.click(root.getByRole('button', { name }))

describe('Marques', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    permissions.clear()
    permissions.add('catalog.manage')
    for (const f of [api.saveBrand, api.deleteBrand, api.decideBrand]) f.mockResolvedValue(undefined)
    api.listBrands.mockResolvedValue([brand({ id: 'n1', slug: 'addidas', name: 'Addidas', status: 'draft', pending: true, products: 2, shop: 'Awa Mode' }), brand({})])
    render(
      <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
        <BrandsPage />
      </QueryClientProvider>,
    )
  })

  it('accepte une marque après avoir corrigé son nom', async () => {
    fireEvent.change(await screen.findByLabelText('Nom de Addidas'), { target: { value: 'Addidas BF' } })
    expect(screen.getByText('Proche de Adidas')).toBeInTheDocument()
    click('Accepter Addidas')
    await waitFor(() => expect(api.decideBrand).toHaveBeenCalledWith('n1', 'accept', { name: 'Addidas BF' }))
  })
  it('réunit avec la marque proche, déjà choisie', async () => {
    await screen.findByLabelText('Nom de Addidas')
    click('Réunir Addidas')
    const dialog = within(screen.getByRole('dialog'))
    expect(dialog.getByLabelText('Marque à garder')).toHaveValue('b1')
    click('Réunir', dialog)
    await waitFor(() => expect(api.decideBrand).toHaveBeenCalledWith('n1', 'merge', { into: 'b1' }))
  })
  it('refuse avec un motif', async () => {
    await screen.findByLabelText('Nom de Addidas')
    click('Refuser Addidas')
    const dialog = within(screen.getByRole('dialog'))
    fireEvent.change(dialog.getByLabelText('Motif'), { target: { value: 'Faute de frappe' } })
    click('Refuser', dialog)
    await waitFor(() => expect(api.decideBrand).toHaveBeenCalledWith('n1', 'refuse', { reason: 'Faute de frappe' }))
  })
  it('ajoute et cache une marque', async () => {
    fireEvent.click(await screen.findByRole('switch', { name: 'Afficher Adidas' }))
    await waitFor(() => expect(api.saveBrand).toHaveBeenCalledWith(expect.objectContaining({ id: 'b1', status: 'draft' })))
    click('+ Ajouter une marque')
    fireEvent.change(screen.getByLabelText('Nom'), { target: { value: 'Faso Danfani' } })
    click('Enregistrer')
    await waitFor(() => expect(api.saveBrand).toHaveBeenCalledWith({ name: 'Faso Danfani', slug: 'faso-danfani', logo_path: null, position: 0, status: 'published' }))
  })
})
