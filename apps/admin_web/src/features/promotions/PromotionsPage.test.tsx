import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { PromotionsPage } from './PromotionsPage'
import { codeProblem, NEW_CODE, NEW_PROMOTION, promotionProblem } from './promotionsApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  listPromotions: vi.fn(),
  createPromotion: vi.fn(),
  endPromotion: vi.fn(),
  listCodes: vi.fn(),
  saveCode: vi.fn(),
}))
vi.mock('./promotionsApi', async (orig) => ({ ...(await orig<typeof import('./promotionsApi')>()), ...api }))
vi.mock('../catalog/api', async (orig) => ({
  ...(await orig<typeof import('../catalog/api')>()),
  listProductOptions: vi.fn().mockResolvedValue([
    { id: 'p1', name: 'T-shirt', status: 'published' },
    { id: 'p2', name: 'Polo', status: 'published' },
  ]),
  listCategories: vi.fn().mockResolvedValue([]),
}))

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <PromotionsPage />
    </QueryClientProvider>,
  )
}

describe('Promotions et codes (C3)', () => {
  beforeEach(() => {
    permissions.clear()
    permissions.add('catalog.manage')
    vi.clearAllMocks()
    api.listPromotions.mockResolvedValue([
      {
        id: 'pr1',
        name: 'Soldes',
        kind: 'percent',
        value: 20,
        starts_at: null,
        ends_at: null,
        ended_at: null,
        created_at: '2026-12-17T00:00:00Z',
        category: null,
        products: ['T-shirt'],
        state: 'active',
      },
    ])
    api.listCodes.mockResolvedValue([])
    api.createPromotion.mockResolvedValue({ products: 2, skipped: 0 })
    api.saveCode.mockResolvedValue(undefined)
    api.endPromotion.mockResolvedValue(undefined)
  })

  it('contrôles des formulaires', () => {
    expect(promotionProblem(NEW_PROMOTION)).toBe('Donnez un nom à la promotion.')
    expect(promotionProblem({ ...NEW_PROMOTION, name: 'Soldes' })).toBe('Choisissez au moins un article.')
    expect(codeProblem({ ...NEW_CODE, code: 'a' })).toBe('Code : 3 à 20 lettres, chiffres, tirets (ex. TABASKI25).')
    expect(codeProblem({ ...NEW_CODE, code: 'TABASKI25', value: 95 })).toBe(
      'Réduction : pourcentage de 1 à 90, ou montant positif.',
    )
  })

  it('promotion sur deux articles, fin d’une promotion, nouveau code', async () => {
    renderPage()
    expect(await screen.findByText('Soldes')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Terminer' }))
    await waitFor(() => expect(api.endPromotion).toHaveBeenCalledWith('pr1'))

    fireEvent.click(screen.getByRole('button', { name: '+ Nouvelle promotion' }))
    fireEvent.change(screen.getByLabelText('Nom'), { target: { value: 'Fin d’année' } })
    fireEvent.click(await screen.findByLabelText('T-shirt'))
    fireEvent.click(screen.getByLabelText('Polo'))
    fireEvent.click(screen.getByRole('button', { name: 'Appliquer la promotion' }))
    await waitFor(() => expect(api.createPromotion).toHaveBeenCalled())
    expect(api.createPromotion.mock.calls[0]?.[0]).toMatchObject({ productIds: ['p1', 'p2'], kind: 'percent' })
    expect(await screen.findByText('Promotion appliquée à 2 articles.')).toBeTruthy()

    fireEvent.click(screen.getByRole('button', { name: '+ Nouveau code' }))
    fireEvent.change(screen.getByLabelText('Code'), { target: { value: 'tabaski25' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer le code' }))
    await waitFor(() => expect(api.saveCode).toHaveBeenCalled())
    expect(api.saveCode.mock.calls[0]?.[0]).toMatchObject({ code: 'TABASKI25', oncePerCustomer: true })
  })
})
