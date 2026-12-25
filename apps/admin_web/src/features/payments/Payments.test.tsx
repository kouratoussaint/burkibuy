import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import type { ReactNode } from 'react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { PaymentsPage } from './PaymentsPage'
import { PaymentsSection } from './PaymentsSection'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({ recordPayment: vi.fn(), voidPayment: vi.fn(), getJournal: vi.fn() }))
vi.mock('./paymentsApi', async (orig) => ({ ...(await orig<typeof import('./paymentsApi')>()), ...api }))

const receipt = {
  id: 'p1',
  receipt_number: 'REC-000001',
  amount_fcfa: 4000,
  method: 'mobile_money' as const,
  reference: 'OM-123',
  received_at: '2026-12-15T10:00:00Z',
  voided: false,
  void_reason: null,
  received_by: 'Fatou K.',
}

function wrap(node: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={client}>{node}</QueryClientProvider>)
}

describe('Encaissements (lot 8.3)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.recordPayment.mockResolvedValue('REC-000002')
    api.voidPayment.mockResolvedValue(undefined)
  })

  it('sans permission : reçus et reste à payer, aucune action', () => {
    wrap(
      <PaymentsSection
        orderId="o1"
        status="collected"
        payments={[receipt]}
        paid={4000}
        balance={6000}
        onChanged={vi.fn()}
      />,
    )
    expect(screen.getByText(/REC-000001/)).toBeTruthy()
    expect(screen.getByText(/Reste à payer/)).toBeTruthy()
    expect(screen.queryByRole('button', { name: 'Encaisser' })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Annuler' })).toBeNull()
  })

  it('caissier : encaisse le reste avec une clé d’idempotence', async () => {
    permissions.add('payments.record')
    const onChanged = vi.fn()
    wrap(
      <PaymentsSection
        orderId="o1"
        status="collected"
        payments={[receipt]}
        paid={4000}
        balance={6000}
        onChanged={onChanged}
      />,
    )
    fireEvent.click(screen.getByRole('button', { name: 'Encaisser' }))
    expect((screen.getByLabelText('Montant reçu (FCFA)') as HTMLInputElement).value).toBe('6000')
    const options = Array.from((screen.getByLabelText('Moyen') as HTMLSelectElement).options).map((o) => o.text)
    expect(options).toEqual(['Espèces', 'Orange Money', 'Moov Money', 'Autre'])
    fireEvent.change(screen.getByLabelText('Moyen'), { target: { value: 'orange_money' } })
    fireEvent.change(screen.getByLabelText('Référence (facultatif)'), { target: { value: 'OM-456' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer l’encaissement' }))
    await screen.findByText('Encaissement enregistré : reçu REC-000002.')
    const arg = api.recordPayment.mock.calls[0]![0]
    expect(arg).toMatchObject({ orderId: 'o1', amount: 6000, method: 'orange_money', reference: 'OM-456' })
    expect(arg.key).toMatch(/^[0-9a-f-]{36}$/)
    expect(onChanged).toHaveBeenCalled()
  })

  it('montant invalide refusé côté écran', async () => {
    permissions.add('payments.record')
    wrap(<PaymentsSection orderId="o1" status="collected" payments={[]} paid={0} balance={6000} onChanged={vi.fn()} />)
    fireEvent.click(screen.getByRole('button', { name: 'Encaisser' }))
    fireEvent.change(screen.getByLabelText('Montant reçu (FCFA)'), { target: { value: 'abc' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer l’encaissement' }))
    await screen.findByText('Indiquez le montant reçu.')
    expect(api.recordPayment).not.toHaveBeenCalled()
  })

  it('responsable : annulation avec motif obligatoire', async () => {
    permissions.add('payments.void')
    wrap(
      <PaymentsSection orderId="o1" status="closed" payments={[receipt]} paid={4000} balance={0} onChanged={vi.fn()} />,
    )
    expect(screen.queryByRole('button', { name: 'Encaisser' })).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Annuler' }))
    const confirm = screen.getByRole('button', { name: 'Confirmer l’annulation' }) as HTMLButtonElement
    expect(confirm.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText('Motif de l’annulation'), { target: { value: 'Doublon' } })
    fireEvent.click(confirm)
    await waitFor(() => expect(api.voidPayment).toHaveBeenCalledWith('p1', 'Doublon'))
  })

  it('journal de caisse : total, répartition, lien commande', async () => {
    permissions.add('payments.record')
    api.getJournal.mockResolvedValue({
      items: [
        {
          ...receipt,
          order_id: 'o1',
          order_number: 'BB-000001',
          note: null,
          customer_id: 'c1',
          customer_name: 'Zongo Awa',
        },
      ],
      total_fcfa: 4000,
      by_method: { mobile_money: 4000 },
      can_void: false,
    })
    wrap(<PaymentsPage />)
    // Aperçus client et commande (lot R1) : numéro de commande cliquable.
    await screen.findByRole('button', { name: /BB-000001/ })
    expect(screen.getByRole('button', { name: /Zongo Awa/ })).toBeTruthy()
    expect(screen.getByText(/Mobile money : 4/)).toBeTruthy()
    expect(screen.queryByRole('button', { name: 'Annuler' })).toBeNull()
  })

  it('journal sans permission', () => {
    wrap(<PaymentsPage />)
    expect(screen.getByText('Cette page demande la permission « Paiements ».')).toBeTruthy()
  })
})
