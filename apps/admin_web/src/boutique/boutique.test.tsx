import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { createMemoryRouter, Outlet, RouterProvider } from 'react-router'
import { vi } from 'vitest'
import { SiteProvider } from '../site/SiteProvider'
import type { Money, MyShop, SellerOrder } from './api'
import { BoutiqueLayout } from './BoutiqueLayout'
import { MoneyPage } from './pages/MoneyPage'
import { OpenShopPage } from './pages/OpenPage'
import { SellerOrderPage } from './pages/OrderPage'
import { OrdersPage } from './pages/OrdersPage'
import { SellerStatsPage } from './pages/StatsPage'
import { OverviewPage } from './pages/OverviewPage'
import { ShopReturnsPage } from './pages/ReturnsPage'
import { SellerProductPage } from './pages/ProductPage'
import { ProductsPage } from './pages/ProductsPage'
import { ReviewsPage, ShopCustomersPage } from './pages/ClientPages'
import { CodesPage, PromotionsPage, ShopBannerPage } from './pages/SellPages'
import { SharePage } from './pages/SharePage'
import type { ShopOptions } from './options'
import { ShopSettingsPage } from './pages/SettingsPage'

const db = vi.hoisted(() => ({ rpc: vi.fn(), upload: vi.fn(), insert: vi.fn(), brands: [] as object[] }))
vi.mock('../lib/supabase', () => ({
  supabase: {
    rpc: db.rpc,
    auth: { getSession: vi.fn() },
    storage: { from: (bucket: string) => ({ getPublicUrl: (p: string) => ({ data: { publicUrl: `https://img/${p}` } }), upload: (p: string) => db.upload(bucket, p), remove: vi.fn() }) },
    from: (table: string) => {
      const q = {
        select: () => q, or: () => q, eq: () => q, is: () => q, order: () => q, limit: () => q, maybeSingle: async () => ({ data: null, error: null }),
        insert: (row: unknown) => ({ select: () => ({ single: async () => db.insert(row) }) }),
        then: (f: (r: unknown) => void) => f({ data: table === 'brands' ? db.brands : [], count: 0, error: null }),
      }
      return q
    },
  },
}))
vi.mock('../features/catalog/helpers', async (orig) => ({ ...(await orig<object>()), prepareImage: async (f: File) => ({ blob: f, extension: 'webp' }) }))
const who = vi.hoisted(() => ({ session: null as null | { user: { id: string; email: string } } }))
vi.mock('../app/session-context', () => ({ useSession: () => ({ ...who, permissions: new Set(), loading: false, permissionsLoading: false, signOut: vi.fn() }) }))

const shop: MyShop = {
  id: 's1', name: 'Awa Mode', description: null, seller_type: 'individual', city: 'Bobo-Dioulasso', district: null, logo_path: null, banner_path: null, banner_state: 'on', pickup_enabled: false, return_days: null, return_days_common: 7,
  return_days_max: 90, status: 'open', verified: false, created_at: '2026-12-25T10:15:00Z', suspended_reason: null, whatsapp: '+22670000001', debt_blocked: false, commission_rate: 5, badge: null,
}
const info = { open_enabled: true, badge_enabled: true, pickup_enabled: true, commission_rate: 5, payout_min_fcfa: 5000, payout_delay_hours: 24, max_photos: 2, brand_proposals: true }
const menu = {
  categories: [
    { id: 'c1', parent_id: null, slug: 'mode', name: 'Mode et accessoires', image_path: null, description: null, count: 0 },
    { id: 'c2', parent_id: 'c1', slug: 'robes', name: 'Robes', image_path: null, description: null, count: 0 },
  ],
  brands: [], loyalty: false, delivery_from: 1000,
  settings: { 'address.cities': ['Ouagadougou', 'Bobo-Dioulasso'], 'payments.mobile_money': { orange_money: { enabled: true, number: '+22653826161', holder: 'BurkiBuy' } } },
}
const month = { from: '2026-12-01', sales_fcfa: 0, delivery_fcfa: 0, commission_fcfa: 0, earnings_fcfa: 0 }
const money: Money = {
  available_fcfa: 48450, pending_fcfa: 0, debt_fcfa: 0, debt_limit_fcfa: 10000, debt_warning: false, blocked: false, auto_reopen: true, min_amount_fcfa: 5000, delay_hours: 24, return_days: 7,
  commission_rate: 5, identity_needed: false, accounts: [], payout: null, settlement: null, debt_reason: null, month, movements: [],
}
const orders = { counts: {}, oldest_at: null, alert_hours: 6, items: [] }
const products = { counts: { all: 0, published: 0, draft: 0, archived: 0, withdrawn: 0, low_stock: 0 }, items: [] }

