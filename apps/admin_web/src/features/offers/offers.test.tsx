import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { newSettingsValues, parseNewSettings } from '../settings/newSettings'
import { SeasonsSection } from './SeasonsSection'

const rpc = vi.hoisted(() => vi.fn())
vi.mock('../../site/api', () => ({ rpc }))

const season = { id: 's1', name: 'Fête des mères', message: '', starts_at: '2027-05-17T00:00:00Z', ends_at: '2027-05-30T23:59:00Z', active: true, invited_at: null, state: 'planned', products: 0, shops: 0 }
beforeEach(() => {
  rpc.mockReset()
  rpc.mockImplementation((name: string) => Promise.resolve(name === 'admin_list_seasons' ? [season] : name === 'admin_invite_season' ? 2 : 's1'))
})

describe('Offres aux clients', () => {
  it('réglages lus et renvoyés en nombres, rien sans réponse du serveur', () => {
    const raw = {
      'offers.welcome': { on: true, amount: 1000, min: 10000, days: 7 },
      'offers.referral': { on: false, referrer: 1000, referred: 500, min: 10000, days: 30, monthly: 10 },
      'offers.visits': { on: false, points: 1, monthly: 30 },
      'offers.cart': { on: true, hours: 24 },
    }
    const s = parseNewSettings({ ...raw, 'delivery.service_hours': {} })
    expect(newSettingsValues(s)).toMatchObject(raw)
    s.offers!.welcome.amount = 'mille'
    expect(() => newSettingsValues(s)).toThrow('nombre entier')
    expect(Object.keys(newSettingsValues(parseNewSettings({}))).some((k) => k.startsWith('offers.'))).toBe(false)
  })

  it('ventes de saison : inviter après confirmation, modifier', async () => {
    render(
      <QueryClientProvider client={new QueryClient()}>
        <SeasonsSection />
      </QueryClientProvider>,
    )
    fireEvent.click(await screen.findByRole('button', { name: 'Inviter les vendeurs' }))
    expect(rpc).not.toHaveBeenCalledWith('admin_invite_season', expect.anything())
    fireEvent.click(screen.getByRole('button', { name: 'Inviter' }))
    expect(await screen.findByText('2 vendeurs prévenus.')).toBeVisible()
    fireEvent.click(screen.getByRole('button', { name: 'Modifier' }))
    fireEvent.change(screen.getByLabelText('Dernier jour'), { target: { value: '2027-05-31' } })
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer la vente' }))
    await waitFor(() => expect(rpc).toHaveBeenCalledWith('admin_save_season', { p_season: expect.objectContaining({ id: 's1', starts_at: '2027-05-17T00:00:00Z', ends_at: '2027-05-31T23:59:00Z', active: true }) }))
  })
})
