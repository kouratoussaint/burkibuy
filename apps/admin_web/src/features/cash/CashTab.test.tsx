import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { CashTab } from './CashTab'
import { dayTotals } from './cashApi'

const api = vi.hoisted(() => ({ cashOverview: vi.fn(), recordHandover: vi.fn(), voidHandover: vi.fn() }))
vi.mock('./cashApi', async (orig) => ({ ...(await orig<typeof import('./cashApi')>()), ...api }))

const person = {
  user_id: 'u1',
  name: 'Kaboré Issa',
  held_fcfa: 10000,
  day_cash_fcfa: 10000,
  day_mobile_fcfa: 5000,
  day_handed_fcfa: 0,
  last_handover_at: null,
}

function renderTab() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <CashTab />
    </QueryClientProvider>,
  )
}

describe('Caisse et remises (C4)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.cashOverview.mockResolvedValue({ can_manage: true, day: '2026-12-17', people: [person], handovers: [] })
    api.recordHandover.mockResolvedValue(undefined)
  })

  it('totaux de la clôture', () => {
    expect(dayTotals([person, { ...person, user_id: 'u2', held_fcfa: 2000 }])).toEqual({
      cash: 20000,
      mobile: 10000,
      handed: 0,
      held: 12000,
    })
  })

  it('remise partielle enregistrée par le gérant', async () => {
    renderTab()
    fireEvent.click(await screen.findByRole('button', { name: 'Remise' }))
    fireEvent.change(screen.getByLabelText('Montant remis (FCFA)'), { target: { value: '8000' } })
    fireEvent.change(screen.getByLabelText('Note (facultatif)'), { target: { value: 'Fin de journée' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer la remise' }))
    await waitFor(() => expect(api.recordHandover).toHaveBeenCalledWith('u1', 8000, 'Fin de journée'))
    expect(await screen.findByText(/Remise de .* enregistrée pour Kaboré Issa/)).toBeTruthy()
  })

  it('membre sans gestion : son solde, pas de bouton', async () => {
    api.cashOverview.mockResolvedValue({ can_manage: false, day: '2026-12-17', people: [person], handovers: [] })
    renderTab()
    expect(await screen.findByText('Kaboré Issa')).toBeTruthy()
    expect(screen.queryByRole('button', { name: 'Remise' })).toBeNull()
  })
})
