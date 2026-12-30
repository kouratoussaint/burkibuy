import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import type { ReactNode } from 'react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { lineLabel, localPhone, type Payout, type PayoutDetail, type PayoutList, type ShopFigures, timeLeft } from './payoutsApi'
import { PayoutsPage } from './PayoutsPage'
import { ShopFiguresPage } from './ShopFiguresPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  fetchPayouts: vi.fn(),
  fetchPayout: vi.fn(),
  payPayout: vi.fn(),
  refusePayout: vi.fn(),
  decideSettlement: vi.fn(),
  captureUrl: vi.fn(),
  fetchShopFigures: vi.fn(),
}))
vi.mock('./payoutsApi', async (orig) => ({ ...(await orig<typeof import('./payoutsApi')>()), ...api }))
const openShopDocument = vi.hoisted(() => vi.fn())
vi.mock('./shopsApi', async (orig) => ({ ...(await orig<typeof import('./shopsApi')>()), openShopDocument }))

function wrap(node: ReactNode) {
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter>{node}</MemoryRouter>
    </QueryClientProvider>,
  )
}
const payout: Payout = {
  id: 'p1',
  number: 'VR-000001',
  amount_fcfa: 42850,
  method: 'orange_money',
  phone: '+22670000001',
  holder: 'Ouédraogo Awa',
  status: 'requested',
  requested_at: new Date(2026, 11, 25, 15, 20).toISOString(),
  due_at: new Date(Date.now() + 130 * 60_000 + 30_000).toISOString(),
  decided_at: null,
  reference: null,
  reason: null,
  shop: { id: 's1', name: 'Awa Mode', city: 'Bobo-Dioulasso', seller_type: 'individual' },
}
const detail: PayoutDetail = {
  ...payout,
  lines: [
    { kind: 'order', order_number: 'BB-000112', order_id: 'o1', amount_fcfa: 43750, cash: false },
    { kind: 'order', order_number: 'BB-000123-2', order_id: 'o2', amount_fcfa: -900, cash: true },
  ],
  carried_fcfa: 0,
  left_fcfa: 0,
  proof_path: null,
  decided_by: null,
  own_shop: false,
  can_verify: true,
  identity: [{ id: 'd1', kind: 'id_front' }],
}
const list: PayoutList = {
  counts: { requested: 1, paid: 9 },
  due_fcfa: 42850,
  delay_hours: 24,
  debt_limit_fcfa: 10000,
  items: [payout],
  debtors: [{ id: 's3', name: 'Shop Tech', city: 'Ouagadougou', debt_fcfa: 12000, blocked: true, warned: true }],
  settlements: [
    { id: 'r1', shop: { id: 's3', name: 'Shop Tech' }, method: 'moov_money', amount_fcfa: 12000, image_path: 's3/a.jpg', created_at: payout.requested_at },
  ],
}

beforeEach(() => {
  permissions.clear()
  vi.clearAllMocks()
  api.fetchPayouts.mockResolvedValue(list)
  api.fetchPayout.mockResolvedValue(detail)
  api.captureUrl.mockResolvedValue('https://exemple.test/a.jpg')
  openShopDocument.mockResolvedValue('https://exemple.test/id.jpg')
  for (const f of ['payPayout', 'refusePayout', 'decideSettlement'] as const) api[f].mockResolvedValue(undefined)
})