const stats = {
  step: 'week', sales_fcfa: 185500, prev_sales_fcfa: 157200, earnings_fcfa: 179935, series: [{ from: '2026-12-01', to: '2026-12-07', sales_fcfa: 41500 }], orders: 14, done: 10, open: 4, cancelled: 0, cancelled_by_shop: 0,
  pieces: 19, basket_fcfa: 13250, customers: 11, returning_customers: 3, top: [{ id: 'p1', name: 'T-shirt FasoSoft', thumb: null, pieces: 8, sales_fcfa: 80000 }], confirm_minutes: 45, returns: 1, handed: 10, receipts: 8,
  cities: [{ city: 'Koudougou', orders: 9 }], rating: 4.6, reviews: 9, out_of_stock: 1, low_stock: 1, unsold: ['Casquette unie'],
}

const week: [string, string] = ['08:00', '19:00']
const options: ShopOptions = {
  slug: 'awa-mode', paused_until: null, pause_message: null, opening: { 1: week, 2: week, 3: week, 4: week, 5: week, 6: week, 7: null }, closed_days: [], prep_days: 0, low_stock_threshold: 3, thanks_enabled: false, thanks_message: null, muted: [],
  accounts: [], banner_view: null, promotions: { count: 0, ends_at: null }, codes: 0, unanswered: 2, customers: 0, returning: 0, enabled: { promos: true, codes: true, pause: true, thanks: true, banner: true }, pause_max_days: 60,
}

function open(path: string, replies: Record<string, unknown> = {}) {
  const all: Record<string, unknown> = { site_menu: menu, my_shop: shop, marketplace_info: info, my_shop_orders: orders, my_shop_returns: { seller_hours: 48, counts: { to_answer: 0, open: 0, done: 0 }, items: [] }, my_shop_products: products, my_shop_money: money, my_shop_payouts: [], my_shop_stats: stats, my_shop_options: options, ...replies }
  db.rpc.mockImplementation(async (name: string) => (all[name] instanceof Error ? { data: null, error: { code: '22023', message: (all[name] as Error).message } } : { data: all[name] ?? null, error: null }))
  const router = createMemoryRouter(
    [
      {
        path: '/ma-boutique',
        element: <BoutiqueLayout />,
        children: [
          { index: true, element: <OverviewPage /> },
          { path: 'statistiques', element: <SellerStatsPage /> },
          { path: 'commandes', element: <OrdersPage /> },
          { path: 'articles', element: <ProductsPage /> },
          { path: 'articles/nouveau', element: <SellerProductPage /> },
          { path: 'articles/:id', element: <p>fiche</p> },
          { path: 'commandes/:id', element: <SellerOrderPage /> },
          { path: 'retours', element: <ShopReturnsPage /> },
          { path: 'retours/:id', element: <ShopReturnsPage /> },
          { path: 'argent', element: <MoneyPage /> },
          { path: 'reglages', element: <ShopSettingsPage /> },
          { path: 'reglages/:section', element: <ShopSettingsPage /> },
          { path: 'banniere', element: <ShopBannerPage /> },
          { path: 'promotions', element: <PromotionsPage /> },
          { path: 'codes', element: <CodesPage /> },
          { path: 'avis', element: <ReviewsPage /> },
          { path: 'clients', element: <ShopCustomersPage /> },
          { path: 'partager', element: <SharePage /> },
        ],
      },
      {
        element: (
          <SiteProvider>
            <Outlet />
          </SiteProvider>
        ),
        children: [{ path: '/ma-boutique/ouvrir', element: <OpenShopPage /> }, { path: '*', element: <p>autre page</p> }],
      },
    ],
    { initialEntries: [path] },
  )
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  )
  return router
}
const click = (name: string | RegExp) => fireEvent.click(screen.getByRole('button', { name }))
const type = (label: string | RegExp, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } })

