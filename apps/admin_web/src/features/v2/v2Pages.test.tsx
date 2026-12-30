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
  fetchProofList: vi.fn(),
  fetchSearchTrends: vi.fn(),
  setSearchTermHidden: vi.fn(),
  reviewProof: vi.fn(),
  proofUrl: vi.fn(),
  fetchReturns: vi.fn(),
  finishReturn: vi.fn(),
  decideReturn: vi.fn(),
  fetchBanners: vi.fn(),
  saveBanner: vi.fn(),
  deleteBanner: vi.fn(),
  uploadBannerImage: vi.fn(),
}))
vi.mock('../../site/api', async (orig) => ({ ...(await orig<object>()), search: async () => ({ items: [], total: 0, size: 30 }) }))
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
    api.fetchProofList.mockResolvedValue({ counts: { all: 0, pending: 0, validated: 0, rejected: 0 }, items: [] })
    api.fetchSearchTrends.mockResolvedValue({ terms: [], hidden: [] })
  })

  it('captures : toutes les captures, avec client, commande, date et heure (correction du 19/12/2026)', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([])
    api.proofUrl.mockResolvedValue('https://exemple.test/capture.jpg')
    const base = {
      order_id: 'o2',
      number: 'BB-000002',
      method: 'moov_money' as const,
      amount_fcfa: 5000,
      customer: 'Zongo Awa',
      customer_id: 'c2',
      balance_fcfa: 0,
    }
    api.fetchProofList.mockImplementation(async (status: string | null) => ({
      counts: { all: 2, pending: 0, validated: 1, rejected: 1 },
      items:
        status === 'pending'
          ? []
          : [
              {
                ...base,
                id: 'p2',
                status: 'validated',
                image_path: 'o2/p2.jpg',
                created_at: new Date(2026, 11, 18, 9, 5).toISOString(),
                reviewed_at: new Date(2026, 11, 18, 10, 30).toISOString(),
                reviewed_by: 'Ouédraogo Ali',
                receipt_number: 'REC-000009',
                validated_fcfa: 5000,
                reject_reason: null,
              },
              {
                ...base,
                id: 'p3',
                status: 'rejected',
                image_path: null,
                created_at: new Date(2026, 11, 17, 8, 0).toISOString(),
                reviewed_at: new Date(2026, 11, 17, 8, 45).toISOString(),
                reviewed_by: 'Ouédraogo Ali',
                receipt_number: null,
                validated_fcfa: null,
                reject_reason: 'Montant illisible',
              },
            ],
    }))
    wrap(<CapturesPage />)
    expect(await screen.findByRole('tab', { name: /Toutes/, selected: true })).toBeTruthy()
    expect(await screen.findByText('18/12/2026 à 09:05')).toBeTruthy()
    expect(api.fetchProofList).toHaveBeenCalledWith(null)
    expect(screen.getAllByRole('button', { name: /Zongo Awa/ }).length).toBe(2)
    expect(screen.getByText(/Validée le 18\/12\/2026 à 10:30 par Ouédraogo Ali · reçu REC-000009/)).toBeTruthy()
    expect(screen.getByText(/Montant illisible/)).toBeTruthy()
    expect(screen.getByText('Capture effacée')).toBeTruthy()
    fireEvent.click(screen.getByRole('tab', { name: /À vérifier/ }))
    expect(await screen.findByText('Aucune capture à vérifier. Les nouvelles arrivent ici et dans le compteur du menu.')).toBeTruthy()
    fireEvent.click(screen.getByRole('tab', { name: /Toutes/ }))
    fireEvent.click(await screen.findByRole('button', { name: 'Voir la capture' }))
    expect(await screen.findByRole('dialog')).toBeTruthy()
    fireEvent.click(screen.getByRole('tab', { name: /Refusées/ }))
    await waitFor(() => expect(api.fetchProofList).toHaveBeenCalledWith('rejected'))
  })

  it('captures : validation au montant constaté', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([
      {
        id: 'p1',
        order_id: 'o1',
        number: 'BB-000001',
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
    const station = await screen.findByLabelText('Vérifier BB-000001')
    expect(screen.getByRole('list', { name: 'Captures à vérifier' }).textContent).toContain('Awa Zongo')
    expect(station.textContent).toContain('Reste attendu')
    fireEvent.change(screen.getByLabelText(/Montant lu sur la capture/), { target: { value: '5 000' } })
    fireEvent.click(screen.getByRole('button', { name: /Valider et envoyer le reçu/ }))
    await waitFor(() => expect(api.reviewProof).toHaveBeenCalledWith('p1', true, 5000, undefined, undefined))
    expect(await screen.findByText('BB-000001 : paiement enregistré, reçu REC-000009.')).toBeTruthy()
  })

  it('captures : touche R pour refuser avec un motif, V pour valider', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([
      {
        id: 'p1',
        order_id: 'o1',
        number: 'BB-000001',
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
    await screen.findByLabelText('Vérifier BB-000001')
    expect(screen.getByText('Solde exact')).toBeTruthy()
    fireEvent.keyDown(window, { key: 'r' })
    const refuse = screen.getByRole('button', { name: 'Refuser la capture' }) as HTMLButtonElement
    expect(refuse.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText(/Motif du refus/), { target: { value: 'Illisible' } })
    fireEvent.click(refuse)
    await waitFor(() => expect(api.reviewProof).toHaveBeenCalledWith('p1', false, undefined, 'Illisible', undefined))
  })

  it('captures : V valide au montant lu', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([
      {
        id: 'p2',
        order_id: 'o2',
        number: 'BB-000002',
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
    await screen.findByLabelText('Vérifier BB-000002')
    fireEvent.keyDown(window, { key: 'v' })
    await waitFor(() => expect(api.reviewProof).toHaveBeenCalledWith('p2', true, 3000, undefined, undefined))
  })

  it('captures : une capture commune se valide en cochant des parties dont la somme égale le montant (B79)', async () => {
    permissions.add('payments.record')
    api.fetchPendingProofs.mockResolvedValue([
      {
        id: 'p3',
        order_id: 'o3',
        number: 'BB-000003',
        method: 'orange_money',
        amount_fcfa: 19000,
        image_path: null,
        created_at: '2026-12-29T08:00:00Z',
        customer: 'Awa Zongo',
        balance_fcfa: 31000,
        group_wide: true,
        parts: [
          { id: 'a', number: 'BB-000003-1', shop: 'Awa Mode', due_fcfa: 19000, awaiting_payment: true, cod_enabled: false, intended: true },
          { id: 'b', number: 'BB-000003-2', shop: 'BurkiBuy', due_fcfa: 12000, awaiting_payment: false, cod_enabled: true, intended: false },
        ],
      },
    ])
    api.reviewProof.mockResolvedValue({ receipt_number: 'REC-2' })
    wrap(<CapturesPage />)
    await screen.findByLabelText('Vérifier BB-000003')
    const ok = screen.getByRole('button', { name: /Valider et envoyer le reçu/ }) as HTMLButtonElement
    expect(ok.disabled).toBe(false)
    fireEvent.click(screen.getByTestId('proof-part-BB-000003-2'))
    expect(ok.disabled).toBe(true)
    expect(screen.getByTestId('proof-parts-sum').textContent).toContain('différent du montant lu')
    fireEvent.click(screen.getByTestId('proof-part-BB-000003-2'))
    fireEvent.click(ok)
    await waitFor(() => expect(api.reviewProof).toHaveBeenCalledWith('p3', true, 19000, undefined, ['a']))
  })

  it('captures : accès réservé', () => {
    wrap(<CapturesPage />)
    expect(screen.getByText(/Encaissements/)).toBeTruthy()
  })

  it('retours : trancher demande un motif, rembourser termine', async () => {
    permissions.add('orders.manage')
    const r = {
      id: 'r1', order_id: 'o1', order_item_id: 'i1', order_number: 'BB-000001', stage: 'team', reason: 'size', wish: 'refund', created_at: '2026-12-16T08:00:00Z', due_at: null, why: 'contest',
      contest_until: null, decided_at: null, decided_by: null, note: null, received_at: null, closed_at: null, refund_fcfa: 18000, refund_by: 'team', refund_ref: null, delivered_at: null, client_pays: true,
      shop: { id: 's1', name: 'Awa Mode', city: 'Bobo-Dioulasso', is_platform: false }, item: { name: 'Robe', quantity: 1, total_fcfa: 18000, thumb: null, options: null },
      customer: 'Zongo Awa', customer_id: 'c1', phone: '+22670000003', thread: [{ author: 'client', body: 'Trop petit', photo: null, at: '2026-12-16T08:00:00Z' }],
    }
    const list = (stage: string) => ({ seller_hours: 48, counts: { to_decide: 1, at_shops: 0, to_finish: 1, done: 0 }, items: [{ ...r, stage }] })
    api.fetchReturns.mockImplementation(async (tab: string) => list(tab === 'to_finish' ? 'to_refund' : 'team'))
    api.decideReturn.mockResolvedValue(null)
    api.finishReturn.mockResolvedValue(null)
    wrap(<ReturnsPage />)
    fireEvent.click(await screen.findByRole('button', { name: 'Voir Robe' }))
    expect(await screen.findByText(/Trop petit/)).toBeTruthy()
    expect(screen.getByText('Le client conteste')).toBeTruthy()
    // Lot R1 : le nom du client (et non « Client »), cliquable pour l'aperçu.
    expect(screen.getAllByRole('button', { name: /Zongo Awa/ })).toHaveLength(2)
    const refuse = screen.getByText('Refuser le retour') as HTMLButtonElement
    expect(refuse.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText('Motif envoyé aux deux'), { target: { value: 'Article porté' } })
    fireEvent.click(refuse)
    await waitFor(() => expect(api.decideReturn).toHaveBeenCalledWith('r1', 'rejected', 'Article porté'))
    fireEvent.click(screen.getByRole('button', { name: /À rembourser/ }))
    fireEvent.click(await screen.findByRole('button', { name: 'Voir Robe' }))
    fireEvent.click(await screen.findByRole('button', { name: /Client remboursé de/ }))
    await waitFor(() => expect(api.finishReturn).toHaveBeenCalledWith('r1', 'refunded', ''))
  })

  it('bannières : à partir d’une image, ou d’un des huit modèles (lot 4)', async () => {
    permissions.add('catalog.manage')
    api.fetchBanners.mockResolvedValue([])
    api.saveBanner.mockResolvedValue(undefined)
    wrap(<BannersPage />)
    fireEvent.click(await screen.findByText('Nouvelle bannière'))
    expect(screen.getAllByRole('button', { name: /^Modèle / })).toHaveLength(8)
    fireEvent.click(screen.getByRole('button', { name: 'Modèle Livraison' }))
    fireEvent.click(screen.getByRole('button', { name: 'Mettre en ligne' }))
    await waitFor(() => expect(api.saveBanner).toHaveBeenCalled())
    // Titre et fond gardés pour les anciennes versions de l'application.
    expect(api.saveBanner.mock.calls[0]?.[0]).toMatchObject({ title: 'Livré vite chez vous', background: '#DBEAFE', link_kind: 'newest', design: { template: 'delivery', button: 'Commander' } })
    fireEvent.click(await screen.findByText('Nouvelle bannière'))
    fireEvent.click(screen.getByText('Partir d’une image'))
    fireEvent.change(await screen.findByLabelText('Titre'), { target: { value: 'Soldes' } })
    fireEvent.click(screen.getByText('Enregistrer'))
    await waitFor(() => expect(api.saveBanner).toHaveBeenCalledTimes(2))
    expect(api.saveBanner.mock.calls[1]?.[0]).toMatchObject({ title: 'Soldes', link_kind: 'promo', active: true, design: null })
  })

  it('recherches tendance : masquer un mot et l’afficher à nouveau (lot S1)', async () => {
    permissions.add('catalog.manage')
    api.fetchBanners.mockResolvedValue([])
    api.setSearchTermHidden.mockResolvedValue(null)
    api.fetchSearchTrends.mockResolvedValue({
      terms: [
        { term: 't-shirt', hits: 5, shown: true },
        { term: 'casquette', hits: 1, shown: false },
      ],
      hidden: [{ term: 'insulte', hidden_at: new Date(2026, 11, 19, 20, 30).toISOString(), hidden_by: 'Ouédraogo Ali' }],
    })
    wrap(<BannersPage />)
    expect(await screen.findByText('t-shirt')).toBeTruthy()
    expect(screen.getByText('5 appareils · proposé sur l’accueil')).toBeTruthy()
    expect(screen.getByText('Masqué le 19/12/2026 à 20:30 par Ouédraogo Ali')).toBeTruthy()
    fireEvent.click(screen.getAllByRole('button', { name: 'Masquer ce mot' })[0]!)
    await waitFor(() => expect(api.setSearchTermHidden).toHaveBeenCalledWith('t-shirt', true))
    fireEvent.click(screen.getByRole('button', { name: 'Afficher à nouveau' }))
    await waitFor(() => expect(api.setSearchTermHidden).toHaveBeenCalledWith('insulte', false))
  })
})
