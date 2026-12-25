import { ExpensesPage } from './features/expenses/ExpensesPage'
import { SuppliersPage } from './features/purchases/SuppliersPage'
import { SizeGuidesPage } from './features/sizeGuides/SizeGuidesPage'
import { NewOrderPage } from './features/orders/NewOrderPage'
import { PromotionsPage } from './features/promotions/PromotionsPage'
import { AuditPage } from './features/audit/AuditPage'
import '@fontsource/inter/400.css'
import '@fontsource/inter/500.css'
import '@fontsource/inter/600.css'
import '@fontsource/poppins/500.css'
import '@fontsource/poppins/600.css'
import '@fontsource/poppins/700.css'
import './styles/tokens.css'
import './styles/global.css'
import './styles/console.css'

import { MutationCache, QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { playSound } from './lib/fx'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { createBrowserRouter, Navigate, RouterProvider } from 'react-router'
import { AdminLayout } from './app/AdminLayout'
import { HomeRedirect } from './app/HomeRedirect'
import { NAV_ITEMS } from './app/navigation'
import { SessionProvider } from './app/session'
import { CatalogPage } from './features/catalog/CatalogPage'
import { ProductEditorPage } from './features/catalog/ProductEditorPage'
import { LoginPage } from './features/auth/LoginPage'
import { PersonalizationPage } from './features/personalization/PersonalizationPage'
import { PendingPage } from './features/pending/PendingPage'
import { ReviewsAdminPage } from './features/reviews/ReviewsAdminPage'
import { TestDataPage } from './features/testdata/TestDataPage'
import { SettingsPage } from './features/settings/SettingsPage'
import { DeliveriesPage } from './features/deliveries/DeliveriesPage'
import { PaymentsHub } from './features/payments/PaymentsHub'
import { StockPage } from './features/catalog/StockPage'
import { CustomersPage } from './features/customers/CustomersPage'
import { DashboardPage } from './features/dashboard/DashboardPage'
import { StatsPage } from './features/stats/StatsPage'
import { LegalPage } from './features/legal/LegalPage'
import { LegalAdminPage } from './features/legal/LegalAdminPage'
import { UnsubscribePage } from './features/emails/UnsubscribePage'
import { NotificationsAdminPage } from './features/notifications/NotificationsAdminPage'
import { OrdersPage } from './features/orders/OrdersPage'
import { OrderDetailPage } from './features/orders/OrderDetailPage'
import { PricingPage } from './features/pricing/PricingPage'
import { TeamPage } from './features/users/TeamPage'
import { BannersPage } from './features/v2/BannersPage'
import { ReturnsPage } from './features/v2/ReturnsPage'
import { ShopsPage } from './features/shops/ShopsPage'
import { ReportsPage } from './features/shops/ReportsPage'
import { BadgesPage } from './features/shops/BadgesPage'
import { PayoutsPage } from './features/shops/PayoutsPage'
import { ShopFiguresPage } from './features/shops/ShopFiguresPage'
import { isConfigured } from './lib/supabase'

const queryClient = new QueryClient({
  defaultOptions: { queries: { retry: 2, refetchOnWindowFocus: false } },
  // Lot R3 : une action refusée joue le son d'erreur (le message reste affiché par la page).
  mutationCache: new MutationCache({ onError: () => playSound('err') }),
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
    {
      path: '/',
      element: <AdminLayout />,
      children: [
        { path: 'utilisateurs', element: <TeamPage /> },
        { path: 'vendeurs', element: <ShopsPage /> },
        { path: 'signalements', element: <ReportsPage /> },
        { path: 'badges', element: <BadgesPage /> },
        { path: 'versements', element: <PayoutsPage /> },
        { path: 'chiffres-boutiques', element: <ShopFiguresPage /> },
        { path: 'catalogue', element: <CatalogPage /> },
        { path: 'catalogue/produits/:id', element: <ProductEditorPage /> },
        { path: 'personnalisation', element: <PersonalizationPage /> },
        { path: 'commandes', element: <OrdersPage /> },
        { path: 'commandes/nouvelle', element: <NewOrderPage /> },
        { path: 'commandes/:id', element: <OrderDetailPage /> },
        { path: 'tarification', element: <PricingPage /> },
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
        // Ancienne adresse (lot 10.8) : les captures sont l'onglet par défaut de Paiements.
        { path: 'captures', element: <Navigate to="/paiements" replace /> },
        { path: 'retours', element: <ReturnsPage /> },
        { path: 'accueil-boutique', element: <BannersPage /> },
        { index: true, element: <HomeRedirect /> },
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

createRoot(root).render(
  <StrictMode>
    {isConfigured ? (
      <QueryClientProvider client={queryClient}>
        <SessionProvider>
          <RouterProvider router={router} />
        </SessionProvider>
      </QueryClientProvider>
    ) : (
      <p className="mm-center">
        Configuration manquante : renseigner VITE_SUPABASE_URL et VITE_SUPABASE_PUBLISHABLE_KEY.
      </p>
    )}
  </StrictMode>,
)
