import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { SizeGuidesPage } from './SizeGuidesPage'
import { guideProblem, NEW_GUIDE } from './sizeGuidesApi'

const permissions = new Set<string>(['catalog.manage'])
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  listGuides: vi.fn(),
  saveGuide: vi.fn(),
  deleteGuide: vi.fn(),
  listProductNames: vi.fn(),
}))
vi.mock('./sizeGuidesApi', async (orig) => ({ ...(await orig<typeof import('./sizeGuidesApi')>()), ...api }))
vi.mock('../catalog/api', () => ({ listCategories: vi.fn().mockResolvedValue([{ id: 'c1', name: 'T-shirts' }]) }))

const general = {
  id: 'g1',
  scope: 'default' as const,
  category_id: null,
  product_id: null,
  title: 'Guide des tailles',
  columns: ['Taille', 'Poitrine (cm)'],
  rows: [
    ['S', '88-92'],
    ['M', '96-100'],
  ],
  note: null,
}

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <SizeGuidesPage />
    </QueryClientProvider>,
  )
}

describe('Guides des tailles (lot F2)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.listGuides.mockResolvedValue([general])
    api.listProductNames.mockResolvedValue([])
    api.saveGuide.mockResolvedValue(undefined)
  })

  it('contrôles avant enregistrement', () => {
    expect(guideProblem({ ...NEW_GUIDE, category_id: null })).toBe('Choisissez la catégorie.')
    expect(guideProblem({ ...NEW_GUIDE, scope: 'default', columns: ['Taille', ' '] })).toBe(
      'Chaque colonne a besoin d’un titre.',
    )
    expect(guideProblem({ ...NEW_GUIDE, scope: 'default' })).toBeNull()
  })

  it('ouvre le guide général, ajoute une ligne et enregistre', async () => {
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: /Guide des tailles/ }))
    expect(screen.getByDisplayValue('96-100')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: '+ Ajouter une ligne' }))
    fireEvent.change(screen.getByLabelText('Ligne 3, Taille'), { target: { value: 'L' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer le guide' }))
    await waitFor(() => expect(api.saveGuide).toHaveBeenCalled())
    expect(api.saveGuide.mock.calls[0]?.[0].rows).toEqual([
      ['S', '88-92'],
      ['M', '96-100'],
      ['L', ''],
    ])
  })

  it('nouveau guide : par catégorie quand le guide général existe', async () => {
    renderPage()
    await screen.findByRole('button', { name: /Guide des tailles/ })
    fireEvent.click(screen.getByRole('button', { name: '+ Nouveau guide' }))
    expect(screen.getByLabelText('S’applique à')).toHaveValue('category')
    expect(screen.getByRole('button', { name: 'Enregistrer le guide' })).toBeDisabled()
  })
})
