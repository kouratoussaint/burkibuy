import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { NewOrderPage } from './NewOrderPage'
import { newOrderProblem, normalizePhone } from './newOrderApi'

const permissions = new Set<string>()
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const api = vi.hoisted(() => ({
  findCustomer: vi.fn(),
  quoteLine: vi.fn(),
  deliveryFee: vi.fn(),
  createOrder: vi.fn(),
}))
vi.mock('./newOrderApi', async (orig) => ({ ...(await orig<typeof import('./newOrderApi')>()), ...api }))
const catalog = vi.hoisted(() => ({ listProductOptions: vi.fn(), listVariants: vi.fn() }))
vi.mock('../catalog/api', async (orig) => ({ ...(await orig<typeof import('../catalog/api')>()), ...catalog }))
const loyalty = vi.hoisted(() => ({ getLoyaltyConfig: vi.fn() }))
vi.mock('../settings/loyalty', async (orig) => ({
  ...(await orig<typeof import('../settings/loyalty')>()),
  ...loyalty,
}))
vi.mock('../pricing/pricingApi', async (orig) => ({
  ...(await orig<typeof import('../pricing/pricingApi')>()),
  listCities: vi.fn().mockResolvedValue(['Ouagadougou']),
}))

const P = '20000000-0000-0000-0000-000000000001'
const variant = (id: string, color: string, size: string) => ({
  id,
  product_id: P,
  sku: id,
  size,
  color_name: color,
  color_hex: null,
  material: null,
  availability: 'available',
  position: 0,
  archived_at: null,
  price_fcfa: null,
  promo_price_fcfa: null,
})

function renderPage() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={['/commandes/nouvelle']}>
        <Routes>
          <Route path="/commandes/nouvelle" element={<NewOrderPage />} />
          <Route path="/commandes/:id" element={<p>Fiche commande</p>} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Nouvelle commande (C1)', () => {
  beforeEach(() => {
    loyalty.getLoyaltyConfig.mockResolvedValue({ enabled: false })
    permissions.clear()
    permissions.add('orders.manage')
    permissions.add('payments.record')
    vi.clearAllMocks()
    catalog.listProductOptions.mockResolvedValue([{ id: P, name: 'T-shirt', status: 'published' }])
    catalog.listVariants.mockResolvedValue([variant('v1', 'Noir', 'M'), variant('v2', 'Noir', 'L')])
    api.quoteLine.mockResolvedValue(10000)
    api.createOrder.mockResolvedValue({ id: 'o1', number: 'BB-000001' })
  })

  it('numéro et contrôles du formulaire', () => {
    expect(normalizePhone('70 00 00 01')).toBe('+22670000001')
    expect(normalizePhone('12')).toBeNull()
    const base = {
      phone: '70000001',
      lastName: '',
      email: '',
      firstName: '',
      customerId: null,
      lines: [],
      fulfillment: 'pickup' as const,
      city: '',
      district: '',
      landmark: '',
      deliveryFee: null,
      note: '',
      channel: 'whatsapp' as const,
      confirm: true,
      paymentAmount: 0,
      paymentMethod: 'cash' as const,
      loyalty: null,
    }
    expect(newOrderProblem(base)).toBe('Nom du client obligatoire pour un nouveau client.')
    expect(newOrderProblem({ ...base, customerId: 'c1' })).toBe('Ajoutez au moins un article.')
  })

  it('client connu, article ajouté au prix du serveur, commande créée', async () => {
    api.findCustomer.mockResolvedValue({
      id: 'c1',
      last_name: 'Ouédraogo',
      first_name: 'Awa',
      whatsapp: '+22670000001',
      is_guest: false,
      orders_count: 3,
    })
    renderPage()
    const phone = screen.getByLabelText('WhatsApp du client')
    fireEvent.change(phone, { target: { value: '70000001' } })
    fireEvent.blur(phone)
    expect(await screen.findByText('Ouédraogo Awa')).toBeTruthy()
    // D96 : client connu sans adresse → e-mail facultatif proposé.
    fireEvent.change(screen.getByLabelText(/^E-mail \(facultatif\)/), { target: { value: 'awa@test.bf' } })

    await screen.findByRole('option', { name: 'T-shirt' })
    fireEvent.change(screen.getByLabelText('Article'), { target: { value: P } })
    await screen.findByRole('option', { name: 'Noir' })
    fireEvent.change(screen.getByLabelText('Couleur'), { target: { value: 'Noir' } })
    fireEvent.change(screen.getByLabelText('Taille'), { target: { value: 'M' } })
    fireEvent.change(screen.getByLabelText('Quantité'), { target: { value: '2' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter' }))
    await waitFor(() => expect(api.quoteLine).toHaveBeenCalledWith(P, 'v1', 2))
    expect(await screen.findByRole('button', { name: 'Retirer T-shirt' })).toBeTruthy()

    fireEvent.click(screen.getByRole('button', { name: 'Créer la commande' }))
    await waitFor(() => expect(api.createOrder).toHaveBeenCalled())
    const input = api.createOrder.mock.calls[0]?.[0]
    expect(input.customerId).toBe('c1')
    expect(input.email).toBe('awa@test.bf')
    expect(input.lines[0]).toMatchObject({ variantId: 'v1', quantity: 2, totalFcfa: 10000 })
    expect(await screen.findByText('Fiche commande')).toBeTruthy()
  })

  it('points du client (FI-2) : article réduit, total, points envoyés', async () => {
    const { DEFAULT_LOYALTY } = await import('../settings/loyalty')
    loyalty.getLoyaltyConfig.mockResolvedValue(DEFAULT_LOYALTY)
    api.findCustomer.mockResolvedValue({
      id: 'c1',
      last_name: 'Ouédraogo',
      first_name: 'Awa',
      whatsapp: '+22670000001',
      is_guest: false,
      orders_count: 3,
      loyalty_balance: 320,
    })
    renderPage()
    const phone = screen.getByLabelText('WhatsApp du client')
    fireEvent.change(phone, { target: { value: '70000001' } })
    fireEvent.blur(phone)
    expect(await screen.findByText('320 points')).toBeTruthy()
    await screen.findByRole('option', { name: 'T-shirt' })
    fireEvent.change(screen.getByLabelText('Article'), { target: { value: P } })
    await screen.findByRole('option', { name: 'Noir' })
    fireEvent.change(screen.getByLabelText('Couleur'), { target: { value: 'Noir' } })
    fireEvent.change(screen.getByLabelText('Taille'), { target: { value: 'M' } })
    fireEvent.change(screen.getByLabelText('Quantité'), { target: { value: '2' } })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter' }))
    fireEvent.click(await screen.findByRole('switch', { name: 'Utiliser les points du client' }))
    expect((screen.getByLabelText('Points utilisés') as HTMLInputElement).value).toBe('320')
    expect(screen.getByText('−3 200 F')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Moins de points' }))
    fireEvent.click(screen.getByRole('button', { name: 'Créer la commande' }))
    await waitFor(() => expect(api.createOrder).toHaveBeenCalled())
    expect(api.createOrder.mock.calls[0]?.[0].loyalty).toEqual({ variantId: 'v1', points: 310, tier: null })
  })

  it('sans « Gérer les commandes » : page fermée', () => {
    permissions.clear()
    renderPage()
    expect(screen.getByText('Cette page demande la permission « Gérer les commandes ».')).toBeTruthy()
  })
})
