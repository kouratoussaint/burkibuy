import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { detail, ID } from './fixtures'
import { OrdersPage } from './OrdersPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  listOrders: vi.fn(),
  getOrder: vi.fn(),
  transitionOrder: vi.fn(),
  fetchOrderShops: vi.fn(),
  getOrderGroup: vi.fn(),
  remindSeller: vi.fn(),
  remindPayment: vi.fn(),
}))
vi.mock('./ordersApi', async (orig) => ({ ...(await orig<typeof import('./ordersApi')>()), ...api }))
const v2 = vi.hoisted(() => ({ fetchOverview: vi.fn(), reviewProof: vi.fn() }))
vi.mock('../v2/v2Api', async (orig) => ({ ...(await orig<typeof import('../v2/v2Api')>()), ...v2 }))
const deliveries = vi.hoisted(() => ({ listCouriers: vi.fn(), setDelivery: vi.fn() }))
vi.mock('../deliveries/deliveriesApi', async (orig) => ({
  ...(await orig<typeof import('../deliveries/deliveriesApi')>()),
  ...deliveries,
}))

const ID2 = '70000000-0000-4000-8000-000000000002'
const ALL = { from: '', to: '' }
/** Ouvre l'aperçu par-dessus la liste. */
const open = async (number: string) => fireEvent.click(await screen.findByRole('button', { name: new RegExp(`^${number}`) }))
const row = (over: Record<string, unknown>) => ({
  id: ID,
  number: 'BB-000001',
  status: 'received',
  fulfillment: 'delivery',
  total_fcfa: 9000,
  created_at: '2026-12-15T09:30:00Z',
  is_sample_pricing: false,
  customer_name: 'Awa Zongo',
  articles: 2,
  pending_change: false,
  city: 'Ouagadougou',
  thumbs: [],
  paid_fcfa: 0,
  pay_method: 'orange_money',
  proof_pending: true,
  shop_name: null,
  handed_by: 'platform',
  late: false,
  parts: 1,
  ...over,
})

