import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { MemoryRouter } from 'react-router'
import { SettingsPage } from './SettingsPage'
import { exampleNumber, parseAmount } from './settingsApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({
    permissions,
    session: null,
    loading: false,
    permissionsLoading: false,
    signOut: vi.fn(),
  }),
}))
const api = vi.hoisted(() => ({ getSettings: vi.fn(), saveSettings: vi.fn() }))
vi.mock('./settingsApi', async (orig) => ({
  ...(await orig<typeof import('./settingsApi')>()),
  ...api,
}))

function renderPage() {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>
        <SettingsPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

const base = {
  deliveryEnabled: true,
  pickupEnabled: true,
  pickupPlace: '',
  whatsapp: '+22667402044',
  defaultFee: '',
  cityFees: [{ city: 'Ouagadougou', fee: '1000' }],
  cancel: 'received' as const,
  prefix: 'MM-',
  digits: 6,
  cities: ['Ouagadougou', 'Bobo-Dioulasso', 'Koudougou'],
}

describe('Paramètres (lot 8.1)', () => {
  beforeEach(() => {
    permissions.clear()
    vi.clearAllMocks()
    api.getSettings.mockResolvedValue(base)
    api.saveSettings.mockResolvedValue(undefined)
  })

  it('montants et exemple de numéro', () => {
    expect(parseAmount('1 500')).toBe(1500)
    expect(parseAmount('')).toBeNull()
    expect(parseAmount('12a')).toBeNaN()
    expect(exampleNumber('CMD-', 4)).toBe('CMD-0001')
  })

  it('réservé à settings.manage', () => {
    renderPage()
    expect(screen.getByRole('status')).toHaveTextContent('paramètres')
    expect(api.getSettings).not.toHaveBeenCalled()
  })

  it('ajoute une ville, change le lieu de retrait et enregistre', async () => {
    permissions.add('settings.manage')
    renderPage()
    expect(await screen.findByDisplayValue('+22667402044')).toBeInTheDocument()
    expect(screen.getByText(/Exemple : MM-000001/)).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText(/Lieu de retrait/), {
      target: { value: 'Gounghin' },
    })
    fireEvent.click(screen.getByRole('button', { name: '+ Ajouter une ville' }))
    const selects = screen.getAllByLabelText('Ville')
    fireEvent.change(selects[1]!, { target: { value: 'Koudougou' } })
    fireEvent.change(screen.getAllByLabelText('Frais (FCFA)')[1]!, {
      target: { value: '2 000' },
    })
    fireEvent.click(screen.getByRole('radio', { name: /Jusqu’à « Confirmée »/ }))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer les paramètres' }))
    await waitFor(() =>
      expect(api.saveSettings).toHaveBeenCalledWith({
        ...base,
        pickupPlace: 'Gounghin',
        cancel: 'approved',
        cityFees: [
          { city: 'Ouagadougou', fee: '1000' },
          { city: 'Koudougou', fee: '2 000' },
        ],
      }),
    )
    expect(await screen.findByText('Paramètres enregistrés.')).toBeInTheDocument()
  })
})
