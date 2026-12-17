import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { CustomerNotes } from './CustomerNotes'

const api = vi.hoisted(() => ({ getCustomerNotes: vi.fn(), saveCustomerNote: vi.fn(), deleteCustomerNote: vi.fn() }))
vi.mock('./notesApi', () => api)

const wrap = () => {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <CustomerNotes userId="c1" />
    </QueryClientProvider>,
  )
}

describe('Notes de l’équipe sur un client (C14)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getCustomerNotes.mockResolvedValue({
      can_add: true,
      items: [
        {
          id: 'n1',
          body: 'Préfère être livrée après 17 h.',
          created_at: '2026-12-17T10:12:00Z',
          updated_at: '2026-12-17T10:12:00Z',
          author_id: 'a1',
          author: 'Moussa K.',
          role: 'Administrateur',
          can_edit: true,
        },
        {
          id: 'n2',
          body: 'Geste de 500 F déjà fait.',
          created_at: '2026-12-02T16:40:00Z',
          updated_at: '2026-12-02T16:40:00Z',
          author_id: 'b1',
          author: 'Salif B.',
          role: 'Vendeur',
          can_edit: false,
        },
      ],
    })
    api.saveCustomerNote.mockResolvedValue(undefined)
    api.deleteCustomerNote.mockResolvedValue(undefined)
  })

  it('liste, droits, ajout et modification', async () => {
    wrap()
    expect(await screen.findByText('Préfère être livrée après 17 h.')).toBeTruthy()
    expect(screen.getByText(/jamais par le client/)).toBeTruthy()
    expect(screen.getAllByRole('button', { name: 'Modifier' })).toHaveLength(1)
    fireEvent.change(screen.getByLabelText('Nouvelle note'), { target: { value: 'Appeler avant de passer.' } })
    expect(screen.getByText('24 / 500')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Ajouter la note/ }))
    await waitFor(() => expect(api.saveCustomerNote).toHaveBeenCalledWith('c1', 'Appeler avant de passer.'))
    fireEvent.click(screen.getByRole('button', { name: 'Modifier' }))
    fireEvent.change(screen.getByLabelText('Modifier la note'), { target: { value: 'Après 18 h.' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(api.saveCustomerNote).toHaveBeenCalledWith('c1', 'Après 18 h.', 'n1'))
  })
})
