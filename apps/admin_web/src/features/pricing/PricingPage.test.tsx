import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { describeRule, type Rule } from './pricingApi'
import { PricingPage } from './PricingPage'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
vi.mock('../catalog/api', () => ({ listProductOptions: vi.fn().mockResolvedValue([{ id: '20000000-0000-4000-8000-000000000001', name: 'Tee-shirt', status: 'published' }]) }))
vi.mock('../personalization/zonesApi', () => ({ listTechniques: vi.fn().mockResolvedValue([{ code: 'dtf', name: 'DTF', active: true }]) }))
const api = vi.hoisted(() => ({
  listRuleSets: vi.fn(),
  listRules: vi.fn(),
  createDraft: vi.fn(),
  publishRuleSet: vi.fn(),
  updateRuleSet: vi.fn(),
  deleteDraft: vi.fn(),
  addRule: vi.fn(),
  deleteRule: vi.fn(),
  listCities: vi.fn(),
}))
vi.mock('./pricingApi', async (orig) => ({ ...(await orig<typeof import('./pricingApi')>()), ...api }))

const SET = '60000000-0000-4000-8000-000000000001'
const rule = (over: Partial<Rule>): Rule => ({
  id: crypto.randomUUID(),
  rule_set_id: SET,
  kind: 'base_price',
  product_id: null,
  variant_id: null,
  technique_code: null,
  zone_code: null,
  element_type: null,
  city: null,
  amount_fcfa: 3000,
  rate_fcfa_per_cm2: null,
  measure: null,
  min_quantity: null,
  discount_percent: null,
  position: 1,
  ...over,
})

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter>
        <PricingPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Tarification (lot 6.1)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    permissions.clear()
    api.listRuleSets.mockResolvedValue([
      { id: SET, version_no: 1, name: 'Grille d’essai (tarifs fictifs)', is_sample: true, status: 'draft', effective_from: null, notes: null },
    ])
    api.listRules.mockResolvedValue([
      rule({}),
      rule({ kind: 'surface', amount_fcfa: null, rate_fcfa_per_cm2: 1.5, measure: 'zone', position: 2 }),
      rule({ kind: 'quantity_tier', amount_fcfa: null, min_quantity: 10, discount_percent: 5, position: 3 }),
    ])
    api.publishRuleSet.mockResolvedValue(undefined)
    api.addRule.mockResolvedValue(undefined)
    api.listCities.mockResolvedValue(['Ouagadougou', 'Bobo-Dioulasso'])
    api.createDraft.mockResolvedValue('60000000-0000-4000-8000-000000000002')
  })

  it('lecture seule (pricing.read) : grille, règles lisibles, aucune action', async () => {
    permissions.add('pricing.read')
    renderPage()
    expect(await screen.findByText('3 000 FCFA par article (tous)')).toBeInTheDocument()
    expect(screen.getByText('Tarifs fictifs')).toBeInTheDocument()
    expect(screen.getByText(/1,5 FCFA par cm² et par article, mesure : zone entière/)).toBeInTheDocument()
    expect(screen.getByText('−5 % à partir de 10 articles')).toBeInTheDocument()
    expect(screen.getByText(/Aucune grille publiée/)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: '+ Nouvelle version' })).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /Publier/ })).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Ajouter la règle' })).not.toBeInTheDocument()
  })

  it('brouillon : ajout d’une règle de surface (M2 en réglage) puis publication', async () => {
    permissions.add('pricing.read').add('pricing.manage').add('pricing.publish')
    renderPage()
    await screen.findByText('3 000 FCFA par article (tous)')
    fireEvent.change(screen.getByLabelText('Type de règle'), { target: { value: 'surface' } })
    fireEvent.change(screen.getByLabelText('FCFA par cm²'), { target: { value: '2' } })
    fireEvent.change(screen.getByLabelText('Surface mesurée (M2)'), { target: { value: 'design' } })
    fireEvent.change(screen.getByLabelText('Technique (vide : toutes)'), { target: { value: 'dtf' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter la règle' }))
    await waitFor(() => expect(api.addRule).toHaveBeenCalled())
    expect(api.addRule.mock.calls[0]?.[0]).toMatchObject({ kind: 'surface', rate_fcfa_per_cm2: 2, measure: 'design', technique_code: 'dtf', amount_fcfa: null })
    fireEvent.click(screen.getByRole('button', { name: 'Publier la version 1' }))
    await waitFor(() => expect(api.publishRuleSet).toHaveBeenCalledWith(SET))
    expect(await screen.findByText(/Version 1 publiée/)).toBeInTheDocument()
  })

  it('frais de livraison par ville (lot 6.4)', async () => {
    permissions.add('pricing.read').add('pricing.manage')
    renderPage()
    await screen.findByText('3 000 FCFA par article (tous)')
    fireEvent.change(screen.getByLabelText('Type de règle'), { target: { value: 'delivery' } })
    fireEvent.change(screen.getByLabelText('Montant (FCFA)'), { target: { value: '2500' } })
    await screen.findByRole('option', { name: 'Bobo-Dioulasso' })
    fireEvent.change(screen.getByLabelText('Ville'), { target: { value: 'Bobo-Dioulasso' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter la règle' }))
    await waitFor(() => expect(api.addRule).toHaveBeenCalled())
    expect(api.addRule.mock.calls[0]?.[0]).toMatchObject({ kind: 'delivery', amount_fcfa: 2500, city: 'Bobo-Dioulasso' })
  })

  it('grille active fictive : avertissement ; grille publiée figée ; nouvelle version', async () => {
    permissions.add('pricing.manage')
    api.listRuleSets.mockResolvedValue([
      { id: SET, version_no: 1, name: 'Grille d’essai', is_sample: true, status: 'active', effective_from: '2026-12-15T08:00:00Z', notes: null },
    ])
    renderPage()
    expect(await screen.findByText(/contient des/)).toBeInTheDocument()
    expect(screen.getByText(/Grille publiée : elle ne se modifie plus/)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Ajouter la règle' })).not.toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: '+ Nouvelle version' }))
    await waitFor(() => expect(api.createDraft).toHaveBeenCalledWith(SET))
  })

  it('libellés des règles', () => {
    const names = { products: new Map([['p', 'Mug']]), techniques: new Map([['dtf', 'DTF']]) }
    // Les milliers sont séparés par une espace fine insécable : on compare avec des espaces simples.
    const d = (r: Rule) => describeRule(r, names).replace(/\s/g, ' ')
    expect(d(rule({ kind: 'technique_setup', amount_fcfa: 1000, technique_code: 'dtf' }))).toBe('1 000 FCFA une fois par ligne (DTF)')
    expect(d(rule({ kind: 'content_fee', amount_fcfa: 300, element_type: 'image', product_id: 'p' }))).toBe('300 FCFA par zone contenant : image (Mug)')
    expect(d(rule({ kind: 'delivery', amount_fcfa: 1000, city: 'Bobo-Dioulasso' }))).toBe('1 000 FCFA (Bobo-Dioulasso)')
  })
})