describe('argent des vendeurs', () => {
  it('formats : numéro, temps restant, origine', () => {
    const now = Date.UTC(2026, 11, 25, 12)
    const at = (min: number) => new Date(now + min * 60_000).toISOString()
    expect(localPhone('+22670000001')).toBe('70 00 00 01')
    expect(timeLeft(at(130), now)).toEqual({ label: '2 h 10', tone: 'warn' })
    expect(timeLeft(at(1426), now)).toEqual({ label: '23 h 46', tone: 'ok' })
    expect(timeLeft(at(-1), now)).toEqual({ label: 'En retard', tone: 'bad' })
    expect(lineLabel(detail.lines[1]!)).toBe('Commission sur espèces, BB-000123-2')
  })

  it('sans le droit : rien n’est demandé', () => {
    wrap(<PayoutsPage />)
    expect(screen.getByText(/Envoyer les retraits des vendeurs/)).toBeInTheDocument()
    expect(api.fetchPayouts).not.toHaveBeenCalled()
  })

  it('verse : la fiche ne s’ouvre qu’au clic, la référence est obligatoire', async () => {
    permissions.add('shops.payouts')
    wrap(<PayoutsPage />)
    const row = await screen.findByRole('button', { name: 'Valider le paiement' })
    expect(screen.getByRole('region', { name: 'Awa Mode' })).toBeInTheDocument()
    expect(screen.getByText('2 h 10')).toBeInTheDocument()
    expect(api.fetchPayout).not.toHaveBeenCalled()
    fireEvent.click(row)
    const pay = await screen.findByRole('button', { name: 'C’est envoyé' })
    expect(pay).toBeDisabled()
    fireEvent.click(screen.getByRole('button', { name: 'Recto' }))
    await waitFor(() => expect(openShopDocument).toHaveBeenCalledWith('d1'))
    fireEvent.change(screen.getByLabelText('Référence de la transaction'), { target: { value: ' CI261225.1540 ' } })
    fireEvent.click(pay)
    await waitFor(() => expect(api.payPayout).toHaveBeenCalledWith(detail, 'CI261225.1540', null))
    expect(await screen.findByText(/envoyés à « Awa Mode »/)).toBeInTheDocument()
  })

  it('refuse avec un motif et montre l’erreur du serveur', async () => {
    permissions.add('shops.payouts')
    api.refusePayout.mockRejectedValue(new Error('Cette demande est déjà traitée.'))
    wrap(<PayoutsPage />)
    fireEvent.click(await screen.findByRole('button', { name: 'Valider le paiement' }))
    fireEvent.click(await screen.findByRole('button', { name: 'Refuser' }))
    expect(screen.getByRole('button', { name: 'Confirmer le refus' })).toBeDisabled()
    fireEvent.change(screen.getByLabelText(/Motif du refus/), { target: { value: 'Autre nom' } })
    fireEvent.click(screen.getByRole('button', { name: 'Confirmer le refus' }))
    await waitFor(() => expect(api.refusePayout).toHaveBeenCalledWith('p1', 'Autre nom'))
    expect(await screen.findByText('Cette demande est déjà traitée.')).toBeInTheDocument()
  })

  it('vérifie un règlement, montant corrigé', async () => {
    permissions.add('shops.payouts')
    wrap(<PayoutsPage />)
    fireEvent.click(await screen.findAllByRole('button', { name: 'Shop Tech' }).then((l) => l.find((b) => !b.dataset.testid)!))
    fireEvent.change(await screen.findByLabelText('Montant reçu'), { target: { value: '11 000' } })
    fireEvent.click(screen.getByRole('button', { name: 'Argent reçu' }))
    await waitFor(() => expect(api.decideSettlement).toHaveBeenCalledWith('r1', true, 11000, null))
  })

  it('sa propre boutique : pas de bouton', async () => {
    permissions.add('shops.payouts')
    api.fetchPayout.mockResolvedValue({ ...detail, own_shop: true })
    wrap(<PayoutsPage />)
    fireEvent.click(await screen.findByRole('button', { name: 'Valider le paiement' }))
    expect(await screen.findByText(/C’est votre boutique/)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'C’est envoyé' })).toBeNull()
  })

  it('chiffres par boutique : totaux, états, période', async () => {
    permissions.add('stats.finance')
    const base = { is_platform: false, blocked: false, warned: false, status: 'open' as const, orders: 1, available_fcfa: 0, pending_fcfa: 0, debt_fcfa: 0 }
    const figures: ShopFigures = {
      items: [
        { ...base, id: 's3', name: 'Shop Tech', city: 'Ouagadougou', status: 'suspended', blocked: true, warned: true, sales_fcfa: 240000, commission_fcfa: 12000, debt_fcfa: 12000 },
        { ...base, id: 's0', name: 'BurkiBuy', city: 'Ouagadougou', is_platform: true, sales_fcfa: 8500, commission_fcfa: 0 },
      ],
      sales_fcfa: 248500,
      seller_sales_fcfa: 240000,
      commission_fcfa: 12000,
      available_fcfa: 0,
      pending_fcfa: 0,
      debt_fcfa: 12000,
      debtors: 1,
      requested_fcfa: 0,
      requested: 0,
    }
    api.fetchShopFigures.mockResolvedValue(figures)
    wrap(<ShopFiguresPage />)
    const row = (await screen.findByRole('rowheader', { name: /Shop Tech/ })).closest('tr')!
    expect(within(row).getByText('Bloquée')).toBeInTheDocument()
    expect(screen.getByText('248 500 F')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Mois dernier' }))
    await waitFor(() => expect(api.fetchShopFigures).toHaveBeenCalledTimes(2))
  })
})
