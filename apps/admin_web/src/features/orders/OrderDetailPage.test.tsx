import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { detail, ID } from './fixtures'
import { OrderDetailPage } from './OrderDetailPage'
import { orderSteps } from './ordersApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  getOrder: vi.fn(),
  transitionOrder: vi.fn(),
  decideChange: vi.fn(),
  addNote: vi.fn(),
  updateOrder: vi.fn(),
}))
vi.mock('./ordersApi', async (orig) => ({ ...(await orig<typeof import('./ordersApi')>()), ...api }))
const v2 = vi.hoisted(() => ({ reviewProof: vi.fn(), proofUrl: vi.fn() }))
vi.mock('../v2/v2Api', async (orig) => ({ ...(await orig<typeof import('../v2/v2Api')>()), ...v2 }))

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[`/commandes/${ID}`]}>
        <Routes>
          <Route path="/commandes/:id" element={<OrderDetailPage />} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Fiche commande v3', () => {
  beforeEach(() => {
    permissions.clear()
    permissions.add('orders.read')
    vi.clearAllMocks()
    api.getOrder.mockResolvedValue(detail)
    api.transitionOrder.mockResolvedValue(undefined)
    api.decideChange.mockResolvedValue(undefined)
    api.addNote.mockResolvedValue(undefined)
    v2.reviewProof.mockResolvedValue({ receipt_number: 'R-0001' })
  })

  it('étapes regroupées, retrait sans « En livraison »', () => {
    const steps = orderSteps({ status: 'approved', fulfillment: 'pickup', events: detail.events })
    expect(steps.map((s) => s.label)).toEqual(['Reçue', 'Confirmée', 'Prête', 'Retirée'])
    expect(steps.map((s) => s.state)).toEqual(['done', 'now', 'todo', 'todo'])
    expect(
      orderSteps({ status: 'out_for_delivery', fulfillment: 'delivery', events: [] }).map((s) => s.label),
    ).toContain('En livraison')
  })

  it('bandeau, preuve de paiement validée depuis la fiche', async () => {
    renderPage()
    expect(await screen.findByLabelText('Étapes de la commande')).toBeTruthy()
    expect(screen.getByText('Preuve de paiement')).toBeTruthy()
    fireEvent.change(screen.getByLabelText('Montant constaté (FCFA)'), { target: { value: '6 000' } })
    fireEvent.click(screen.getByRole('button', { name: 'Valider l’encaissement' }))
    await waitFor(() => expect(v2.reviewProof).toHaveBeenCalledWith('pf1', true, 6000, undefined))
    expect(await screen.findByText('Paiement enregistré : reçu R-0001.')).toBeTruthy()
  })

  it('refus de capture : motif obligatoire', async () => {
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Refuser avec un motif' }))
    const refuse = screen.getByRole('button', { name: 'Refuser la capture' }) as HTMLButtonElement
    expect(refuse.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText(/Motif du refus/), { target: { value: 'Montant illisible' } })
    fireEvent.click(refuse)
    await waitFor(() => expect(v2.reviewProof).toHaveBeenCalledWith('pf1', false, undefined, 'Montant illisible'))
  })

  it('message au client : réponse rapide, correction, refus de demande, note interne', async () => {
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Votre article part en impression.' }))
    const box = screen.getByLabelText('Message pour le client') as HTMLTextAreaElement
    expect(box.value).toBe('Votre article part en impression.')
    fireEvent.change(box, { target: { value: '' } })
    expect((screen.getByRole('button', { name: /Confirmer la commande/ }) as HTMLButtonElement).disabled).toBe(true)
    expect((screen.getByRole('button', { name: 'Demander une correction' }) as HTMLButtonElement).disabled).toBe(true)
    fireEvent.change(box, { target: { value: 'Image floue' } })
    fireEvent.click(screen.getByRole('button', { name: 'Demander une correction' }))
    await waitFor(() =>
      expect(api.transitionOrder).toHaveBeenCalledWith(ID, 'human_review', 'correction_requested', 'Image floue'),
    )
    fireEvent.change(box, { target: { value: 'Indisponible' } })
    const changes = screen.getByText('Demandes de modification').closest('section') as HTMLElement
    fireEvent.click(within(changes).getByRole('button', { name: 'Refuser' }))
    await waitFor(() =>
      expect(api.decideChange).toHaveBeenCalledWith('72000000-0000-4000-8000-000000000001', false, 'Indisponible'),
    )
    fireEvent.change(screen.getByLabelText('Nouvelle note'), { target: { value: 'Rappeler demain' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter la note' }))
    await waitFor(() => expect(api.addNote).toHaveBeenCalledWith(ID, 'Rappeler demain'))
  })

  it('modifier la commande (C2) : quantité, remise, motif', async () => {
    permissions.add('orders.manage')
    api.getOrder.mockResolvedValue({
      ...detail,
      can_edit: true,
      edit_lines: [
        { product_id: 'p1', product_name: 'T-shirt', variant_id: 'v1', color: 'Noir', size: 'M', quantity: 1 },
      ],
    })
    api.updateOrder.mockResolvedValue({ total_fcfa: 9500 })
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Modifier' }))
    const dialog = screen.getByRole('dialog', { name: /Modifier la commande/ })
    fireEvent.click(within(dialog).getByRole('button', { name: 'Une de plus : T-shirt' }))
    fireEvent.change(within(dialog).getByLabelText('Remise (FCFA)'), { target: { value: '500' } })
    fireEvent.change(within(dialog).getByLabelText('Motif (visible par le client)'), { target: { value: 'Geste' } })
    fireEvent.click(within(dialog).getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() =>
      expect(api.updateOrder).toHaveBeenCalledWith(ID, {
        lines: [expect.objectContaining({ variant_id: 'v1', quantity: 2 })],
        deliveryFee: null,
        discount: 500,
        reason: 'Geste',
      }),
    )
    expect(await screen.findByText(/Commande modifiée : nouveau total/)).toBeTruthy()
  })
})
