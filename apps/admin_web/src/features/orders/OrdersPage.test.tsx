import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { type OrderDetail } from './ordersApi'
import { OrdersPage } from './OrdersPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  listOrders: vi.fn(),
  getOrder: vi.fn(),
  transitionOrder: vi.fn(),
  decideChange: vi.fn(),
  addNote: vi.fn(),
}))
vi.mock('./ordersApi', async (orig) => ({ ...(await orig<typeof import('./ordersApi')>()), ...api }))

const ID = '70000000-0000-4000-8000-000000000001'
const detail: OrderDetail = {
  id: ID,
  number: 'MM-000001',
  status: 'human_review',
  fulfillment: 'pickup',
  address: null,
  contact_phone: '+22670000001',
  note: null,
  items_total_fcfa: 6312,
  delivery_fee_fcfa: 0,
  total_fcfa: 6312,
  is_sample_pricing: true,
  created_at: '2026-12-15T09:30:00Z',
  pickup_place: null,
  items: [
    {
      id: '71000000-0000-4000-8000-000000000001',
      title: 'Maillot BF',
      product_name: 'T-shirt',
      quantity: 1,
      total_fcfa: 6312,
      techniques: { poitrine: 'dtf' },
      creation_version_id: 'cv1',
      version_no: 1,
      lines: [{ size: 'M', color_name: 'Noir', quantity: 1 }],
    },
  ],
  events: [{ to_status: 'received', comment: 'Commande reçue', created_at: '2026-12-15T09:30:00Z' }],
  change_requests: [
    {
      id: '72000000-0000-4000-8000-000000000001',
      message: 'Sans impression.',
      status: 'pending',
      price_delta_fcfa: -3312,
      proposed_version_no: 2,
      decision_note: null,
      created_at: '2026-12-15T10:00:00Z',
    },
  ],
  customer: { name: 'Awa Zongo', whatsapp: '+22670000001', email: 'awa@test.bf' },
  notes: [],
  transitions: [
    { to_status: 'correction_requested', requires_comment: true, blocked_reason: null },
    {
      to_status: 'approved',
      requires_comment: false,
      blocked_reason: 'Validation après revue humaine (module de revue, jalon 7).',
    },
    { to_status: 'cancelled', requires_comment: true, blocked_reason: null },
  ],
  can_decide_changes: true,
  paid_fcfa: 0,
  balance_fcfa: 18000,
  payments: [],
  proofs: [
    {
      id: 'pf1',
      method: 'orange_money',
      amount_fcfa: 6312,
      image_path: null,
      status: 'pending',
      reject_reason: null,
      created_at: '2026-12-15T11:00:00Z',
    },
  ],
  can_review_proofs: true,
  quick_messages: ['Votre article part en impression.'],
  step_messages: [],
}

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>
        <OrdersPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Commandes (lot 6.7)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listOrders.mockResolvedValue({
      items: [
        {
          id: ID,
          number: 'MM-000001',
          status: 'human_review',
          fulfillment: 'pickup',
          total_fcfa: 6312,
          created_at: '2026-12-15T09:30:00Z',
          is_sample_pricing: true,
          customer_name: 'Awa Zongo',
          articles: 1,
          pending_change: true,
        },
      ],
      counts: { human_review: 1 },
    })
    api.getOrder.mockResolvedValue(detail)
    api.transitionOrder.mockResolvedValue(undefined)
    api.decideChange.mockResolvedValue(undefined)
    api.addNote.mockResolvedValue(undefined)
  })

  it('réservé à orders.read', () => {
    renderPage()
    expect(screen.getByRole('status').textContent).toContain('Consulter les commandes')
  })

  it('liste, filtre par statut et recherche', async () => {
    permissions.add('orders.read')
    renderPage()
    expect(await screen.findByText('Awa Zongo')).toBeTruthy()
    expect(screen.getByText('Demande en attente')).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Statut'), { target: { value: 'human_review' } })
    await waitFor(() => expect(api.listOrders).toHaveBeenLastCalledWith('human_review', ''))
    fireEvent.change(screen.getByLabelText('Rechercher'), { target: { value: 'zongo' } })
    fireEvent.click(screen.getByRole('button', { name: 'Rechercher' }))
    await waitFor(() => expect(api.listOrders).toHaveBeenLastCalledWith('human_review', 'zongo'))
  })

  it('fiche : validation bloquée, correction et refus avec motif, note', async () => {
    permissions.add('orders.read')
    renderPage()
    fireEvent.click(await screen.findByText('Awa Zongo'))
    const panel = await screen.findByLabelText('Commande MM-000001')
    const p = within(panel)
    // Capture jointe à la commande : visible et à décider depuis la fiche.
    expect(p.getByText('Captures de paiement')).toBeTruthy()
    expect(p.getByRole('button', { name: 'Valider et émettre le reçu' })).toBeTruthy()
    // Message rapide : remplit le message pour le client.
    fireEvent.click(p.getByRole('button', { name: 'Votre article part en impression.' }))
    expect((p.getByLabelText(/Message pour le client/) as HTMLTextAreaElement).value).toBe(
      'Votre article part en impression.',
    )
    fireEvent.change(p.getByLabelText(/Message pour le client/), { target: { value: '' } })
    expect((p.getByRole('button', { name: 'Confirmer la commande' }) as HTMLButtonElement).disabled).toBe(true)
    expect((p.getByRole('button', { name: 'Demander une correction' }) as HTMLButtonElement).disabled).toBe(true)
    fireEvent.change(p.getByLabelText(/Message pour le client/), { target: { value: 'Image floue' } })
    fireEvent.click(p.getByRole('button', { name: 'Demander une correction' }))
    await waitFor(() =>
      expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'human_review', 'correction_requested', 'Image floue'),
    )

    fireEvent.change(p.getByLabelText(/Message pour le client/), { target: { value: 'Indisponible' } })
    fireEvent.click(p.getByRole('button', { name: 'Refuser (motif requis)' }))
    await waitFor(() =>
      expect(api.decideChange).toHaveBeenCalledWith('72000000-0000-4000-8000-000000000001', false, 'Indisponible'),
    )

    fireEvent.change(p.getByLabelText('Nouvelle note'), { target: { value: 'Rappeler demain' } })
    fireEvent.click(p.getByRole('button', { name: 'Ajouter la note' }))
    await waitFor(() => expect(api.addNote).toHaveBeenCalledWith(ID, 'Rappeler demain'))
  })
})
