import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { PersonalizationPage } from './PersonalizationPage'

const permissions = new Set<string>(['zones.manage'])
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const catalog = vi.hoisted(() => ({ listProductOptions: vi.fn(), listVariants: vi.fn() }))
vi.mock('../catalog/api', () => catalog)
const zones = vi.hoisted(() => ({ listZones: vi.fn(), listTechniques: vi.fn(), saveZone: vi.fn(), setZoneStatus: vi.fn(), deleteDraftZone: vi.fn() }))
vi.mock('./zonesApi', async (orig) => ({ ...(await orig<typeof import('./zonesApi')>()), ...zones }))

const PRODUCT = '20000000-0000-4000-8000-000000000001'
const zone = {
  id: '40000000-0000-4000-8000-000000000001',
  product_id: PRODUCT,
  variant_id: null,
  code: 'poitrine-centre',
  name: 'Poitrine (centrale)',
  face: 'front' as const,
  width_mm: 280,
  height_mm: 360,
  safe_margin_mm: 10,
  allowed_element_types: ['text' as const, 'image' as const],
  notes: null,
  position: 1,
  version: 2,
  status: 'draft' as const,
  zone_techniques: [] as { technique_code: string }[],
}

function renderPage(url = `/personnalisation?produit=${PRODUCT}`) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <PersonalizationPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Personnalisation – Zones (lot 4.2, maquette ADM-06)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    permissions.clear()
    permissions.add('zones.manage')
    catalog.listProductOptions.mockResolvedValue([{ id: PRODUCT, name: 'T-shirt unisexe', status: 'published' }])
    catalog.listVariants.mockResolvedValue([])
    zones.listZones.mockResolvedValue([zone])
    zones.listTechniques.mockResolvedValue([
      { code: 'sublimation', name: 'Sublimation', active: true },
      { code: 'dtf', name: 'DTF', active: true },
    ])
    zones.saveZone.mockResolvedValue(zone.id)
  })

  it('liste les zones du produit : dimensions en mm et en cm, version, statut', async () => {
    renderPage()
    expect(await screen.findByText('Poitrine (centrale)')).toBeInTheDocument()
    expect(screen.getByText('280 × 360 mm')).toBeInTheDocument()
    expect(screen.getByText('L : 28 cm · H : 36 cm')).toBeInTheDocument()
    expect(screen.getByText('poitrine-centre · v2')).toBeInTheDocument()
    expect(screen.getByText('Brouillon')).toBeInTheDocument()
  })

  it('une zone sans technique ne peut pas être activée', async () => {
    renderPage()
    expect(await screen.findByRole('button', { name: 'Activer' })).toBeDisabled()
  })

  it('création : code proposé, marge contrôlée, techniques enregistrées', async () => {
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: '+ Ajouter une zone' }))
    fireEvent.change(screen.getByPlaceholderText('Ex. Poitrine (centrale)'), { target: { value: 'Dos (complet)' } })
    expect(screen.getByDisplayValue('dos-complet')).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Largeur'), { target: { value: '300' } })
    fireEvent.change(screen.getByLabelText('Hauteur'), { target: { value: '400' } })
    fireEvent.change(screen.getByLabelText('Marge de sécurité'), { target: { value: '200' } })
    expect(screen.getByText(/Dimensions invalides/)).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Marge de sécurité'), { target: { value: '10' } })
    fireEvent.click(screen.getByLabelText('DTF'))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(zones.saveZone).toHaveBeenCalled())
    const [input, techs] = zones.saveZone.mock.calls[0] as [Record<string, unknown>, string[]]
    expect(input).toMatchObject({ code: 'dos-complet', width_mm: 300, height_mm: 400, safe_margin_mm: 10, status: 'draft' })
    expect(techs).toEqual(['dtf'])
  })

  it('sans zones.manage : rien n\'est chargé', () => {
    permissions.clear()
    permissions.add('templates.manage')
    renderPage()
    expect(screen.getByText(/nécessitent la permission « Gérer les zones »/)).toBeInTheDocument()
    expect(zones.listZones).not.toHaveBeenCalled()
  })
})
