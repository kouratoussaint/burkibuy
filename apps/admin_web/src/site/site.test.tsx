import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import type { ReactNode } from 'react'
import { createMemoryRouter, RouterProvider } from 'react-router'
import { vi } from 'vitest'
import type { Card, Menu } from './api'
import { CartPage } from './pages/CartPage'
import { HomePage } from './pages/HomePage'
import { AccountPage } from './pages/AccountPage'
import { AccountSettings } from './pages/AccountSettings'
import { ProductPage } from './pages/ProductPage'
import { SearchPage } from './pages/SearchPage'
import { ShopPage } from './pages/ShopPage'
import { SiteLayout } from './SiteLayout'

const db = vi.hoisted(() => ({ rpc: vi.fn(), auth: { getSession: vi.fn(), signInAnonymously: vi.fn() } }))
vi.mock('../lib/supabase', () => ({
  supabase: {
    rpc: db.rpc,
    auth: db.auth,
    storage: { from: () => ({ getPublicUrl: (p: string) => ({ data: { publicUrl: `https://img/${p}` } }) }) },
    from: () => {
      const q = { select: () => q, eq: () => q, is: () => q, order: () => q, maybeSingle: async () => ({ data: null, error: null }), then: (f: (r: unknown) => void) => f({ data: [], error: null }) }
      return q
    },
  },
}))
const who = vi.hoisted(() => ({ session: null as null | { user: { id: string; email?: string; is_anonymous?: boolean } }, permissions: new Set<string>(), signOut: vi.fn(async () => {}) }))
vi.mock('../app/session-context', () => ({ useSession: () => ({ ...who, loading: false, permissionsLoading: false }) }))

const card = (o: Partial<Card> = {}): Card => ({
  id: 'p1', slug: 'savon', name: 'Savon noir', brand: null, thumb: null, shop_id: 's1', shop: 'Karité du Nord', shop_city: 'Ouagadougou', verified: true,
  price: 3000, regular: 3900, on_promo: true, varies: false, ends_at: null, sold_percent: null, rating: 4.5, reviews: 12, sold: null, in_stock: true,
  variant_id: 'v1', today: true, lead_hours: 6, ...o,
})
const menu: Menu = {
  categories: [{ id: 'c1', parent_id: null, slug: 'beaute-sante', name: 'Beauté et santé', image_path: null, description: null, count: 1 }],
  brands: [],
  settings: { 'address.cities': ['Ouagadougou', 'Banfora'], 'delivery.lead_hours': { Ouagadougou: 6 }, 'delivery.default_lead_hours': 24, 'site.budget_price': 4000, 'product.reassurance': [{ title: 'Paiement rapide', subtitle: 'Mobile money' }, { title: 'Retour et échange sous {jours_retour} jours accepté', subtitle: 'Non utilisé' }, { title: 'Votre achat est protégé', subtitle: 'Remboursement' }] },
  loyalty: false,
  delivery_from: 1000,
}
const empty = { banners: [], flash: [], best: [], new: [], reco: [], blocks: [], shops: [], trending: [], total: 0 }
const facets = { categories: [], brands: [], colors: [], price: { min: 1, max: 2 }, rating4: 0, rating3: 0, quick: 1, pickup: 0, verified: 0, promo: 0, stock: 1 }

function open(path: string, page: ReactNode, replies: Record<string, unknown>, at = path) {
  db.rpc.mockImplementation(async (name: string) => {
    const all: Record<string, unknown> = { site_menu: menu, ...replies }
    return { data: all[name] ?? null, error: null }
  })
  const router = createMemoryRouter([{ element: <SiteLayout />, children: [{ path: path.split('?')[0], element: page }, { path: '*', element: <p>autre page</p> }] }], { initialEntries: [at] })
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  )
  return router
}

