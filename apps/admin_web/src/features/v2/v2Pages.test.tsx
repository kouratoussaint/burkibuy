import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import type { ReactNode } from 'react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { BannersPage } from './BannersPage'
import { CapturesPage } from './CapturesPage'
import { ReturnsPage } from './ReturnsPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  fetchPendingProofs: vi.fn(),
  reviewProof: vi.fn(),
  proofUrl: vi.fn(),
  fetchOpenReturns: vi.fn(),
  decideReturn: vi.fn(),
  fetchBanners: vi.fn(),
  saveBanner: vi.fn(),
  deleteBanner: vi.fn(),
  uploadBannerImage: vi.fn(),
}))
vi.mock('./v2Api', async (orig) => ({ ...(await orig<typeof import('./v2Api')>()), ...api }))

function wrap(node: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>{node}</MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Console Web v2 (lot 10.8)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
  })

  it('captures : validation au montant constaté', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([
      {
        id: 'p1',
        order_id: 'o1',
        number: 'MM-000001',
        method: 'orange_money',
        amount_fcfa: 6000,
        image_path: null,
        created_at: '2026-12-16T08:00:00Z',
        customer: 'Awa Zongo',
        balance_fcfa: 6000,
      },
    ])
    api.reviewProof.mockResolvedValue({ receipt_number: 'REC-000009' })
    wrap(<CapturesPage />)
    const station = await screen.findByLabelText('Vérifier MM-000001')
    expect(screen.getByRole('list', { name: 'Captures à vérifier' }).textContent).toContain('Awa Zongo')
    expect(station.textContent).toContain('Reste attendu')
    fireEvent.change(screen.getByLabelText(/Montant lu sur la capture/), { target: { value: '5 000' } })
    fireEvent.click(screen.getByRole('button', { name: /Valider et envoyer le reçu/ }))
    await waitFor(() => expect(api.reviewProof).toHaveBeenCalledWith('p1', true, 5000, undefined))
    expect(await screen.findByText('MM-000001 : paiement enregistré, reçu REC-000009.')).toBeTruthy()
  })

  it('captures : touche R pour refuser avec un motif, V pour valider', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([
      {
        id: 'p1',
        order_id: 'o1',
        number: 'MM-000001',
        method: 'moov_money',
        amount_fcfa: 6000,
        image_path: null,
        created_at: '2026-12-16T08:00:00Z',
        customer: 'Awa Zongo',
        balance_fcfa: 6000,
      },
    ])
    api.reviewProof.mockResolvedValue({})
    wrap(<CapturesPage />)
    await screen.findByLabelText('Vérifier MM-000001')
    expect(screen.getByText('Solde exact')).toBeTruthy()
    fireEvent.keyDown(window, { key: 'r' })
    const refuse = screen.getByRole('button', { name: 'Refuser la capture' }) as HTMLButtonElement
    expect(refuse.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText(/Motif du refus/), { target: { value: 'Illisible' } })
    fireEvent.click(refuse)
    await waitFor(() => expect(api.reviewProof).toHaveBeenCalledWith('p1', false, undefined, 'Illisible'))
  })

  it('captures : V valide au montant lu', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([
      {
        id: 'p2',
        order_id: 'o2',
        number: 'MM-000002',
        method: 'orange_money',
        amount_fcfa: 3000,
        image_path: null,
        created_at: '2026-12-16T08:00:00Z',
        customer: 'Issa Kaboré',
        balance_fcfa: 3000,
      },
    ])
    api.reviewProof.mockResolvedValue({ receipt_number: 'REC-1' })
    wrap(<CapturesPage />)
    await screen.findByLabelText('Vérifier MM-000002')
    fireEvent.keyDown(window, { key: 'v' })
    await waitFor(() => expect(api.reviewProof).toHaveBeenCalledWith('p2', true, 3000, undefined))
  })

  it('captures : accès réservé', () => {
    wrap(<CapturesPage />)
    expect(screen.getByText(/Encaissements/)).toBeTruthy()
  })

  it('retours : refus seulement avec une raison', async () => {
    permissions.add('orders.manage')
    api.fetchOpenReturns.mockResolvedValue([
      {
        id: 'r1',
        order_id: 'o1',
        reason: 'size',
        wish: 'exchange',
        description: 'Trop petit',
        status: 'pending',
        staff_note: null,
        created_at: '2026-12-16T08:00:00Z',
        orders: { number: 'MM-000001' },
        customer_id: 'c1',
        customer_name: 'Zongo Awa',
      },
    ])
    api.decideReturn.mockResolvedValue(null)
    wrap(<ReturnsPage />)
    expect(await screen.findByText('Trop petit')).toBeTruthy()
    // Lot R1 : le nom du client (et non « Client »), cliquable pour l'aperçu.
    expect(screen.getByRole('button', { name: /Zongo Awa/ })).toBeTruthy()
    const refuse = screen.getByText('Refuser') as HTMLButtonElement
    expect(refuse.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText('Consigne MM-000001'), { target: { value: 'Article porté' } })
    fireEvent.click(refuse)
    await waitFor(() => expect(api.decideReturn).toHaveBeenCalledWith('r1', 'rejected', 'Article porté'))
  })

  it('bannières : création', async () => {
    permissions.add('catalog.manage')
    api.fetchBanners.mockResolvedValue([])
    api.saveBanner.mockResolvedValue(undefined)
    wrap(<BannersPage />)
    fireEvent.click(await screen.findByText('Nouvelle bannière'))
    fireEvent.change(screen.getByLabelText('Titre'), { target: { value: 'Soldes' } })
    fireEvent.click(screen.getByText('Enregistrer'))
    await waitFor(() => expect(api.saveBanner).toHaveBeenCalled())
    expect(api.saveBanner.mock.calls[0]?.[0]).toMatchObject({ title: 'Soldes', link_kind: 'promo', active: true })
  })
})
