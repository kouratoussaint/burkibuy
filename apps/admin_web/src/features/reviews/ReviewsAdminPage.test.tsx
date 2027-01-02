import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { MemoryRouter } from 'react-router'
import { ReviewsAdminPage } from './ReviewsAdminPage'
import { stars } from './reviewsApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  listReviews: vi.fn(),
  getReviewStats: vi.fn(),
  setReviewVisibility: vi.fn(),
  replyToReview: vi.fn(),
  reviewPhotoUrls: vi.fn(),
  setPhotoVisibility: vi.fn(),
}))
vi.mock('./reviewsApi', async (orig) => ({ ...(await orig<typeof import('./reviewsApi')>()), ...api }))

const review = {
  id: 'r1',
  rating: 4,
  comment: 'Bonne qualité',
  status: 'visible' as const,
  hidden_reason: null,
  created_at: '2026-12-15T10:00:00Z',
  product_id: 'p1',
  product_name: 'T-shirt Burkina',
  author: 'Awa Z.',
  order_number: 'BB-2026-000001',
  customer: { id: 'c1' },
  order: { id: 'o1' },
}

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>
        <ReviewsAdminPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Avis clients (lot 7.3)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getReviewStats.mockResolvedValue({ total: 9, average: 3.8, hidden: 0, low: 2, with_photos: 0, unanswered: 6, by_rating: { 5: 4, 4: 2, 3: 1, 2: 1, 1: 1 } })
    api.listReviews.mockResolvedValue([review])
    api.setReviewVisibility.mockResolvedValue(undefined)
    api.replyToReview.mockResolvedValue(undefined)
    api.reviewPhotoUrls.mockResolvedValue({ 'u1/a.jpg': 'https://x.test/a.jpg', 'u1/b.jpg': 'https://x.test/b.jpg' })
    api.setPhotoVisibility.mockResolvedValue(undefined)
  })

  it('réponse de la boutique (P2-A) : publier, filtres, réponse affichée et modifiable', async () => {
    permissions.add('catalog.manage')
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: /Répondre/ }))
    fireEvent.change(screen.getByLabelText('Répondre publiquement'), { target: { value: 'Merci Awa !' } })
    expect(screen.getByText(/le client est prévenu/)).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Publier la réponse' }))
    await waitFor(() => expect(api.replyToReview).toHaveBeenCalledWith('r1', 'Merci Awa !'))
    expect(await screen.findByText('Réponse publiée sous l’avis.')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /^Sans réponse/ }))
    await waitFor(() => expect(api.listReviews).toHaveBeenLastCalledWith('unanswered'))
    api.listReviews.mockResolvedValue([{ ...review, reply: 'Merci Awa !', replied_at: '2026-12-16T10:00:00Z' }])
    fireEvent.click(screen.getByRole('button', { name: 'Avec réponse' }))
    expect(await screen.findByText('Réponse de BurkiBuy')).toBeTruthy()
    expect(screen.queryByRole('button', { name: /^Répondre/ })).toBeNull()
  })

  it('lot 2 : par boutique, et masquer plusieurs avis avec un seul motif', async () => {
    permissions.add('catalog.manage')
    api.listReviews.mockResolvedValue([
      { ...review, shop: { id: 's1', name: 'Awa Mode' } },
      { ...review, id: 'r2', rating: 1, shop: { id: 's2', name: 'Faso Électro' } },
    ])
    renderPage()
    expect(await screen.findByRole('region', { name: 'Awa Mode' })).toBeTruthy()
    expect(screen.getByRole('region', { name: 'Faso Électro' })).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Tout sélectionner' }))
    const bar = within(screen.getByRole('region', { name: 'Actions sur la sélection' }))
    expect(bar.getByText('2 avis')).toBeTruthy()
    fireEvent.click(bar.getByRole('button', { name: 'Masquer' }))
    const dialog = within(screen.getByRole('dialog', { name: 'Masquer 2 avis ?' }))
    fireEvent.change(dialog.getByLabelText(/Motif/), { target: { value: 'Faux avis' } })
    fireEvent.click(dialog.getByRole('button', { name: 'Masquer' }))
    await waitFor(() => expect(api.setReviewVisibility).toHaveBeenCalledTimes(2))
    expect(api.setReviewVisibility).toHaveBeenLastCalledWith('r2', false, 'Faux avis')
    expect(await screen.findByText('2 avis masqués.')).toBeTruthy()
  })

  it('résumé (lot 3) : moyenne, répartition, notes basses', async () => {
    permissions.add('catalog.manage')
    api.listReviews.mockResolvedValue([{ ...review, rating: 5 }, { ...review, id: 'low', rating: 1, product_name: 'Casque' }])
    renderPage()
    expect((await screen.findByRole('region', { name: 'Résumé des avis' })).textContent).toContain('3,8')
    expect(screen.getByRole('img', { name: '5 sur 5 : 4 avis' })).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /^Notes basses/ }))
    expect(await screen.findByRole('button', { name: /Casque/ })).toBeTruthy()
    await waitFor(() => expect(screen.getAllByRole('img', { name: / sur 5$/ })).toHaveLength(1))
  })

  it('étoiles lisibles', () => expect(stars(4)).toBe('★★★★☆'))

  it('sans catalog.manage : aucune donnée chargée', () => {
    renderPage()
    expect(screen.getByRole('status')).toHaveTextContent('Gérer le catalogue')
    expect(api.listReviews).not.toHaveBeenCalled()
  })

  it('masquer demande un motif, envoyé au serveur', async () => {
    permissions.add('catalog.manage')
    renderPage()
    expect(await screen.findByText('Bonne qualité')).toBeInTheDocument()
    // Aperçus client et commande (D106) au lieu d'un texte.
    expect(screen.getByRole('button', { name: /^Awa Z\./ })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /BB-2026-000001/ })).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: /^Masquer l’avis/ }))
    const confirm = screen.getByRole('button', { name: 'Confirmer le masquage' })
    expect(confirm).toBeDisabled()
    fireEvent.change(screen.getByLabelText(/Motif/), { target: { value: 'Propos hors sujet' } })
    fireEvent.click(confirm)
    await waitFor(() => expect(api.setReviewVisibility).toHaveBeenCalledWith('r1', false, 'Propos hors sujet'))
    expect(await screen.findByText('Avis masqué.')).toBeInTheDocument()
  })

  it('un avis masqué peut être remis en ligne ; filtre par statut', async () => {
    permissions.add('catalog.manage')
    api.listReviews.mockResolvedValue([{ ...review, status: 'hidden', hidden_reason: 'Doublon' }])
    renderPage()
    expect(await screen.findByText('Motif : Doublon')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: /^Remettre en ligne/ }))
    await waitFor(() => expect(api.setReviewVisibility).toHaveBeenCalledWith('r1', true, undefined))
    fireEvent.click(screen.getByRole('button', { name: /^Masqués/ }))
    await waitFor(() => expect(api.listReviews).toHaveBeenCalledWith('hidden'))
  })

  it('photos (R2) : masquer une seule photo avec un motif, remettre une photo masquée, filtre « Avec photos »', async () => {
    permissions.add('catalog.manage')
    api.listReviews.mockResolvedValue([
      {
        ...review,
        photos: [
          { id: 'ph1', path: 'u1/a.jpg', status: 'visible', hidden_reason: null },
          { id: 'ph2', path: 'u1/b.jpg', status: 'hidden', hidden_reason: 'Visage visible' },
        ],
      },
    ])
    renderPage()
    expect(await screen.findByText('Photo 2 masquée : Visage visible')).toBeInTheDocument()
    await waitFor(() => expect(api.reviewPhotoUrls).toHaveBeenCalledWith(['u1/a.jpg', 'u1/b.jpg']))
    fireEvent.click(screen.getByRole('button', { name: 'Masquer la photo' }))
    const confirm = screen
      .getAllByRole('button', { name: 'Masquer la photo' })
      .find((b) => b.className.includes('danger')) as HTMLButtonElement
    expect(confirm).toBeDisabled()
    fireEvent.change(screen.getByLabelText(/Masquer la photo 1 : motif/), { target: { value: 'Hors sujet' } })
    fireEvent.click(confirm)
    await waitFor(() => expect(api.setPhotoVisibility).toHaveBeenCalledWith('ph1', false, 'Hors sujet'))
    expect(await screen.findByText('Photo masquée ; le client est prévenu.')).toBeInTheDocument()
    fireEvent.click(screen.getAllByRole('button', { name: 'Remettre en ligne' })[0]!)
    await waitFor(() => expect(api.setPhotoVisibility).toHaveBeenCalledWith('ph2', true, undefined))
    fireEvent.click(screen.getByRole('button', { name: /^Avec photos/ }))
    await waitFor(() => expect(api.listReviews).toHaveBeenCalledWith('photos'))
  })
})
