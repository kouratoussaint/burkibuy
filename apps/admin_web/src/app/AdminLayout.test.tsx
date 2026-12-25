import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { resetFxForTests } from '../lib/fx'
import { AdminLayout } from './AdminLayout'

vi.mock('./session-context', () => ({
  useSession: () => ({
    session: { user: { email: 'gerant@test.bf' } },
    loading: false,
    permissions: new Set(['orders.read', 'payments.record']),
    permissionsLoading: false,
    signOut: vi.fn(),
  }),
}))
vi.mock('../lib/features', () => ({ usePersonalizationEnabled: () => false }))
const api = vi.hoisted(() => ({ fetchOverview: vi.fn(), fetchConsoleHeader: vi.fn() }))
vi.mock('../features/v2/v2Api', async (orig) => ({ ...(await orig<object>()), ...api }))

const played: string[] = []
class FakeAudio {
  src: string
  constructor(src: string) {
    this.src = src
  }
  currentTime = 0
  volume = 1
  preload = ''
  play() {
    played.push(this.src)
    return Promise.resolve()
  }
}

const order = (n: number, at: string) => ({
  id: `o${n}`,
  number: `BB-00000${n}`,
  status: 'received',
  total_fcfa: 5000,
  created_at: at,
  customer: n === 2 ? 'Zongo Awa' : 'Ouédraogo Ali',
})

describe('Console : nouvelle commande pendant que la console est ouverte (lot R3)', () => {
  beforeEach(() => {
    localStorage.clear()
    played.length = 0
    vi.stubGlobal('Audio', FakeAudio)
    resetFxForTests()
  })
  afterEach(() => vi.unstubAllGlobals())

  it('carillon, bandeau « Nouvelle commande » et rebond du compteur', async () => {
    api.fetchConsoleHeader.mockResolvedValue({ name: 'Gérant', roles: ['Gérant'] })
    api.fetchOverview.mockResolvedValueOnce({ to_confirm: 1, proofs: 0, recent: [order(1, '2026-12-19T10:00:00Z')] })
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    render(
      <QueryClientProvider client={client}>
        <MemoryRouter initialEntries={['/']}>
          <Routes>
            <Route element={<AdminLayout />}>
              <Route path="/" element={<p>Accueil</p>} />
            </Route>
          </Routes>
        </MemoryRouter>
      </QueryClientProvider>,
    )
    expect(await screen.findByLabelText('1 à traiter')).toBeTruthy()
    expect(played).toHaveLength(0)
    api.fetchOverview.mockResolvedValueOnce({
      to_confirm: 2,
      proofs: 0,
      recent: [order(2, '2026-12-19T10:05:00Z'), order(1, '2026-12-19T10:00:00Z')],
    })
    await client.refetchQueries({ queryKey: ['console_overview'] })
    expect(await screen.findByText('Nouvelle commande BB-000002')).toBeTruthy()
    expect(screen.getByText('Zongo Awa')).toBeTruthy()
    expect(screen.getByRole('link', { name: 'Ouvrir' }).getAttribute('href')).toBe('/commandes/o2')
    expect(played).toHaveLength(1)
    await waitFor(() => expect(screen.getByLabelText('2 à traiter').className).toContain('is-bump'))
  })
})