describe('Site des clients', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    localStorage.clear()
    who.session = null
    who.permissions = new Set()
    vi.stubGlobal('matchMedia', () => ({ matches: true }))
    vi.stubGlobal('scrollTo', vi.fn())
    db.auth.getSession.mockResolvedValue({ data: { session: null } })
    db.auth.signInAnonymously.mockResolvedValue({ error: null })
  })

  it('accueil sans article : les rayons, rien d’inventé, aucun mot sur la console', async () => {
    open('/', <HomePage />, { site_home: empty })
    expect(await screen.findByText('Les premiers articles arrivent')).toBeInTheDocument()
    expect(screen.getAllByText('Beauté et santé').length).toBeGreaterThan(0)
    expect(screen.queryByText('Ventes flash', { selector: 'h2' })).toBeNull()
    expect(screen.queryByText('Marques')).toBeNull()
    expect(document.body.textContent).not.toMatch(/console/i)
    expect(screen.getByText('Développé par FasoSoft')).toBeInTheDocument()
  })

  it('l’équipe retrouve la console dans son menu', async () => {
    who.session = { user: { id: 'u1', email: 'moussa@exemple.bf' } }
    who.permissions = new Set(['orders.read'])
    open('/', <HomePage />, { site_home: empty, get_cart: { items: [], total_fcfa: 0, complete: false } })
    fireEvent.click(await screen.findByRole('button', { name: /Mon compte/ }))
    expect(screen.getByRole('link', { name: 'Console d’administration' })).toHaveAttribute('href', '/console')
  })

  it('accueil : ni cœur ni panier sur les articles (B59)', async () => {
    open('/', <HomePage />, { site_home: { ...empty, reco: [card()], best: [card()], total: 1 } })
    expect((await screen.findAllByRole('link', { name: /Savon noir/ })).length).toBeGreaterThan(0)
    expect(screen.queryByRole('button', { name: /Savon noir/ })).toBeNull()
  })

  it('premier ajout d’un visiteur : session invitée, puis ajout ; un favori demande un compte', async () => {
    open('/recherche', <SearchPage />, { site_search: { total: 1, page: 1, size: 20, items: [card()], category: null, facets }, add_to_cart: 'i1' })
    fireEvent.click(await screen.findByRole('button', { name: 'Ajouter Savon noir au panier' }))
    expect(await screen.findByText('Savon noir est dans votre panier.')).toBeInTheDocument()
    expect(db.auth.signInAnonymously).toHaveBeenCalledOnce()
    expect(db.rpc).toHaveBeenCalledWith('add_to_cart', { p_product_id: 'p1', p_lines: [{ variant_id: 'v1', quantity: 1 }] })
    fireEvent.click(screen.getByRole('button', { name: 'Ajouter Savon noir aux favoris' }))
    expect(within(screen.getByRole('dialog')).getByRole('button', { name: 'Créer un compte' })).toBeInTheDocument()
  })

  it('accueil : « Recommandé pour vous » suit les goûts ; sans eux, les recommandés habituels', async () => {
    localStorage.setItem('bb.vus', '["p9"]')
    open('/', <HomePage />, { site_home: { ...empty, total: 2, reco: [card({ id: 'p2', slug: 'robe', name: 'Robe' })] }, site_feed: [card({ id: 'p3', slug: 'ordi', name: 'Ordinateur' })] })
    expect(await screen.findByText('Ordinateur')).toBeInTheDocument()
    expect(screen.queryByText('Robe')).toBeNull()
    expect(db.rpc).toHaveBeenCalledWith('site_feed', { p_city: 'Ouagadougou', p_seen: ['p9'], p_limit: 12 })
  })

  it('catégorie ouverte : comptée pour un compte, jamais pour un visiteur', async () => {
    const replies = { site_search: { total: 1, page: 1, size: 20, items: [card()], category: null, facets } }
    open('/recherche', <SearchPage />, replies, '/recherche?produits=beaute-sante')
    await screen.findByText('Savon noir')
    expect(db.rpc).not.toHaveBeenCalledWith('log_interest', expect.anything())
    cleanup()
    who.session = { user: { id: 'u1', email: 'awa@exemple.bf' } }
    open('/recherche', <SearchPage />, replies, '/recherche?produits=beaute-sante')
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('log_interest', { p_product: null, p_category: 'c1' }))
  })

  it('accueil : note et ventes sur la carte, sans le nombre d’avis', async () => {
    open('/', <HomePage />, { site_home: { ...empty, total: 2, reco: [card({ sold: 0, rating: null, reviews: 0 }), card({ id: 'p2', slug: 'robe', name: 'Robe', sold: 3 })] } })
    const [first, second] = [await screen.findByText('Savon noir'), await screen.findByText('Robe')].map((e) => e.closest('article')!)
    expect(within(first!).getByRole('img', { name: 'Pas encore noté' })).toBeInTheDocument()
    expect(first).toHaveTextContent('0 vendu')
    expect(second).toHaveTextContent('4,53 vendus')
    expect(second).not.toHaveTextContent('(12)')
  })

  it('fiche : note, avis, ventes, description après la quantité ; « Modifier » pour le vendeur de l’article seulement', async () => {
    const product = {
      ...card({ sold: 7 }), description: 'Savon au karité.', brand_slug: null, available: 5, published_at: null, path: [], media: [], size_guide: null,
      variants: [{ id: 'v1', size: null, color: null, hex: null, material: null, available: true, regular: 3900, price: 3000 }],
      seller: { id: 's1', name: 'Karité du Nord', logo_path: null, city: 'Ouagadougou', district: null, rating: null, reviews: 0, is_platform: false },
      return_days: 7, pickup: false, delivery_fee: 1000, same_shop: [], similar: [],
    }
    open('/article/savon', <ProductPage />, { site_product: product })
    expect(await screen.findByText('12 avis')).toBeInTheDocument()
    expect(screen.getByText('7 vendus')).toBeInTheDocument()
    expect(screen.getByText('Savon au karité.').compareDocumentPosition(screen.getByText('Votre achat est protégé')) & Node.DOCUMENT_POSITION_PRECEDING).toBeTruthy()
    // Textes de la console, délai de la boutique ; espèces seulement si elle les accepte.
    expect(screen.getByText('Retour et échange sous 7 jours accepté')).toBeInTheDocument()
    expect(screen.queryByText('Espèces acceptées à la livraison')).not.toBeInTheDocument()
    expect(screen.queryByRole('link', { name: 'Modifier cet article' })).not.toBeInTheDocument()
    cleanup()
    open('/article/savon', <ProductPage />, { site_product: { ...product, seller: { ...product.seller, cod: true } } })
    expect(await screen.findByText('Espèces acceptées à la livraison')).toBeInTheDocument()
    cleanup()
    who.session = { user: { id: 'u1' } }
    open('/article/savon', <ProductPage />, { site_product: product, my_shop: { id: 's1', name: 'Karité du Nord' } })
    expect(await screen.findByRole('link', { name: 'Modifier cet article' })).toHaveAttribute('href', '/ma-boutique/articles/p1')
    cleanup()
    who.permissions = new Set(['catalog.manage'])
    open('/article/savon', <ProductPage />, { site_product: { ...product, seller: { ...product.seller, is_platform: true } }, my_shop: null })
    expect(await screen.findByRole('link', { name: 'Modifier cet article' })).toHaveAttribute('href', '/catalogue/produits/p1')
  })

  it('un article à options ouvre sa fiche au lieu d’être ajouté', async () => {
    const router = open('/recherche', <SearchPage />, { site_search: { total: 1, page: 1, size: 20, items: [card({ variant_id: null })], category: null, facets } })
    fireEvent.click(await screen.findByRole('button', { name: 'Choisir les options de Savon noir' }))
    await waitFor(() => expect(router.state.location.pathname).toBe('/article/savon'))
    expect(db.rpc).not.toHaveBeenCalledWith('add_to_cart', expect.anything())
  })

  it('résultats : un filtre change l’adresse et la demande au serveur', async () => {
    const router = open('/recherche?q=savon', <SearchPage />, { site_search: { total: 1, page: 1, size: 20, items: [card()], category: null, facets } })
    expect(await screen.findByRole('heading', { level: 1, name: /^1 résultat pour « savon »/ })).toBeInTheDocument()
    expect(db.rpc).toHaveBeenCalledWith('log_search', { p_term: 'savon' })
    fireEvent.click(screen.getByRole('checkbox', { name: /Boutique vérifiée/ }))
    await waitFor(() => expect(router.state.location.search).toBe('?q=savon&verifiee=1'))
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('site_search', { p: expect.objectContaining({ q: 'savon', verified: true, city: 'Ouagadougou' }) }))
    fireEvent.click(screen.getByRole('button', { name: 'Retirer le filtre Boutique vérifiée' }))
    await waitFor(() => expect(router.state.location.search).toBe('?q=savon'))
  })

  it('panier : remises, une livraison par vendeur, et une ligne en erreur bloque la commande', async () => {
    who.session = { user: { id: 'g1', is_anonymous: true } }
    const line = (id: string, shop: string, total: number | null) => ({
      id, product_id: id, title: `Article ${id}`, error: total == null ? 'Article épuisé.' : null, quote: total == null ? null : { total_fcfa: total },
      lines: [{ variant_id: `v${id}`, quantity: 1, size: null, color_name: null }],
      shop: { id: shop, name: `Boutique ${shop}`, city: 'Ouagadougou', district: null, logo_path: null, verified: false, is_platform: false, pickup: false },
    })
    open('/panier', <CartPage />, {
      get_cart: { items: [line('p1', 'A', 3000), line('p2', 'B', null)], total_fcfa: 3000, complete: false },
      site_products: [card()],
      site_search: { total: 0, page: 1, size: 12, items: [], category: null, facets },
    })
    expect(await screen.findByText(/chez 2 vendeurs/)).toBeInTheDocument()
    expect(await screen.findByText('Remises')).toBeInTheDocument()
    expect(screen.getByRole('alert')).toHaveTextContent('Article épuisé.')
    expect(screen.queryByRole('link', { name: 'Commander' })).toBeNull()
  })

  it('boutique : catégories principales, types sous la catégorie choisie, bannière et avis', async () => {
    const id = '594b0c78-c1a4-4d82-9848-c4d36fcb6337'
    const page = {
      id, name: 'FS SHOP', city: 'Bobo-Dioulasso', district: 'Belle-Ville', logo_path: null, verified: true, pickup: true, rating: 4.5, reviews: 1, products: 5, thumbs: [], created_at: '2026-12-01T10:00:00Z',
      description: 'Boutique générale.', is_platform: false, return_days: 7, banner: 'boutiques/x/b.jpg',
      groups: [{ id: 'g1', slug: 'mode', name: 'Mode', count: 3 }, { id: 'g2', slug: 'maison', name: 'Maison', count: 2 }],
      rayons: [{ id: 't1', slug: 'robes', name: 'Robes', count: 2, parent: 'mode' }, { id: 't2', slug: 'sacs', name: 'Sacs', count: 1, parent: 'mode' }, { id: 't3', slug: 'cuisine', name: 'Cuisine', count: 2, parent: 'maison' }],
      avis: [{ id: 'r1', rating: 5, comment: 'Très bien.', author: 'Mariam S.', created_at: '2026-12-20T10:00:00Z', product: 'Robe', slug: 'robe', photos: [], reply: null }],
    }
    const router = open('/boutique/:id', <ShopPage />, { site_shop: page, site_search: { total: 0, size: 24, items: [], facets } }, `/boutique/${id}`)
    const nav = await screen.findByRole('navigation', { name: 'Catégories de la boutique' })
    expect(within(nav).getAllByRole('button').map((b) => b.textContent)).toEqual(['Tout5', 'Mode3', 'Maison2'])
    expect(screen.getByAltText('Bannière de FS SHOP')).toHaveAttribute('src', 'https://img/boutiques/x/b.jpg')
    fireEvent.click(within(nav).getByRole('button', { name: /Mode/ }))
    expect(router.state.location.search).toBe('?produits=mode')
    fireEvent.click(await within(nav).findByRole('button', { name: /Robes/ }))
    expect(router.state.location.search).toBe('?produits=robes')
    expect(within(nav).getByRole('button', { name: /Robes/ })).toHaveAttribute('aria-pressed', 'true')
    fireEvent.click(screen.getByRole('button', { name: /lire les 1 avis/ }))
    expect(await screen.findByText('Très bien.')).toBeInTheDocument()
  })

  it('« Promo » : toutes les promotions, anciens liens « Ventes flash » compris', async () => {
    open('/recherche', <SearchPage />, { site_search: { total: 1, page: 1, size: 20, items: [card()], category: null, facets } }, '/recherche?flash=1')
    expect(await screen.findByRole('heading', { name: 'Promo' })).toBeInTheDocument()
    expect(db.rpc).toHaveBeenCalledWith('site_search', { p: expect.objectContaining({ promo: true }) })
    expect(document.body.textContent).not.toMatch(/ventes? flash/i)
  })

  it('article : image en plein écran, téléchargement coupé par la console', async () => {
    const product = {
      ...card({ sold: 7 }), description: 'Savon au karité.', brand_slug: null, available: 5, published_at: null, path: [], media: [{ path: 'products/p1/a.webp', alt: null, color: null }, { path: 'products/p1/b.webp', alt: null, color: null }], size_guide: null,
      variants: [{ id: 'v1', size: null, color: null, hex: null, material: null, available: true, regular: 3900, price: 3000 }],
      seller: { id: 's1', name: 'Karité du Nord', logo_path: null, city: 'Ouagadougou', district: null, rating: null, reviews: 0, is_platform: false },
      return_days: 7, pickup: false, delivery_fee: 1000, same_shop: [], similar: [],
    }
    const off = { ...menu, settings: { ...menu.settings, 'product.image_download': false } }
    open('/article/savon', <ProductPage />, { site_product: product })
    fireEvent.click(await screen.findByRole('button', { name: /agrandir l’image/ }))
    const view = screen.getByRole('dialog', { name: /Images/ })
    expect(within(view).getByRole('button', { name: 'Télécharger' })).toBeInTheDocument()
    fireEvent.keyDown(document, { key: 'Escape' })
    expect(screen.queryByRole('dialog')).toBeNull()
    cleanup()
    open('/article/savon', <ProductPage />, { site_product: product, site_menu: off })
    fireEvent.click(await screen.findByRole('button', { name: /agrandir l’image/ }))
    expect(within(screen.getByRole('dialog')).queryByRole('button', { name: 'Télécharger' })).toBeNull()
  })

  const cartShop = { id: 's1', name: 'Karité du Nord', city: 'Ouagadougou', district: null, logo_path: null, verified: true, is_platform: false, pickup: true, cod: true }
  const cart = (total: number, rules: object) => ({
    items: [{ id: 'i1', product_id: 'p1', title: 'Savon noir', lines: [{ quantity: 1, size: null, color_name: null }], quote: { total_fcfa: total }, error: null, shop: cartShop }],
    total_fcfa: total,
    complete: true,
    rules,
  })

  it('panier (lot 5) : minimum d’une boutique puis livraison offerte', async () => {
    who.session = { user: { id: 'u1' } }
    open('/panier', <CartPage />, { get_cart: cart(1500, { min_shop: 2000, free_min: 25000, free_cities: [] }) })
    expect(await screen.findByText(/Commande minimum/)).toHaveTextContent('Il manque 500 F chez cette boutique.')
    expect(screen.queryByRole('link', { name: 'Commander' })).toBeNull()
    expect(screen.getByText('Complétez ou retirez Karité du Nord pour valider.')).toBeInTheDocument()
    cleanup()
    open('/panier', <CartPage />, { get_cart: cart(12500, { min_shop: 2000, free_min: 25000, free_cities: ['Ouagadougou'] }) })
    expect(await screen.findByText(/la livraison est offerte à Ouagadougou/)).toHaveTextContent('Encore 12 500 F chez Karité du Nord')
    expect(screen.getByRole('link', { name: 'Commander' })).toBeInTheDocument()
    cleanup()
    open('/panier', <CartPage />, { get_cart: cart(30000, { min_shop: 0, free_min: 25000, free_cities: [] }) })
    expect(await screen.findByText('Livraison offerte à Ouagadougou')).toBeInTheDocument()
    expect(screen.getByText('Offerte')).toBeInTheDocument()
  })

  it('bandeau et maintenance (lot 5) : l’équipe garde le site', async () => {
    const news = { ...menu, settings: { ...menu.settings, 'app.notice': { on: true, text: 'Fermé le 1er janvier', color: 'red', link: 'shops' } } }
    open('/', <HomePage />, { site_home: empty, site_menu: news })
    expect(await screen.findByRole('link', { name: 'Fermé le 1er janvier' })).toHaveAttribute('href', '/boutiques')
    fireEvent.click(screen.getByRole('button', { name: 'Fermer le message' }))
    expect(screen.queryByText('Fermé le 1er janvier')).toBeNull()
    cleanup()
    sessionStorage.clear()
    const off = { ...menu, settings: { ...menu.settings, 'app.maintenance': { on: true, message: 'Travaux', until: '2026-12-31T06:00:00Z' } } }
    open('/', <HomePage />, { site_home: empty, site_menu: off })
    expect(await screen.findByRole('heading', { name: 'BurkiBuy s’améliore' })).toBeInTheDocument()
    expect(screen.getByText('31/12/2026 à 06:00')).toBeInTheDocument()
    expect(screen.queryByText('Les premiers articles arrivent')).toBeNull()
    cleanup()
    who.session = { user: { id: 'u1', email: 'moussa@exemple.bf' } }
    who.permissions = new Set(['orders.read'])
    open('/', <HomePage />, { site_home: empty, site_menu: off })
    expect(await screen.findByText('Les premiers articles arrivent')).toBeInTheDocument()
  })

  const noPrefs = {
    get_cart: { items: [], total_fcfa: 0, complete: false },
    my_shopping_preferences: { payment: 'ask', city: null, address_id: null },
    set_my_shopping_preferences: { payment: 'cod', city: null, address_id: null },
    get_my_notification_preferences: { orders: true, favorites: true },
  }

  it('réglages (CB-10) : une ligne par choix, chacun part tout de suite', async () => {
    who.session = { user: { id: 'u1', email: 'a@b.bf' } }
    open('/compte/reglages', <AccountSettings />, noPrefs)
    // Pas de programme de fidélité : pas de ligne « Points ».
    expect(await screen.findByText('5 sur 5 activées')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Modifier : Paiement préféré' }))
    fireEvent.click(screen.getByRole('radio', { name: /À la livraison/ }))
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('set_my_shopping_preferences', { p_payment: 'cod' }))
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull())
    expect(screen.getByText('À la livraison')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Choisir : Notifications' }))
    fireEvent.click(screen.getByRole('switch', { name: 'Mes favoris' }))
    await waitFor(() => expect(db.rpc).toHaveBeenCalledWith('set_my_notification_preferences', { p_prefs: { favorites: false } }))
  })

  it('compte (CB-9) : espaces de travail en tête selon les droits, déconnexion confirmée', async () => {
    who.session = { user: { id: 'u1', email: 'a@b.bf' } }
    who.permissions = new Set(['orders.read'])
    open('/compte', <AccountPage />, { ...noPrefs, console_overview: { to_confirm: 2, proofs: 1 }, console_header: { returns_open: 1 }, my_shop: null })
    const nav = await screen.findByRole('navigation', { name: 'Mon compte' })
    const links = within(nav).getAllByRole('link').map((l) => l.textContent)
    expect(links[0]).toContain('Console d’administration')
    expect(links.some((l) => l?.includes('Ma boutique'))).toBe(false)
    expect(await within(nav).findByLabelText('4 à traiter')).toBeInTheDocument()
    fireEvent.click(within(nav).getByRole('button', { name: 'Se déconnecter' }))
    const box = screen.getByRole('dialog', { name: 'Se déconnecter ?' })
    fireEvent.click(within(box).getByRole('button', { name: 'Rester connecté' }))
    expect(screen.queryByRole('dialog')).toBeNull()
    expect(who.signOut).not.toHaveBeenCalled()
    fireEvent.click(within(nav).getByRole('button', { name: 'Se déconnecter' }))
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Se déconnecter' }))
    await waitFor(() => expect(who.signOut).toHaveBeenCalledOnce())
  })
})