function renderPage(url = '/commandes') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <OrdersPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Commandes v3 : liste et aperçu', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listOrders.mockResolvedValue({
      items: [
        row({}),
        row({
          id: ID2,
          number: 'BB-000002',
          customer_name: 'Issa Kaboré',
          status: 'delivered',
          proof_pending: false,
          paid_fcfa: 9000,
          pay_method: 'cash',
          fulfillment: 'pickup',
        }),
      ],
      counts: { received: 1, delivered: 1 },
      late: 0,
    })
    api.fetchOrderShops.mockResolvedValue([{ id: 's0', name: 'BurkiBuy' }])
    api.remindSeller.mockResolvedValue(undefined)
    api.getOrder.mockResolvedValue({
      ...detail,
      status: 'received',
      transitions: [
        { to_status: 'approved', requires_comment: false, blocked_reason: null },
        { to_status: 'cancelled', requires_comment: true, blocked_reason: null },
      ],
    })
    api.transitionOrder.mockResolvedValue(undefined)
    v2.fetchOverview.mockResolvedValue({ proofs: 1 })
    v2.reviewProof.mockResolvedValue({ receipt_number: 'R-0007' })
  })

  it('lot C1 : commande qui attend le paiement du client, onglet à part, rappel au client, pas d’action de vendeur', async () => {
    permissions.add('orders.read')
    permissions.add('orders.manage')
    api.listOrders.mockResolvedValue({
      items: [
        row({ awaiting_payment: true, proof_pending: false, shop_name: 'Awa Mode', handed_by: 'seller' }),
        row({ id: ID2, number: 'BB-000002', customer_name: 'Issa Kaboré', proof_pending: false }),
      ],
      counts: { received: 2 },
      late: 0,
      awaiting: 1,
    })
    api.getOrder.mockResolvedValue({
      ...detail,
      status: 'received',
      awaiting_payment: true,
      can_remind_payment: true,
      proofs: [],
      shop: { id: 's1', name: 'Awa Mode', is_platform: false },
      transitions: [{ to_status: 'approved', requires_comment: false, blocked_reason: null }],
    })
    api.remindPayment.mockResolvedValue(undefined)
    renderPage('/commandes?onglet=awaiting')
    const list = await screen.findByRole('group', { name: 'Commandes' })
    expect(await within(list).findByText('Awa Zongo')).toBeTruthy()
    expect(within(list).queryByText('Issa Kaboré')).toBeNull()
    expect(within(list).getByText('À payer d’abord')).toBeTruthy()
    expect(within(list).getByText('Attend le paiement')).toBeTruthy()
    expect(screen.getByRole('button', { name: /Attendent le paiement\s*1/ })).toBeTruthy()
    expect(screen.getByRole('button', { name: /Reçues\s*1/ })).toBeTruthy()
    await open('BB-000001')
    expect(await screen.findByText(/En attente du paiement du client/)).toBeTruthy()
    expect(screen.queryByRole('button', { name: /Confirmer/ })).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: /Rappeler au client de payer/ }))
    await waitFor(() => expect(api.remindPayment).toHaveBeenCalledWith(ID))
    expect(screen.getByText('Aucune capture reçue')).toBeTruthy()
  })

  it('lot C1 : une liste qui ne se charge pas affiche « Réessayer », jamais le texte du programme', async () => {
    permissions.add('orders.read')
    api.listOrders.mockRejectedValue(new Error('[{"expected":"boolean","code":"invalid_type"}]'))
    renderPage()
    expect(await screen.findByText('Impossible d’afficher les commandes')).toBeTruthy()
    expect(screen.queryByText(/expected/)).toBeNull()
    expect(screen.getByRole('button', { name: /Réessayer/ })).toBeTruthy()
  })

  it('réservé à orders.read', () => {
    renderPage()
    expect(screen.getByRole('status').textContent).toContain('Consulter les commandes')
  })

  it('onglets à compteurs, paiement et étape lisibles, recherche', async () => {
    permissions.add('orders.read')
    renderPage()
    const list = await screen.findByRole('group', { name: 'Commandes' })
    expect(await within(list).findByText('Awa Zongo')).toBeTruthy()
    expect(within(list).getByText('Capture à vérifier')).toBeTruthy()
    expect(within(list).getByText('Payé')).toBeTruthy()
    expect(within(list).getByText('Ouagadougou')).toBeTruthy()
    expect(screen.getByRole('button', { name: /Toutes\s*2/ })).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Captures/ }))
    expect(within(list).queryByText('Issa Kaboré')).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: /Terminées/ }))
    expect(within(list).getByText('Issa Kaboré')).toBeTruthy()
    expect(within(list).queryByText('Awa Zongo')).toBeNull()
    fireEvent.change(screen.getByLabelText('Rechercher'), { target: { value: 'zongo' } })
    await waitFor(() => expect(api.listOrders).toHaveBeenLastCalledWith(null, 'zongo', 200, null, false, ALL))
  })

  it('reprend la recherche globale (?q=)', async () => {
    permissions.add('orders.read')
    renderPage('/commandes?q=BB-0001')
    await waitFor(() => expect(api.listOrders).toHaveBeenCalledWith(null, 'BB-0001', 200, null, false, ALL))
    expect((screen.getByLabelText('Rechercher') as HTMLInputElement).value).toBe('BB-0001')
  })

  it('aperçu : valide la capture et confirme sans quitter la liste', async () => {
    permissions.add('orders.read')
    renderPage()
    await open('BB-000001')
    const preview = await screen.findByLabelText('Aperçu de BB-000001')
    const p = within(preview)
    expect(p.getByText('Capture reçue')).toBeTruthy()
    fireEvent.click(p.getByRole('button', { name: /Valider 6/ }))
    await waitFor(() => expect(v2.reviewProof).toHaveBeenCalledWith('pf1', true, 6312, undefined))
    expect(await screen.findByText('Paiement enregistré : reçu R-0007.')).toBeTruthy()
    fireEvent.click(p.getByRole('button', { name: 'Confirmer la commande' }))
    await waitFor(() => expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'received', 'approved', null))
    expect(p.getByRole('link', { name: /Ouvrir/ }).getAttribute('href')).toBe(`/commandes/${ID}`)
  })

  it('actions groupées : confirme les commandes reçues sélectionnées', async () => {
    permissions.add('orders.read')
    permissions.add('orders.manage')
    renderPage()
    fireEvent.click(await screen.findByLabelText('Sélectionner BB-000001'))
    const bar = screen.getByRole('region', { name: 'Actions sur la sélection' })
    expect(within(bar).getByText('1 commande, 9 000 F')).toBeTruthy()
    fireEvent.click(within(bar).getByRole('button', { name: /Confirmer/ }))
    await waitFor(() => expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'received', 'approved', null))
    expect(await screen.findByText('1 commande confirmée.')).toBeTruthy()
  })

  it('vendeur en retard : filtre, relance, confirmation et annulation de sa part', async () => {
    permissions.add('orders.read')
    api.fetchOrderShops.mockResolvedValue([
      { id: 's0', name: 'BurkiBuy' },
      { id: 's1', name: 'Awa Mode' },
    ])
    api.listOrders.mockResolvedValue({
      items: [row({ number: 'BB-000123-2', shop_name: 'Awa Mode', handed_by: 'seller', late: true, parts: 2, proof_pending: false })],
      counts: { received: 1 },
      late: 1,
    })
    const shop = { id: 's1', name: 'Awa Mode', city: 'Bobo-Dioulasso', is_platform: false }
    const part = {
      id: ID,
      number: 'BB-000123-2',
      status: 'received',
      fulfillment: 'delivery',
      handed_by: 'seller',
      created_at: new Date(Date.now() - 370 * 60_000).toISOString(),
      items_total_fcfa: 18000,
      delivery_fee_fcfa: 1000,
      paid_fcfa: 0,
      late: true,
      reminded_at: null,
      shop,
      items: [{ name: 'Robe', quantity: 1, total_fcfa: 18000 }],
      steps: {},
    }
    api.getOrder.mockResolvedValue({
      ...detail,
      status: 'received',
      shop,
      parts: 2,
      transitions: [{ to_status: 'approved', requires_comment: false, blocked_reason: null }],
    })
    api.getOrderGroup.mockResolvedValue({
      number: 'BB-000123',
      customer: 'Awa Zongo',
      total_fcfa: 32500,
      can_manage: true,
      can_cancel: true,
      parts: [
        { ...part, id: ID2, number: 'BB-000123-1', status: 'out_for_delivery', late: false, shop: { ...shop, id: 's2', name: 'Faso Électro' } },
        part,
      ],
    })
    renderPage('/commandes?onglet=late')
    await open('BB-000123-2')
    const card = await screen.findByRole('article', { name: 'Awa Mode, BB-000123-2' })
    expect(api.listOrders).toHaveBeenCalledWith(null, '', 200, null, true, ALL)
    expect(screen.getByRole('button', { name: /En retard\s*1/ })).toBeTruthy()
    expect(screen.getAllByRole('article')[0]).toBe(card)
    expect(within(card).getByText(/Pas confirmée depuis 6 h 10/)).toBeTruthy()
    expect(screen.queryByRole('button', { name: 'Confirmer la commande' })).toBeNull()
    fireEvent.click(within(card).getByRole('button', { name: 'Relancer' }))
    await waitFor(() => expect(api.remindSeller).toHaveBeenCalledWith(ID))
    expect(await screen.findByText('Rappel envoyé à Awa Mode.')).toBeTruthy()
    fireEvent.click(within(card).getByRole('button', { name: 'Confirmer à sa place' }))
    await waitFor(() => expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'received', 'approved', null))
    fireEvent.click(within(card).getByRole('button', { name: 'Annuler cette partie' }))
    const cancel = within(card).getByRole('button', { name: 'Annuler cette partie' })
    expect((cancel as HTMLButtonElement).disabled).toBe(true)
    fireEvent.change(within(card).getByLabelText('Motif (envoyé au client)'), { target: { value: 'Ne répond pas' } })
    fireEvent.click(cancel)
    await waitFor(() => expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'received', 'cancelled', 'Ne répond pas'))
    fireEvent.keyDown(window, { key: 'Escape' })
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
    fireEvent.click(screen.getByRole('button', { name: /Filtres/ }))
    fireEvent.click(screen.getByRole('checkbox', { name: /^Awa Mode/ }))
    await waitFor(() => expect(api.listOrders).toHaveBeenLastCalledWith(null, '', 200, 's1', true, ALL))
  })

  it('lot 2 : groupes par boutique, tri, filtre par ville, ligne imprimée', async () => {
    permissions.add('orders.read')
    api.listOrders.mockResolvedValue({
      items: [
        row({ shop_id: 's0', total_fcfa: 5000, phone: '+22670000001' }),
        row({ id: ID2, number: 'BB-000002', customer_name: 'Issa Kaboré', city: 'Koudougou', shop_id: 's1', shop_name: 'Awa Mode' }),
      ],
      counts: { received: 2 },
      late: 0,
    })
    renderPage()
    const shop = within(await screen.findByRole('region', { name: 'Awa Mode' }))
    expect(shop.getByText('1 à confirmer')).toBeTruthy()
    expect(screen.getByText('2 commandes, 14 000 F')).toBeTruthy()
    fireEvent.click(shop.getByRole('button', { name: /^Awa Mode/ }))
    expect(shop.queryByText('Issa Kaboré')).toBeNull()
    expect(screen.getByRole('link', { name: 'Écrire au client BB-000001' }).getAttribute('href')).toBe('https://wa.me/22670000001')
    fireEvent.change(screen.getByLabelText('Regrouper'), { target: { value: 'none' } })
    fireEvent.change(screen.getByLabelText('Trier'), { target: { value: 'amount' } })
    const list = screen.getByRole('list', { name: 'Commandes' })
    expect(within(list).getAllByRole('listitem')[0]!.textContent).toContain('BB-000002')
    fireEvent.click(screen.getByRole('button', { name: /Filtres/ }))
    fireEvent.click(screen.getByLabelText(/^Koudougou/))
    expect(within(list).queryByText('Awa Zongo')).toBeNull()
    expect(screen.getByRole('button', { name: 'Voir 1 commande' })).toBeTruthy()
  })

  it('↓ passe à la commande suivante', async () => {
    permissions.add('orders.read')
    renderPage()
    await open('BB-000001')
    await screen.findByLabelText('Aperçu de BB-000001')
    fireEvent.keyDown(window, { key: 'ArrowDown' })
    await waitFor(() => expect(api.getOrder).toHaveBeenCalledWith(ID2))
  })
})