describe('Ma boutique', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    localStorage.clear()
    who.session = { user: { id: 'u1', email: 'awa@exemple.bf' } }
    db.brands = []
    vi.stubGlobal('scrollTo', vi.fn())
    URL.createObjectURL = vi.fn(() => 'blob:x')
    URL.revokeObjectURL = vi.fn()
    db.upload.mockResolvedValue({ error: null })
    let n = 0
    db.insert.mockImplementation(async () => ({ data: { id: `m${++n}` }, error: null }))
  })

  it('sans compte : connexion demandée ; sans boutique : page d’ouverture', async () => {
    who.session = null
    const a = open('/ma-boutique/argent')
    await waitFor(() => expect(a.state.location.pathname + a.state.location.search).toBe('/connexion?suite=%2Fma-boutique%2Fargent'))
    who.session = { user: { id: 'u1', email: 'awa@exemple.bf' } }
    const b = open('/ma-boutique', { my_shop: null })
    await waitFor(() => expect(b.state.location.pathname).toBe('/ma-boutique/ouvrir'))
  })

  it('chiffres du vendeur : articles seulement, commission sans pourcentage, période au choix', async () => {
    open('/ma-boutique')
    expect(await screen.findByText('Articles seulement, livraison non comptée')).toBeInTheDocument()
    for (const t of ['+18 %', '10 terminées, 4 en cours', 'Commission déduite', '4,6 / 5', 'dont 3 déjà venus', '41,5k', '1–7']) expect(screen.getByText(t)).toBeInTheDocument()
    click('7 jours')
    await waitFor(() => expect(db.rpc.mock.calls.filter((c) => c[0] === 'my_shop_stats')).toHaveLength(2))
  })

  it('statistiques complètes, et commandes toutes affichées par défaut', async () => {
    open('/ma-boutique/statistiques')
    for (const t of ['T-shirt FasoSoft', '45 min', 'Koudougou', 'Casquette unie']) expect(await screen.findByText(t)).toBeInTheDocument()
    open('/ma-boutique/commandes')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('my_shop_orders', expect.objectContaining({ p_filter: 'all', p_limit: 50 })))
  })

  it('ouvre une boutique : saisies contrôlées, puis envoyées', async () => {
    const router = open('/ma-boutique/ouvrir', { my_shop: null, open_shop: 's1' })
    await screen.findByLabelText('Nom de la boutique')
    expect(screen.getByText('5 % par vente')).toBeInTheDocument()
    click('Ouvrir ma boutique')
    expect(await screen.findByRole('alert')).toHaveTextContent('entre 2 et 60')
    type('Nom de la boutique', ' Awa Mode ')
    type('Ville', 'Bobo-Dioulasso')
    type('WhatsApp', '70 00 00 01')
    click('Ouvrir ma boutique')
    expect(await screen.findByRole('alert')).toHaveTextContent('conditions des vendeurs')
    fireEvent.click(screen.getByRole('checkbox', { name: /conditions/ }))
    click('Ouvrir ma boutique')
    await waitFor(() => expect(router.state.location.pathname).toBe('/ma-boutique'))
    expect(db.rpc).toHaveBeenCalledWith('open_shop', expect.objectContaining({ p_name: 'Awa Mode', p_city: 'Bobo-Dioulasso', p_whatsapp: '+22670000001', p_accept_terms: true, p_pickup_enabled: false }))
  })

  it('marque : choisie dans la liste, ou proposée à l’enregistrement', async () => {
    db.brands = [{ id: 'b1', name: 'Adidas', pending: false }, { id: 'b2', name: 'Faso Danfani', pending: false }]
    open('/ma-boutique/articles/nouveau', { create_product_full: { id: 'p1' }, propose_brand: { id: 'b9', name: 'Zindo', pending: true } })
    await screen.findByLabelText('Nom de l’article')
    await screen.findByText(/2 photos au plus/)
    type('Nom de l’article', 'Sac')
    const field = screen.getByLabelText('Marque (facultatif)')
    fireEvent.focus(field)
    type('Marque (facultatif)', 'addidas')
    fireEvent.click(await screen.findByRole('button', { name: 'Adidas' }))
    expect(screen.queryByText(/BurkiBuy vérifie/)).toBeNull()
    click('Retirer la marque Adidas')
    type('Marque (facultatif)', '  Zindo ')
    click('Proposer « Zindo »')
    expect(screen.getByText(/BurkiBuy vérifie/)).toBeInTheDocument()
    expect(db.rpc).not.toHaveBeenCalledWith('propose_brand', expect.anything())
    click('Garder en brouillon')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('create_product_full', expect.objectContaining({ p_product: expect.objectContaining({ brand_id: 'b9' }) })))
    expect(db.rpc).toHaveBeenCalledWith('propose_brand', { p_name: 'Zindo' })
  })

  it('publie un article : gain affiché, photos envoyées avant la mise en vente', async () => {
    const router = open('/ma-boutique/articles/nouveau', {
      create_product_full: { id: 'p1' },
      category_template: { inherited_from: null, choices: [{ name: 'Taille', values: ['S', 'M', 'L'] }], features: [{ name: 'Matière', list: false, required: false, values: [] }] },
    })
    await screen.findByLabelText('Nom de l’article')
    await screen.findByText(/2 photos au plus/)
    expect(screen.getByText('Aucun choix proposé pour ce type : l’article se vend tel quel.')).toBeInTheDocument()
    click('Publier')
    expect(await screen.findByRole('alert')).toHaveTextContent('Donnez un nom')
    type('Nom de l’article', 'Robe')
    click('Publier')
    expect(await screen.findByRole('alert')).toHaveTextContent('Indiquez un prix')
    type('Prix de vente', '22 500')
    type(/Prix promo/, '18000')
    expect(screen.getByText('17 100 F')).toBeInTheDocument()
    type('Produits', 'c1')
    type('Type de produit', 'c2')
    type('Quantité disponible', '8')
    const file = (n: string) => new File(['x'], n, { type: 'image/png' })
    fireEvent.change(screen.getByTestId('Ajouter des photos'), { target: { files: [file('a.png'), file('b.png'), file('c.png')] } })
    expect(screen.getAllByAltText(/^Photo/)).toHaveLength(2)
    fireEvent.click(await screen.findByLabelText('M'))
    type('Matière (facultatif)', 'Coton')
    click('Publier')
    await waitFor(() => expect(router.state.location.pathname).toBe('/ma-boutique/articles'))
    const calls = db.rpc.mock.calls.map((c) => c[0] as string).filter((n) => ['create_product_full', 'save_shop_product'].includes(n))
    expect(calls).toEqual(['create_product_full', 'save_shop_product'])
    expect(db.rpc).toHaveBeenCalledWith(
      'create_product_full',
      expect.objectContaining({
        p_product: expect.objectContaining({
          name: 'Robe',
          shop_id: 's1',
          category_id: 'c2',
          price_fcfa: 22500,
          promo_price_fcfa: 18000,
          choices: [{ name: 'Taille', color: false, price: false, values: [{ value: 'M', hex: null }] }],
          prices: [],
          features: [{ name: 'Matière', value: 'Coton' }],
        }),
        p_stock: 8,
      }),
    )
    expect(db.rpc).toHaveBeenCalledWith('save_shop_product', { p_product_id: 'p1', p_changes: { status: 'published' } })
    expect(db.insert).toHaveBeenCalledTimes(2)
  })

  it('publier sans catégorie : refusé, rien n’est envoyé (lot C3)', async () => {
    open('/ma-boutique/articles/nouveau', { create_product_full: { id: 'p1' } })
    type(await screen.findByLabelText('Nom de l’article').then(() => 'Nom de l’article'), 'Robe')
    type('Prix de vente', '5000')
    click('Publier')
    expect(await screen.findByText('Choisissez une catégorie (Produits) pour publier cet article.')).toBeInTheDocument()
    expect(db.rpc).not.toHaveBeenCalledWith('create_product_full', expect.anything())
  })

  it('une photo qui ne part pas : l’article reste en brouillon, rien n’est perdu', async () => {
    db.upload.mockResolvedValue({ error: { message: 'réseau' } })
    const router = open('/ma-boutique/articles/nouveau', { create_product_full: { id: 'p1' } })
    type(await screen.findByLabelText('Nom de l’article').then(() => 'Nom de l’article'), 'Robe')
    type('Prix de vente', '5000')
    type('Produits', 'c1')
    fireEvent.change(screen.getByTestId('Ajouter des photos'), { target: { files: [new File(['x'], 'a.png', { type: 'image/png' })] } })
    click('Publier')
    expect(await screen.findByText(/gardé en brouillon/)).toBeInTheDocument()
    expect(db.rpc).not.toHaveBeenCalledWith('save_shop_product', expect.anything())
    await waitFor(() => expect(router.state.location.pathname).toBe('/ma-boutique/articles/p1'))
  })

  const order: SellerOrder = {
    id: 'o1', number: 'BB-000214', status: 'out_for_delivery', fulfillment: 'delivery', handed_by: 'seller', created_at: '2026-12-25T17:14:00Z', confirm_before: null, estimated_at: null, customer: 'Traoré Moussa',
    phone: '+22670000009', address: { city: 'Bobo-Dioulasso', district: 'Belleville' }, note: null, total_fcfa: 28500, discount_fcfa: 0, delivery_fee_fcfa: 1000, paid_fcfa: 0, balance_fcfa: 28500, proof_pending: false,
    money: { items_fcfa: 27500, delivery_fcfa: 1000, commission_rate: 5, commission_fcfa: 1375, earnings_fcfa: 27125 }, actions: ['deliver', 'absent'], cancel_reason: null, steps: {}, items: [],
  }
  it('livraison : le mode de paiement est obligatoire', async () => {
    open('/ma-boutique/commandes/o1', { my_shop_order: order, my_shop_order_step: { ...order, status: 'closed', actions: [] } })
    fireEvent.click(await screen.findByRole('button', { name: 'Livrée' }))
    const dialog = within(screen.getByRole('dialog'))
    fireEvent.click(dialog.getByRole('button', { name: 'Terminer la commande' }))
    expect(db.rpc).not.toHaveBeenCalledWith('my_shop_order_step', expect.anything())
    fireEvent.click(dialog.getByRole('radio', { name: /En espèces/ }))
    fireEvent.click(dialog.getByRole('button', { name: 'Terminer la commande' }))
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('my_shop_order_step', { p_order_id: 'o1', p_action: 'deliver', p_reason: null, p_payment: 'cash' }))
    expect(await screen.findByText('Terminée')).toBeInTheDocument()
  })

  it('refuser demande un motif ; une erreur de la base s’affiche', async () => {
    open('/ma-boutique/commandes/o1', { my_shop_order: { ...order, status: 'received', actions: ['confirm', 'refuse'] }, my_shop_order_step: new Error('Cette commande a changé entre-temps : rechargez-la.') })
    fireEvent.click(await screen.findByRole('button', { name: 'Refuser' }))
    const dialog = within(screen.getByRole('dialog'))
    fireEvent.click(dialog.getByRole('button', { name: 'Refuser' }))
    expect(await screen.findByText('Indiquez un motif.')).toBeInTheDocument()
    fireEvent.change(dialog.getByLabelText('Motif'), { target: { value: 'Plus en stock.' } })
    fireEvent.click(dialog.getByRole('button', { name: 'Refuser' }))
    expect(await screen.findByText(/a changé entre-temps/)).toBeInTheDocument()
  })

  it('argent : versement possible, ou somme due avec la capture à envoyer', async () => {
    open('/ma-boutique/argent')
    expect(await screen.findByRole('link', { name: 'Demander un retrait' })).toHaveAttribute('href', '/ma-boutique/retrait')
    open('/ma-boutique/argent', { my_shop_money: { ...money, available_fcfa: 0, debt_fcfa: 8200, debt_warning: true, debt_reason: { cash_fcfa: 164000, commission_fcfa: 8200, other_fcfa: 0 } } })
    expect(await screen.findByText('Bientôt bloquée')).toBeInTheDocument()
    expect(screen.getByRole('img', { name: '82 % de la limite' })).toBeInTheDocument()
    click('Envoyer')
    expect(await screen.findByText('Ajoutez la capture du paiement.')).toBeInTheDocument()
    fireEvent.change(screen.getByTestId('Capture du paiement'), { target: { files: [new File(['x'], 'c.png', { type: 'image/png' })] } })
    click('Envoyer')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('submit_shop_settlement', { p_amount_fcfa: 8200, p_method: 'orange_money', p_image_path: expect.stringMatching(/^s1\/.+\.webp$/) }))
    expect(db.upload).toHaveBeenCalledWith('shop-payments', expect.stringMatching(/^s1\//))
  })

  it('aucun mot sur la console dans l’espace du vendeur', async () => {
    open('/ma-boutique')
    expect(await screen.findByText('Bien démarrer')).toBeInTheDocument()
    expect(document.body.textContent).not.toMatch(/console/i)
  })

  it('retours : répondre, puis recevoir l’article', async () => {
    const r = {
      id: 'r1', order_id: 'o1', order_item_id: 'i1', order_number: 'BB-000214', stage: 'shop', reason: 'size', wish: 'refund', created_at: '2026-12-24T03:10:00Z', due_at: new Date(Date.now() + 6 * 3_600_000).toISOString(), why: null,
      contest_until: null, decided_at: null, decided_by: null, note: null, received_at: null, closed_at: null, refund_fcfa: 18000, refund_by: 'shop', refund_ref: null, delivered_at: null, client_pays: true,
      shop: { id: 's1', name: 'Awa Mode', city: 'Bobo-Dioulasso', is_platform: false }, item: { name: 'Robe longue', quantity: 1, total_fcfa: 18000, thumb: null, options: 'Taille M, Vert' },
      customer: 'Traoré Moussa', customer_id: null, phone: null as string | null, thread: [{ author: 'client', body: 'Trop serrée', photo: null, at: '2026-12-24T03:10:00Z' }],
    }
    const list = { seller_hours: 48, counts: { to_answer: 1, open: 0, done: 0 }, items: [r] }
    const accepted = { ...r, stage: 'to_receive', decided_by: 'shop', phone: '+22670000003' }
    const router = open('/ma-boutique/retours', { my_shop_returns: list, answer_return: accepted, my_shop_return: accepted, return_step: { ...accepted, stage: 'to_refund' } })
    expect(await screen.findByText(/Trop serrée/)).toBeTruthy()
    expect(screen.getByText(/Sans réponse en 48 h, BurkiBuy décide/)).toBeTruthy()
    click('Envoyer ma réponse')
    expect(db.rpc).not.toHaveBeenCalledWith('answer_return', expect.anything())
    type('Comment vous rendre l’article ?', 'À la boutique')
    click('Envoyer ma réponse')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('answer_return', { p_id: 'r1', p_accept: true, p_note: 'À la boutique' }))
    await waitFor(() => expect(router.state.location.pathname).toBe('/ma-boutique/retours/r1'))
    fireEvent.click(await screen.findByRole('button', { name: 'Article reçu' }))
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Article reçu' }))
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('return_step', { p_id: 'r1', p_step: 'received', p_note: null, p_restock: true }))
  })

  // Lot 4 ---------------------------------------------------------------------------------------------------------
  it('bannière : image retirée, ou réservée aux boutiques vérifiées', async () => {
    open('/ma-boutique/banniere', { my_shop: { ...shop, banner_path: 'boutiques/s1/a.jpg' } })
    expect(await screen.findByAltText('Votre bannière')).toBeInTheDocument()
    click('Retirer')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('update_shop', { p_shop_id: 's1', p_changes: { banner_path: null } }))
  })
  it('bannière : rien à créer quand elle est réservée', async () => {
    open('/ma-boutique/banniere', { my_shop: { ...shop, banner_state: 'verified_only' } })
    expect(await screen.findByText('Réservée aux boutiques vérifiées')).toBeInTheDocument()
    expect(screen.queryByText('Ajouter une bannière')).toBeNull()
  })
  it('bannière : cinq modèles, titre qui suit la fête, enregistrée', async () => {
    open('/ma-boutique/banniere')
    expect(await screen.findAllByRole('button', { name: /^Modèle / })).toHaveLength(5)
    click('Modèle Fêtes')
    click('Tabaski')
    expect(screen.getByLabelText('Titre')).toHaveValue('Bonne fête de Tabaski')
    click('Mettre en ligne')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('save_shop_banner', { p_design: expect.objectContaining({ template: 'holiday', occasion: 'tabaski', title: 'Bonne fête de Tabaski', link: 'newest' }) }))
  })
  it('menu : trois groupes, options coupées cachées, avis sans réponse', async () => {
    open('/ma-boutique', { my_shop_options: { ...options, enabled: { ...options.enabled, codes: false } } })
    const nav = (await screen.findAllByRole('navigation', { name: 'Ma boutique' }))[0]!
    for (const t of ['Vendre', 'Clients', 'Gérer', 'Promotions', 'Ma bannière', 'Mes clients', 'Partager']) expect(nav).toHaveTextContent(t)
    await waitFor(() => expect(nav).not.toHaveTextContent('Codes de réduction'))
    expect(nav).toHaveTextContent('Avis2')
  })
  it('mouvement : détail d’une vente, sans quitter la page', async () => {
    const move = { id: 7, kind: 'order', amount_fcfa: 11875, cash_fcfa: 0, commission_fcfa: 625, created_at: new Date().toISOString(), order_id: 'o1', order_number: 'BB-000048', payout_number: null, available_at: '2027-01-06T10:00:00Z', held_by_return: false, title: 'Chemise faso danfani' }
    const detail = {
      id: 7, kind: 'order', amount_fcfa: 11875, created_at: move.created_at, sales_fcfa: 12500, commission_fcfa: 625, commission_rate: 5, cash_fcfa: 0, order_id: 'o1', number: 'BB-000048', code_fcfa: 500, code: 'AWA10', delivery_fee_fcfa: 1000,
      items: [{ name: 'Chemise faso danfani', quantity: 1, thumb: null, detail: 'L' }], methods: ['orange_money'], paid_at: '2026-12-30T15:12:00Z', handed_at: null, confirmed_at: null, free_at: '2027-01-06T10:00:00Z', free: false, held_by_return: false, release_on_confirm: true,
    }
    open('/ma-boutique/argent', { my_shop_money: { ...money, pending_fcfa: 11875, paid_fcfa: 45600, movements: [move] }, my_shop_movement: detail })
    expect(await screen.findByText('Déjà retiré')).toBeInTheDocument()
    fireEvent.click(await screen.findByRole('button', { name: /Chemise faso danfani/ }))
    const box = await screen.findByRole('dialog', { name: 'Vente BB-000048' })
    await waitFor(() => expect(box).toHaveTextContent('Votre code AWA10'))
    expect(box).toHaveTextContent('Payée, Orange Money')
    expect(box).toHaveTextContent('au plus tard le 06/01/2027')
    expect(db.rpc).toHaveBeenCalledWith('my_shop_movement', { p_id: 7 })
  })
  it('réglages : horaires et pause', async () => {
    open('/ma-boutique/reglages/horaires')
    fireEvent.change(await screen.findByLabelText('Lundi, fermeture'), { target: { value: '20:00' } })
    fireEvent.click(screen.getByLabelText('Samedi'))
    click('Enregistrer')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('update_shop_options', { p_changes: { opening: expect.objectContaining({ 1: ['08:00', '20:00'], 6: null, 7: null }), closed_days: [] } }))
    click('Mettre en pause')
    fireEvent.change(await screen.findByLabelText('Message aux clients (facultatif)'), { target: { value: 'Fermé pour les fêtes.' } })
    fireEvent.click(screen.getAllByRole('button', { name: 'Mettre en pause' }).at(-1)!)
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('set_shop_pause', { p_until: expect.stringMatching(/T08:00:00Z$/), p_message: 'Fermé pour les fêtes.' }))
  })
  it('réglages : une notification coupée, le reste gardé', async () => {
    open('/ma-boutique/reglages/notifications')
    fireEvent.click(await screen.findByLabelText('Avis et questions'))
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('update_shop_options', { p_changes: { muted: ['review'] } }))
  })
  it('promotion sur plusieurs articles, code refusé puis créé', async () => {
    const item = (id: string, name: string, state = 'published') => ({ id, slug: id, name, price_fcfa: 10000, promo_price_fcfa: null, promo_starts_at: null, promo_ends_at: null, category: 'Mode', withdrawn_reason: null, was_published: true, thumb_path: null, state, available: 3, low_stock: false, sold: 0, sizes: 0, colors: 0 })
    open('/ma-boutique/promotions', { my_shop_promotions: [], my_shop_products: { ...products, items: [item('p1', 'Robe'), item('p2', 'Sac'), item('p3', 'Interdit', 'withdrawn')] }, create_shop_promotion: { products: 2 } })
    await screen.findByText('Aucune promotion')
    click('Nouvelle promotion')
    fireEvent.click(await screen.findByText('Sélectionner ces 2 articles'))
    expect(screen.getAllByText(/8\s000\sF/)).toHaveLength(2)
    click('Mettre 2 articles en promotion')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('create_shop_promotion', expect.objectContaining({ p_kind: 'percent', p_value: 20, p_product_ids: ['p1', 'p2'], p_starts_at: null })))
  })
  it('code de réduction : créé à la charge du vendeur', async () => {
    open('/ma-boutique/codes', { my_shop_codes: [] })
    await screen.findByText('Aucun code')
    click('Nouveau code')
    type('Code', 'awa 10')
    click('Créer le code')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('save_shop_code', { p_code: expect.objectContaining({ code: 'AWA10', kind: 'percent', value: 10, active: true }) }))
  })
  it('avis : réponse ; clients : jamais de numéro', async () => {
    const review = { id: 'v1', rating: 4, comment: 'Bonne qualité.', created_at: '2026-12-30T10:54:00Z', reply: null, reply_from: null, author: 'Paul O.', product_id: 'p1', product: 'Robe', thumb: null }
    open('/ma-boutique/avis', { my_shop_reviews: { rating: 4, can_reply: true, counts: { all: 1, unanswered: 1, low: 0, photos: 0 }, items: [review] } })
    fireEvent.click(await screen.findByRole('button', { name: 'Répondre' }))
    type(/Votre réponse/, 'Merci Paul.')
    click('Publier la réponse')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('seller_review_reply', { p_review_id: 'v1', p_reply: 'Merci Paul.' }))
    open('/ma-boutique/clients', { my_shop_customers: { total: 1, returning: 0, basket_fcfa: 26000, items: [{ name: 'Issa K.', city: 'Koudougou', orders: 1, spent_fcfa: 26000, last_at: '2026-12-29T10:00:00Z', loyal: false }] } })
    expect(await screen.findByText('Issa K.')).toBeInTheDocument()
    expect(document.body.textContent).not.toMatch(/\+226/)
  })
  it('partager : lien court et QR code', async () => {
    open('/ma-boutique/partager', { my_shop_share: { slug: 'awa-mode', week: 3, month: 9, orders: 1 } })
    expect((await screen.findAllByText('burkibuy.com/app/awa-mode')).length).toBeGreaterThan(0)
    expect(screen.getByRole('img', { name: 'QR code de la boutique' })).toBeInTheDocument()
  })
})
