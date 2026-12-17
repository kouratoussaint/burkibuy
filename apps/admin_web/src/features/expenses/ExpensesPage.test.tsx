import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ExpensesPage } from './ExpensesPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({ useSession: () => ({ permissions }) }))
const api = vi.hoisted(() => ({
  listExpenses: vi.fn(),
  listExpenseCategories: vi.fn(),
  saveExpense: vi.fn(),
  cancelExpense: vi.fn(),
  saveExpenseCategories: vi.fn(),
}))
vi.mock('./expensesApi', async (orig) => ({ ...(await orig<typeof import('./expensesApi')>()), ...api }))

const cats = [
  { id: 'c1', name: 'Loyer', active: true, used: true },
  { id: 'c2', name: 'Emballage', active: true, used: false },
]
const base = {
  category_id: 'c1',
  category: 'Loyer',
  method: 'cash' as const,
  proof_path: null,
  created_by_name: 'Moussa K.',
  cancelled_by_name: null,
}
const renderPage = () =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter>
        <ExpensesPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )

describe('Dépenses (P2-B, C9)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.listExpenseCategories.mockResolvedValue(cats)
    api.listExpenses.mockResolvedValue({
      total_fcfa: 35000,
      count: 1,
      cancelled: 1,
      by_category: [{ name: 'Loyer', amount_fcfa: 35000 }],
      items: [
        {
          ...base,
          id: 'e1',
          spent_on: '2026-12-01',
          amount_fcfa: 35000,
          note: 'Loyer boutique',
          cancelled_at: null,
          cancel_reason: null,
        },
        {
          ...base,
          id: 'e2',
          spent_on: '2026-12-05',
          amount_fcfa: 5000,
          note: 'Affiches',
          cancelled_at: '2026-12-06T10:00:00Z',
          cancel_reason: 'Saisie en double',
          cancelled_by_name: 'Moussa K.',
        },
      ],
    })
    api.saveExpense.mockResolvedValue('e3')
    api.cancelExpense.mockResolvedValue(undefined)
  })

  it('sans la permission « Dépenses » : rien n’est chargé', () => {
    renderPage()
    expect(screen.getByRole('status').textContent).toContain('Dépenses')
    expect(api.listExpenses).not.toHaveBeenCalled()
  })

  it('liste, total hors dépenses annulées, motif affiché', async () => {
    permissions.add('expenses.manage')
    renderPage()
    expect(await screen.findByText('Loyer boutique')).toBeTruthy()
    expect(screen.getByText(/Annulée par Moussa K\. : Saisie en double/)).toBeTruthy()
    expect(screen.getByText(/1 annulée \(non comptée\)/)).toBeTruthy()
  })

  it('nouvelle dépense puis annulation avec motif', async () => {
    permissions.add('expenses.manage')
    renderPage()
    await screen.findByText('Loyer boutique')
    fireEvent.change(screen.getByLabelText('Montant (FCFA)'), { target: { value: '3000' } })
    fireEvent.change(screen.getByLabelText('Catégorie', { selector: 'select:not([aria-label])' }), {
      target: { value: 'c2' },
    })
    fireEvent.click(screen.getByLabelText(/Moov/))
    fireEvent.click(screen.getByRole('button', { name: /Enregistrer la dépense/ }))
    await waitFor(() =>
      expect(api.saveExpense).toHaveBeenCalledWith(
        expect.objectContaining({ amount: 3000, categoryId: 'c2', method: 'moov_money', proofPath: null }),
      ),
    )
    fireEvent.click(screen.getByRole('button', { name: 'Annuler la dépense du 01/12' }))
    fireEvent.change(screen.getByLabelText('Motif'), { target: { value: 'Erreur de montant' } })
    fireEvent.click(screen.getByRole('button', { name: 'Annuler la dépense' }))
    await waitFor(() => expect(api.cancelExpense).toHaveBeenCalledWith('e1', 'Erreur de montant'))
  })
})
