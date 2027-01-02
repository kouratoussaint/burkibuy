import '@fontsource/inter/400.css'
import '@fontsource/inter/500.css'
import '@fontsource/inter/600.css'
import '@fontsource/poppins/500.css'
import '@fontsource/poppins/600.css'
import '@fontsource/poppins/700.css'
import './styles/tokens.css'
import './styles/global.css'

import { MutationCache, QueryCache, QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { softenQueryError } from './lib/loadError'
import { playSound } from './lib/fx'
import { type ComponentType, lazy, StrictMode, Suspense } from 'react'
import { createRoot } from 'react-dom/client'
import { createBrowserRouter, Navigate, RouterProvider, useParams } from 'react-router'
import { NAV_ITEMS } from './app/navigation'
import { SiteLayout } from './site/SiteLayout'
import { HomePage } from './site/pages/HomePage'
import { SessionProvider } from './app/session'
import { isConfigured } from './lib/supabase'

/** Page chargée à sa première ouverture : un client ne télécharge jamais la console, et inversement. */
function page<K extends string>(load: () => Promise<Record<K, ComponentType>>, name: K) {
  return lazy(() => load().then((m) => ({ default: m[name] })))
}
const AdminLayout = page(() => import('./app/AdminLayout'), 'AdminLayout')
const AuditPage = page(() => import('./features/audit/AuditPage'), 'AuditPage')
const BadgesPage = page(() => import('./features/shops/BadgesPage'), 'BadgesPage')
const BannersPage = page(() => import('./features/v2/BannersPage'), 'BannersPage')
const AdminBrandsPage = page(() => import('./features/catalog/BrandsPage'), 'BrandsPage')
const CatalogPage = page(() => import('./features/catalog/CatalogPage'), 'CatalogPage')
const CustomersPage = page(() => import('./features/customers/CustomersPage'), 'CustomersPage')
const DashboardPage = page(() => import('./features/dashboard/DashboardPage'), 'DashboardPage')
const DeliveriesPage = page(() => import('./features/deliveries/DeliveriesPage'), 'DeliveriesPage')
const ExpensesPage = page(() => import('./features/expenses/ExpensesPage'), 'ExpensesPage')
const HomeRedirect = page(() => import('./app/HomeRedirect'), 'HomeRedirect')
const LegalAdminPage = page(() => import('./features/legal/LegalAdminPage'), 'LegalAdminPage')
const LoginPage = page(() => import('./features/auth/LoginPage'), 'LoginPage')
const NewOrderPage = page(() => import('./features/orders/NewOrderPage'), 'NewOrderPage')
const NotificationsAdminPage = page(() => import('./features/notifications/NotificationsAdminPage'), 'NotificationsAdminPage')
const OrderDetailPage = page(() => import('./features/orders/OrderDetailPage'), 'OrderDetailPage')
const OrdersPage = page(() => import('./features/orders/OrdersPage'), 'OrdersPage')
const PaymentsHub = page(() => import('./features/payments/PaymentsHub'), 'PaymentsHub')
const CapturesEntry = page(() => import('./features/payments/PaymentsHub'), 'CapturesEntry')
const PayoutsPage = page(() => import('./features/shops/PayoutsPage'), 'PayoutsPage')
const PendingPage = page(() => import('./features/pending/PendingPage'), 'PendingPage')
const ProductEditorPage = page(() => import('./features/catalog/ProductEditorPage'), 'ProductEditorPage')
const PromotionsPage = page(() => import('./features/promotions/PromotionsPage'), 'PromotionsPage')
const ReportsPage = page(() => import('./features/shops/ReportsPage'), 'ReportsPage')
const ReturnsPage = page(() => import('./features/v2/ReturnsPage'), 'ReturnsPage')
const ReviewsAdminPage = page(() => import('./features/reviews/ReviewsAdminPage'), 'ReviewsAdminPage')
const SettingsPage = page(() => import('./features/settings/SettingsPage'), 'SettingsPage')
const ShopFiguresPage = page(() => import('./features/shops/ShopFiguresPage'), 'ShopFiguresPage')
const ShopsPage = page(() => import('./features/shops/ShopsPage'), 'ShopsPage')
const SizeGuidesPage = page(() => import('./features/sizeGuides/SizeGuidesPage'), 'SizeGuidesPage')
const StatsPage = page(() => import('./features/stats/StatsPage'), 'StatsPage')
const StockPage = page(() => import('./features/catalog/StockPage'), 'StockPage')
const SuppliersPage = page(() => import('./features/purchases/SuppliersPage'), 'SuppliersPage')
const TeamPage = page(() => import('./features/users/TeamPage'), 'TeamPage')
const TestDataPage = page(() => import('./features/testdata/TestDataPage'), 'TestDataPage')
const UnsubscribePage = page(() => import('./features/emails/UnsubscribePage'), 'UnsubscribePage')
const BoutiqueLayout = page(() => import('./boutique/BoutiqueLayout'), 'BoutiqueLayout')
const OpenShopPage = page(() => import('./boutique/pages/OpenPage'), 'OpenShopPage')
const OverviewPage = page(() => import('./boutique/pages/OverviewPage'), 'OverviewPage')
const SellerStatsPage = page(() => import('./boutique/pages/StatsPage'), 'SellerStatsPage')
const ShopProductsPage = page(() => import('./boutique/pages/ProductsPage'), 'ProductsPage')
const SellerProductPage = page(() => import('./boutique/pages/ProductPage'), 'SellerProductPage')
const ShopOrdersPage = page(() => import('./boutique/pages/OrdersPage'), 'OrdersPage')
const SellerOrderPage = page(() => import('./boutique/pages/OrderPage'), 'SellerOrderPage')
const ShopReturnsPage = page(() => import('./boutique/pages/ReturnsPage'), 'ShopReturnsPage')
const MoneyPage = page(() => import('./boutique/pages/MoneyPage'), 'MoneyPage')
const PayoutPage = page(() => import('./boutique/pages/PayoutPage'), 'PayoutPage')
const BadgePage = page(() => import('./boutique/pages/BadgePage'), 'BadgePage')
const PromotionsShopPage = page(() => import('./boutique/pages/SellPages'), 'PromotionsPage')
const CodesPage = page(() => import('./boutique/pages/SellPages'), 'CodesPage')
const ShopBannerPage = page(() => import('./boutique/pages/SellPages'), 'ShopBannerPage')
const ShopReviewsPage = page(() => import('./boutique/pages/ClientPages'), 'ReviewsPage')
const ShopQuestionsPage = page(() => import('./boutique/pages/ClientPages'), 'ShopQuestionsPage')
const ShopCustomersPage = page(() => import('./boutique/pages/ClientPages'), 'ShopCustomersPage')
const SharePage = page(() => import('./boutique/pages/SharePage'), 'SharePage')
const SellerHelpPage = page(() => import('./boutique/pages/SellerHelpPage'), 'SellerHelpPage')
const ShortLinkPage = page(() => import('./site/pages/ShortLinkPage'), 'ShortLinkPage')
const ShopSettingsPage = page(() => import('./boutique/pages/SettingsPage'), 'ShopSettingsPage')
const LegalPage = lazy(() => import('./features/legal/LegalPage').then((m) => ({ default: m.LegalPage })))
const RayonsPage = page(() => import('./site/pages/ListPages'), 'RayonsPage')
const RayonPage = page(() => import('./site/pages/ListPages'), 'RayonPage')
const BrandsPage = page(() => import('./site/pages/ListPages'), 'BrandsPage')
const SiteShopsPage = page(() => import('./site/pages/ListPages'), 'ShopsPage')
const SearchPage = page(() => import('./site/pages/SearchPage'), 'SearchPage')
const ProductPage = page(() => import('./site/pages/ProductPage'), 'ProductPage')
const ShopPage = page(() => import('./site/pages/ShopPage'), 'ShopPage')
const CartPage = page(() => import('./site/pages/CartPage'), 'CartPage')
const CheckoutPage = page(() => import('./site/pages/CheckoutPage'), 'CheckoutPage')
const OrderPage = page(() => import('./site/pages/OrderPage'), 'OrderPage')
const SeasonPage = page(() => import('./site/pages/SeasonPage'), 'SeasonPage')
const DailyOfferPage = page(() => import('./site/pages/DailyOfferPage'), 'DailyOfferPage')
const AccountPage = page(() => import('./site/pages/AccountPage'), 'AccountPage')
const ReturnPage = page(() => import('./site/pages/ReturnPage'), 'ReturnPage')
const TrackPage = page(() => import('./site/pages/HelpPages'), 'TrackPage')
const HelpPage = page(() => import('./site/pages/HelpPages'), 'HelpPage')
const NotFoundPage = page(() => import('./site/pages/HelpPages'), 'NotFoundPage')

/** Anciennes adresses, en ligne le 25/12/2026. */
const OldRayon = () => <Navigate to={`/produits/${useParams().slug}`} replace />

const queryClient = new QueryClient({
  defaultOptions: { queries: { retry: 2, refetchOnWindowFocus: false } },
  // Lot C1 : jamais de texte du programme à l'écran ; l'erreur est signalée à l'équipe technique.
  queryCache: new QueryCache({ onError: (e, q) => softenQueryError(e, q.queryKey) }),
  // Lot R3 : dans la console, une action refusée joue le son d'erreur ; le site des clients reste silencieux.
  mutationCache: new MutationCache({
    onError: () => {
      if (document.querySelector('.v3-shell')) playSound('err')
    },
  }),
})

const router = createBrowserRouter(
  [
    { path: '/connexion', element: <LoginPage /> },
    // Pages publiques, sans connexion (lot 9.3) : adresses à donner à Google Play.
    { path: '/cgu', element: <LegalPage id="cgu" /> },
    { path: '/confidentialite', element: <LegalPage id="confidentialite" /> },
    { path: '/suppression-compte', element: <LegalPage id="suppression-compte" /> },
    { path: '/conditions-vendeurs', element: <LegalPage id="vendeurs" /> },
    { path: '/desabonnement', element: <UnsubscribePage /> },
    // « Ma boutique » (B22) : mêmes adresses que dans l'application, pour que les notifications ouvrent la bonne page.
    {
      path: '/ma-boutique',
      element: <BoutiqueLayout />,
      children: [
        { index: true, element: <OverviewPage /> },
        { path: 'statistiques', element: <SellerStatsPage /> },
        { path: 'articles', element: <ShopProductsPage /> },
        { path: 'articles/nouveau', element: <SellerProductPage /> },
        { path: 'articles/:id', element: <SellerProductPage /> },
        { path: 'commandes', element: <ShopOrdersPage /> },
        { path: 'commandes/:id', element: <SellerOrderPage /> },
        { path: 'retours', element: <ShopReturnsPage /> },
        { path: 'retours/:id', element: <ShopReturnsPage /> },
        { path: 'argent', element: <MoneyPage /> },
        { path: 'retraits', element: <Navigate to="/ma-boutique/argent" replace /> },
        { path: 'retrait', element: <PayoutPage /> },
        // Anciennes adresses (mot « versement », avant le 29/12/2026).
        { path: 'versements', element: <Navigate to="/ma-boutique/argent" replace /> },
        { path: 'versement', element: <Navigate to="/ma-boutique/retrait" replace /> },
        { path: 'badge', element: <BadgePage /> },
        { path: 'promotions', element: <PromotionsShopPage /> },
        { path: 'codes', element: <CodesPage /> },
        { path: 'banniere', element: <ShopBannerPage /> },
        { path: 'avis', element: <ShopReviewsPage /> },
        { path: 'questions', element: <ShopQuestionsPage /> },
        { path: 'clients', element: <ShopCustomersPage /> },
        { path: 'partager', element: <SharePage /> },
        { path: 'aide', element: <SellerHelpPage /> },
        { path: 'reglages', element: <ShopSettingsPage /> },
        { path: 'reglages/:section', element: <ShopSettingsPage /> },
        // Adresses de l'application, ouvertes depuis une notification.
        { path: 'horaires', element: <Navigate to="/ma-boutique/reglages/horaires" replace /> },
        { path: 'commandes-et-stock', element: <Navigate to="/ma-boutique/reglages/commandes" replace /> },
        { path: 'notifications', element: <Navigate to="/ma-boutique/reglages/notifications" replace /> },
        { path: 'compte-de-retrait', element: <Navigate to="/ma-boutique/reglages/compte" replace /> },
        { path: '*', element: <Navigate to="/ma-boutique" replace /> },
      ],
    },
    // Site des clients (B22) : ouvert à tous.
    {
      element: <SiteLayout />,
      children: [
        { path: '/', element: <HomePage /> },
        { path: '/produits', element: <RayonsPage /> },
        { path: '/produits/:slug', element: <RayonPage /> },
        { path: '/rayons', element: <Navigate to="/produits" replace /> },
        { path: '/rayon/:slug', element: <OldRayon /> },
        { path: '/recherche', element: <SearchPage /> },
        { path: '/article/:slug', element: <ProductPage /> },
        { path: '/vente-de-saison', element: <SeasonPage /> },
        { path: '/offre-du-jour', element: <DailyOfferPage /> },
        { path: '/marques', element: <BrandsPage /> },
        { path: '/boutiques', element: <SiteShopsPage /> },
        { path: '/boutique/:id', element: <ShopPage /> },
        { path: '/ma-boutique/ouvrir', element: <OpenShopPage /> },
        { path: '/panier', element: <CartPage /> },
        { path: '/valider', element: <CheckoutPage /> },
        { path: '/commande/:id', element: <OrderPage /> },
        { path: '/compte', element: <AccountPage /> },
        { path: '/compte/retours/:id', element: <ReturnPage /> },
        { path: '/compte/:page', element: <AccountPage /> },
        { path: '/suivi', element: <TrackPage /> },
        { path: '/aide', element: <HelpPage /> },
        // Lien court d'une boutique (burkibuy.com/app/nom) ; les adresses du site passent avant.
        { path: '/:slug', element: <ShortLinkPage /> },
        { path: '*', element: <NotFoundPage /> },
      ],
    },
    // Console : mêmes adresses qu'avant, son accueil est /console.
    {
      element: <AdminLayout />,
      children: [
        { path: '/console', element: <HomeRedirect /> },
        { path: 'utilisateurs', element: <TeamPage /> },
        { path: 'vendeurs', element: <ShopsPage /> },
        { path: 'signalements', element: <ReportsPage /> },
        { path: 'badges', element: <BadgesPage /> },
        { path: 'retraits', element: <PayoutsPage /> },
        { path: 'versements', element: <Navigate to="/retraits" replace /> },
        { path: 'chiffres-boutiques', element: <ShopFiguresPage /> },
        { path: 'catalogue', element: <CatalogPage /> },
        { path: 'catalogue/marques', element: <AdminBrandsPage /> },
        { path: 'catalogue/produits/:id', element: <ProductEditorPage /> },
        { path: 'commandes', element: <OrdersPage /> },
        { path: 'commandes/nouvelle', element: <NewOrderPage /> },
        { path: 'commandes/:id', element: <OrderDetailPage /> },
        { path: 'notifications', element: <NotificationsAdminPage /> },
        { path: 'avis', element: <ReviewsAdminPage /> },
        { path: 'donnees-test', element: <TestDataPage /> },
        { path: 'parametres', element: <SettingsPage /> },
        { path: 'livraisons', element: <DeliveriesPage /> },
        { path: 'paiements', element: <PaymentsHub /> },
        { path: 'stock', element: <StockPage /> },
        { path: 'guides-tailles', element: <SizeGuidesPage /> },
        { path: 'promotions', element: <PromotionsPage /> },
        { path: 'journal', element: <AuditPage /> },
        { path: 'clients', element: <CustomersPage /> },
        { path: 'tableau-de-bord', element: <DashboardPage /> },
        { path: 'statistiques', element: <StatsPage /> },
        { path: 'depenses', element: <ExpensesPage /> },
        { path: 'fournisseurs', element: <SuppliersPage /> },
        { path: 'textes-juridiques', element: <LegalAdminPage /> },
        // Lot C2 : captures à vérifier, entrée à part ; Paiements devient « Encaissements et caisse ».
        { path: 'captures', element: <CapturesEntry /> },
        { path: 'retours', element: <ReturnsPage /> },
        { path: 'accueil-boutique', element: <BannersPage /> },
        ...NAV_ITEMS.filter((i) => i.milestone && i.path !== '/').map((i) => ({
          path: i.path.slice(1),
          element: <PendingPage />,
        })),
      ],
    },
  ],
  { basename: import.meta.env.BASE_URL.replace(/\/$/, '') || '/' },
)

const root = document.getElementById('root')
if (!root) throw new Error('Élément #root introuvable')

// Onglet resté ouvert pendant une mise à jour : les anciennes pages n'existent plus, on recharge (une fois par minute au plus).
window.addEventListener('vite:preloadError', (event) => {
  try {
    if (Date.now() - Number(sessionStorage.getItem('bb.recharge') ?? 0) < 60000) return
    sessionStorage.setItem('bb.recharge', String(Date.now()))
  } catch {
    return
  }
  event.preventDefault()
  window.location.reload()
})

createRoot(root).render(
  <StrictMode>
    {isConfigured ? (
      <QueryClientProvider client={queryClient}>
        <SessionProvider>
          <Suspense fallback={<p className="mm-center">Chargement…</p>}>
            <RouterProvider router={router} />
          </Suspense>
        </SessionProvider>
      </QueryClientProvider>
    ) : (
      <p className="mm-center">
        Configuration manquante : renseigner VITE_SUPABASE_URL et VITE_SUPABASE_PUBLISHABLE_KEY.
      </p>
    )}
  </StrictMode>,
)
