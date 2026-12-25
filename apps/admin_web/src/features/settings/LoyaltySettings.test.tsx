import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { useState } from 'react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { CustomerLoyalty } from '../customers/CustomerLoyalty'
import {
  DEFAULT_LOYALTY,
  fromLoyaltyDraft,
  type LoyaltyDraft,
  parseLoyalty,
  pointsFor,
  toLoyaltyDraft,
} from './loyalty'
import { LoyaltySettings } from './LoyaltySettings'

const api = vi.hoisted(() => ({ getLoyaltyOverview: vi.fn(), getCustomerLoyalty: vi.fn(), adjustLoyalty: vi.fn() }))
vi.mock('./loyalty', async (orig) => ({ ...(await orig<typeof import('./loyalty')>()), ...api }))

const wrap = (ui: React.ReactNode) =>
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      {ui}
    </QueryClientProvider>,
  )

function Harness() {
  const [d, setD] = useState<LoyaltyDraft>(toLoyaltyDraft(DEFAULT_LOYALTY))
  return <LoyaltySettings value={d} set={setD} />
}

describe('Fidélité : calcul (même règle que le serveur)', () => {
  it('montant + commande + bonus', () => {
    expect(pointsFor(DEFAULT_LOYALTY, 27500, 5).total).toBe(32)
    expect(pointsFor({ ...DEFAULT_LOYALTY, bonus_points: 50 }, 27500, 5).total).toBe(82)
    expect(pointsFor({ ...DEFAULT_LOYALTY, amount_min: 30000 }, 27500, 1).total).toBe(5)
  })
  it('brouillon ↔ réglages, palier vide ignoré, nombre invalide refusé', () => {
    const d = toLoyaltyDraft(parseLoyalty({ point_value: 25 }))
    expect(d.point_value).toBe('25')
    const back = fromLoyaltyDraft({ ...d, tiers: [...d.tiers, { points: '', pct: '', cap: '' }] })
    expect(back.tiers).toHaveLength(4)
    expect(() => fromLoyaltyDraft({ ...d, amount_per: 'mille' })).toThrow(
      'Fidélité, Tranche en FCFA : un nombre entier.',
    )
  })
})

describe('Paramètres › Fidélité (FI-W-Reglages)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getLoyaltyOverview.mockResolvedValue({
      points_held: 18420,
      value_fcfa: 184200,
      expiring_soon: 1260,
      notice_days: 30,
      earned_30d: 0,
      used_30d: 0,
      discount_30d: 0,
    })
  })

  it('simulateur et points en circulation', async () => {
    wrap(<Harness />)
    expect(screen.getByTestId('loyalty-sim').textContent).toContain('= 32 points')
    expect(screen.getByTestId('loyalty-sim').textContent).toContain('soit 320 FCFA de réduction plus tard')
    fireEvent.change(screen.getByLabelText('Bonus'), { target: { value: '50' } })
    expect(screen.getByTestId('loyalty-sim').textContent).toContain('= 82 points')
    expect(await screen.findByText('18 420')).toBeTruthy()
  })

  it('paliers : ajout et retrait', () => {
    wrap(<Harness />)
    fireEvent.click(screen.getByRole('radio', { name: 'Paliers' }))
    expect(screen.getAllByLabelText(/Palier \d : points/)).toHaveLength(4)
    fireEvent.click(screen.getByRole('button', { name: '+ Ajouter un palier' }))
    expect(screen.queryByRole('button', { name: '+ Ajouter un palier' })).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Retirer le palier 5' }))
    expect(screen.getAllByLabelText(/Palier \d : points/)).toHaveLength(4)
  })
})

describe('Fiche client › Points de fidélité (FI-W-Client)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.getCustomerLoyalty.mockResolvedValue({
      enabled: true,
      balance: 320,
      completed_orders: 3,
      can_spend: true,
      can_adjust: true,
      config: DEFAULT_LOYALTY,
      next_expiry: { date: '2027-11-15T10:00:00Z', points: 38 },
      pending: [{ order_id: 'o1', number: 'BB-000131', status: 'out_for_delivery', points: 15 }],
      history: [
        {
          id: 1,
          kind: 'earned',
          points: 32,
          label: 'Commande BB-000118 terminée',
          reason: null,
          order_id: 'o2',
          order_number: 'BB-000118',
          created_at: '2026-12-12T10:00:00Z',
          balance: 320,
        },
      ],
      orders: { o2: 32 },
    })
    api.adjustLoyalty.mockResolvedValue(370)
  })

  it('solde, en attente, historique, ajustement avec motif', async () => {
    wrap(<CustomerLoyalty userId="c1" />)
    expect(await screen.findByText('= 3 200 FCFA de réduction')).toBeTruthy()
    expect(screen.getByText('Commande BB-000131 · en attente')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Ajuster/ }))
    expect((screen.getByRole('button', { name: /Enregistrer/ }) as HTMLButtonElement).disabled).toBe(true)
    fireEvent.change(screen.getByLabelText('Motif (obligatoire)'), { target: { value: 'Geste commercial' } })
    expect(screen.getByText(/Nouveau solde : 370 points/)).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: /Enregistrer/ }))
    await waitFor(() => expect(api.adjustLoyalty).toHaveBeenCalledWith('c1', 50, 'Geste commercial'))
    expect(await screen.findByText('Points ajustés : nouveau solde 370 points.')).toBeTruthy()
  })
})
