import '../../features/admin/presentation/admin_guide_page.dart';
import '../../features/admin/presentation/admin_rules_pages.dart';
import '../../features/admin/presentation/team_settings_page.dart';
import '../../features/profile/presentation/preferences_pages.dart';
import '../../features/admin/presentation/console_definitions_page.dart';
import '../widgets/not_found_page.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/catalog/presentation/shop/market_pages.dart';
import '../../features/returns/return_pages.dart';
import '../../features/returns/seller_returns_pages.dart';
import '../../features/returns/team_returns_pages.dart';
import '../../features/shops/admin/admin_badges_pages.dart';
import '../../features/shops/admin/admin_market_settings_page.dart';
import '../../features/shops/admin/admin_payouts_pages.dart';
import '../../features/shops/admin/admin_reports_pages.dart';
import '../../features/shops/admin/admin_shops_pages.dart';
import '../../features/shops/presentation/options/shop_banner_page.dart';
import '../../features/shops/presentation/options/shop_codes_page.dart';
import '../../features/shops/presentation/options/shop_help_page.dart';
import '../../features/shops/presentation/options/shop_people_pages.dart';
import '../../features/shops/presentation/options/shop_promotions_page.dart';
import '../../features/shops/presentation/options/shop_settings_pages.dart';
import '../../features/shops/presentation/options/shop_share_page.dart';
import '../../features/shops/presentation/badge_page.dart';
import '../../features/shops/presentation/my_products_page.dart';
import '../../features/shops/presentation/my_shop_page.dart';
import '../../features/shops/presentation/payout_request_page.dart';
import '../../features/shops/presentation/seller_money_page.dart';
import '../../features/shops/presentation/seller_payouts_page.dart';
import '../../features/shops/presentation/seller_order_page.dart';
import '../../features/shops/presentation/seller_orders_page.dart';
import '../../features/shops/presentation/seller_stats_page.dart';
import '../../features/shops/presentation/public_shop_page.dart';
import '../../features/shops/presentation/report_page.dart';
import '../../features/shops/presentation/shop_form_page.dart';
import '../../features/legal/legal_page.dart';
import '../feedback/feedback.dart';
import '../../design_system/components/mm_motion.dart';
import '../../features/profile/presentation/account_tab.dart';
import '../../features/legal/admin/admin_legal_pages.dart';
import '../../features/legal/terms_update_page.dart';
import '../../features/promotions/admin_promotions_page.dart';
import '../../features/profile/presentation/delete_account_page.dart';
import '../../features/stats/presentation/stats_page.dart';
import '../../features/customers/presentation/admin_customer_page.dart';
import '../../features/customers/presentation/admin_customers_page.dart';
import '../../features/orders/presentation/admin/admin_payments_page.dart';
import '../../features/orders/presentation/admin/admin_deliveries_page.dart';
import '../../features/admin/presentation/admin_settings_page.dart';
import '../../features/admin/presentation/admin_test_data_page.dart';
import '../../features/reviews/presentation/admin_reviews_page.dart';
import '../../features/expenses/presentation/expenses_page.dart';
import '../../features/purchases/presentation/suppliers_pages.dart';
import '../../features/notifications/presentation/admin_notifications_page.dart';
import '../../features/notifications/presentation/notifications_page.dart';
import '../../features/orders/presentation/admin/admin_new_order_page.dart';
import '../../features/orders/presentation/admin/admin_order_edit_page.dart';
import '../../features/orders/presentation/admin/admin_order_group_page.dart';
import '../../features/orders/presentation/admin/admin_order_page.dart';
import '../../features/orders/presentation/admin/admin_orders_page.dart';
import '../../features/orders/presentation/admin/print_pages.dart';
import '../../features/orders/data/print_docs.dart';
import '../../features/orders/presentation/order_detail_page.dart';
import '../../features/orders/presentation/order_group_page.dart';
import '../../features/orders/presentation/checkout_page.dart';
import '../../features/orders/presentation/my_orders_section.dart';
import '../../features/cart/presentation/cart_page.dart';
import '../../features/admin/presentation/admin_console_page.dart';
import '../../features/notifications/presentation/notification_preferences_page.dart';
import '../../features/admin/presentation/admin_email_templates_page.dart';
import '../../features/admin/data/admin_email_repository.dart' show EmailKind;
import '../../features/loyalty/presentation/my_points_page.dart';
import '../../features/audit/admin_audit_page.dart';
import '../../features/cash/admin_cash_page.dart';
import '../../features/catalog/presentation/admin/admin_home_banners_page.dart';
import '../../features/catalog/presentation/admin/admin_size_guides_page.dart';
import '../../features/payments/admin_mobile_money_settings_page.dart';
import '../../features/payments/admin_payment_proofs_page.dart';
import '../../features/returns/admin_faq_page.dart';
import '../../features/returns/returns_widgets.dart';
import '../../features/admin/presentation/admin_users_page.dart';
import '../../features/admin/presentation/team_invite_pages.dart';
import '../../features/auth/presentation/forgot_password_page.dart';
import '../../features/auth/presentation/onboarding_page.dart';
import '../../features/auth/presentation/reset_password_page.dart';
import '../../features/auth/presentation/sign_in_page.dart';
import '../../features/auth/presentation/sign_up_page.dart';
import '../../features/auth/presentation/splash_page.dart';
import '../../features/auth/presentation/verify_email_page.dart';
import '../../features/catalog/presentation/admin/admin_brands_page.dart';
import '../../features/catalog/presentation/admin/admin_catalog_page.dart';
import '../../features/catalog/presentation/admin/admin_product_editor_page.dart';
import '../../features/catalog/presentation/shop/product_page.dart';
import '../../features/home/presentation/home_shell_page.dart';
import '../../features/profile/data/profile_repository.dart';
import '../../features/profile/presentation/address_form_page.dart';
import '../../features/profile/presentation/addresses_page.dart';
import '../../features/profile/presentation/complete_profile_page.dart';
import '../supabase/providers.dart';
import '../../features/auth/presentation/guest_widgets.dart' show FindOrderPage;
import '../../features/auth/data/auth_repository.dart';
import '../../features/daily/admin_daily_page.dart';
import '../../features/daily/daily_offer_page.dart';
import '../../features/questions/questions_page.dart';
import '../../features/taste/taste_pages.dart';
import '../../features/offers/admin_offers_pages.dart';
import '../../features/offers/offers_pages.dart';

abstract final class Routes {
  static const splash = '/';
  static const onboarding = '/presentation';
  static const signUp = '/inscription';
  static const verifyEmail = '/verification';
  static const signIn = '/connexion';
  static const forgotPassword = '/mot-de-passe-oublie';
  static const resetPassword = '/nouveau-mot-de-passe';
  static const home = '/accueil';
  static const admin = '/admin';
  static const adminUsers = '/admin/utilisateurs';
  static const completeProfile = '/profil/completer';
  static const addresses = '/profil/adresses';
  static const addressForm = AddressFormPage.route;

  /// Écrans accessibles sans session.
  static const public = {splash, onboarding, signUp, verifyEmail, signIn, forgotPassword};

  /// Écrans fermés à un visiteur sans session.
  static const needsSession = ['/admin', '/profil', '/commande', '/notifications', '/ma-boutique', '/signaler'];

  /// Retrouver une commande passée sans compte (numéro + WhatsApp).
  static const findOrder = '/retrouver-commande';
}

/// Prévient le routeur à chaque changement de session (connexion, déconnexion,
/// lien de réinitialisation ouvert depuis l'e-mail).
class SessionListenable extends ChangeNotifier {
  SessionListenable(Stream<AuthState> changes, {AuthRepository? repo}) {
    _sub = changes.listen((state) {
      // Invité devenu compte (e-mail confirmé) : pose du mot de passe choisi, ou nouvel écran pour le choisir.
      if (repo != null && state.event != AuthChangeEvent.signedOut) {
        repo.completeGuestLink().then((done) {
          if (done == false) {
            recovering = true;
            notifyListeners();
          }
        }, onError: (_) {});
      }
      switch (state.event) {
        case AuthChangeEvent.passwordRecovery:
          recovering = true;
        case AuthChangeEvent.userUpdated || AuthChangeEvent.signedOut:
          recovering = false;
        default:
          break;
      }
      notifyListeners();
    });
  }

  late final StreamSubscription<AuthState> _sub;
  bool recovering = false;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final sessionListenableProvider = Provider<SessionListenable>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  final listenable = SessionListenable(repo.changes, repo: repo);
  ref.onDispose(listenable.dispose);
  return listenable;
});

final routerProvider = Provider<GoRouter>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  final session = ref.watch(sessionListenableProvider);

  return GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: session,
    // Lot C1 : une adresse inconnue (ancien lien de notification) ouvre un écran en français, jamais l'erreur du routeur.
    errorBuilder: (_, state) => NotFoundPage(location: state.uri.path),
    redirect: (context, state) {
      final loc = state.matchedLocation;
      final signedIn = repo.currentSession != null;
      if (session.recovering) return loc == Routes.resetPassword ? null : Routes.resetPassword;
      if (loc == Routes.splash) return null; // le splash décide seul après vérification
      // Textes juridiques : lisibles avec ou sans compte (inscription, Google Play).
      if (loc.startsWith(LegalIndexPage.route)) return null;
      // Visiteur sans session : boutique ouverte ; console, profil et validation de commande demandent une
      // session (la session invitée naît au premier panier).
      if (!signedIn && Routes.needsSession.any((p) => loc == p || loc.startsWith('$p/'))) return Routes.home;
      // Un invité peut ouvrir la connexion et l'inscription ; un compte connecté non.
      if (signedIn && !repo.isGuest && Routes.public.contains(loc) && loc != Routes.onboarding) return Routes.home;
      return null;
    },
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(
        path: Routes.onboarding,
        builder: (_, state) => OnboardingPage(replay: state.uri.queryParameters.containsKey('revoir')),
      ),
      GoRoute(
        path: Routes.signUp,
        builder: (_, state) => SignUpPage(initialEmail: state.uri.queryParameters['email']),
      ),
      GoRoute(
        path: Routes.verifyEmail,
        builder: (_, state) => VerifyEmailPage(email: state.uri.queryParameters['email'] ?? ''),
      ),
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInPage()),
      GoRoute(path: Routes.forgotPassword, builder: (_, _) => const ForgotPasswordPage()),
      GoRoute(path: Routes.resetPassword, builder: (_, _) => const ResetPasswordPage()),
      GoRoute(path: Routes.home, builder: (_, _) => const HomeShellPage()),
      GoRoute(
        path: '/decouvrir/:vue',
        builder: (_, state) => DiscoverPage(view: state.pathParameters['vue']!),
      ),
      GoRoute(path: Routes.completeProfile, builder: (_, _) => const CompleteProfilePage()),
      GoRoute(path: Routes.findOrder, builder: (_, _) => const FindOrderPage()),
      GoRoute(path: Routes.addresses, builder: (_, _) => const AddressesPage()),
      GoRoute(path: LegalIndexPage.route, builder: (_, _) => const LegalIndexPage()),
      GoRoute(
        path: LegalPage.route,
        builder: (_, state) => LegalPage(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: TermsUpdatePage.route,
        builder: (_, state) =>
            TermsUpdatePage(version: state.uri.queryParameters['version'] ?? '', signInRoute: Routes.signIn),
      ),
      GoRoute(
        path: DeleteAccountPage.route,
        builder: (_, _) => const DeleteAccountPage(afterDeletion: Routes.signIn),
      ),
      GoRoute(
        path: Routes.addressForm,
        builder: (_, state) => AddressFormPage(address: state.extra as Address?),
      ),
      // Module admin : accès filtré dans l'interface, droits vérifiés en base (RLS / RPC).
      GoRoute(path: Routes.admin, builder: (_, _) => const AdminConsolePage()),
      GoRoute(path: ConsoleDefinitionsPage.route, builder: (_, _) => const ConsoleDefinitionsPage()),
      GoRoute(path: AdminShopsPage.route, builder: (_, _) => const AdminShopsPage()),
      GoRoute(
        path: AdminShopPage.route,
        builder: (_, state) => AdminShopPage(shopId: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminReportsPage.route, builder: (_, _) => const AdminReportsPage()),
      GoRoute(
        path: AdminReportPage.route,
        builder: (_, state) => AdminReportPage(reportId: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminBadgesPage.route, builder: (_, _) => const AdminBadgesPage()),
      GoRoute(
        path: AdminBadgePage.route,
        builder: (_, state) => AdminBadgePage(requestId: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminPayoutsPage.route, builder: (_, _) => const AdminPayoutsPage()),
      GoRoute(
        path: AdminPayoutPage.route,
        builder: (_, state) => AdminPayoutPage(payoutId: state.pathParameters['id']!),
      ),
      // Lot C2 : argent et livraison des vendeurs réunis dans la page Market place.
      GoRoute(path: '/admin/argent-vendeurs', redirect: (_, _) => AdminMarketSettingsPage.route),
      GoRoute(path: '/admin/livraison-vendeurs', redirect: (_, _) => AdminMarketSettingsPage.route),
      GoRoute(path: AdminMarketSettingsPage.route, builder: (_, _) => const AdminMarketSettingsPage()),
      GoRoute(path: Routes.adminUsers, builder: (_, _) => const AdminUsersPage()),
      GoRoute(
        path: TeamInvitePage.route,
        builder: (_, state) => TeamInvitePage(email: state.extra is String ? state.extra! as String : null),
      ),
      GoRoute(
        path: TeamInvitationPage.route,
        builder: (_, state) => TeamInvitationPage(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: TeamNotifyPage.route,
        builder: (_, state) => TeamNotifyPage(id: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminBrandsPage.route, builder: (_, _) => const AdminBrandsPage()),
      GoRoute(
        path: AdminCatalogPage.route,
        builder: (_, state) => AdminCatalogPage(openStock: state.uri.queryParameters['section'] == 'stock'),
      ),
      GoRoute(
        path: ProductPage.route,
        // Transition « Agrandissement » depuis la carte touchée (D109).
        pageBuilder: (context, state) => MmExpandPage<void>(
          key: state.pageKey,
          name: state.name,
          from: MmOpenFrom.take(),
          animate: ProviderScope.containerOf(context, listen: false).read(feedbackPrefsProvider).animations,
          child: ProductPage(productId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(path: ShopFormPage.route, builder: (_, _) => const ShopFormPage()),
      GoRoute(path: MyShopPage.route, builder: (_, _) => const MyShopPage()),
      GoRoute(path: SellerStatsPage.route, builder: (_, _) => const SellerStatsPage()),
      GoRoute(path: SellerMoneyPage.route, builder: (_, _) => const SellerMoneyPage()),
      GoRoute(path: PayoutRequestPage.route, builder: (_, _) => const PayoutRequestPage()),
      GoRoute(path: SellerPayoutsPage.route, builder: (_, _) => const SellerPayoutsPage()),
      // Anciennes adresses (avis envoyés avant le 29/12/2026, mot « versement ») : vers les retraits.
      GoRoute(path: '/ma-boutique/versements', redirect: (_, _) => SellerPayoutsPage.route),
      GoRoute(path: '/ma-boutique/versement', redirect: (_, _) => PayoutRequestPage.route),
      GoRoute(path: '/admin/versements', redirect: (_, _) => AdminPayoutsPage.route),
      GoRoute(path: '/admin/versements/:id', redirect: (_, s) => AdminPayoutPage.routeFor(s.pathParameters['id']!)),
      GoRoute(path: ShopSettingsPage.route, builder: (_, _) => const ShopSettingsPage()),
      GoRoute(path: ShopIdentityPage.route, builder: (_, _) => const ShopIdentityPage()),
      GoRoute(path: ShopHoursPage.route, builder: (_, _) => const ShopHoursPage()),
      GoRoute(path: ShopOrdersSettingsPage.route, builder: (_, _) => const ShopOrdersSettingsPage()),
      GoRoute(path: ShopNoticesPage.route, builder: (_, _) => const ShopNoticesPage()),
      GoRoute(path: ShopAccountPage.route, builder: (_, _) => const ShopAccountPage()),
      GoRoute(path: ShopBannerPage.route, builder: (_, _) => const ShopBannerPage()),
      GoRoute(path: ShopPromotionsPage.route, builder: (_, _) => const ShopPromotionsPage()),
      GoRoute(path: ShopCodesPage.route, builder: (_, _) => const ShopCodesPage()),
      GoRoute(path: ShopQuestionsPage.route, builder: (_, _) => const ShopQuestionsPage()),
      GoRoute(path: OffersPage.route, builder: (_, _) => const OffersPage()),
      GoRoute(path: SeasonPage.route, builder: (_, _) => const SeasonPage()),
      GoRoute(path: AdminTastePage.route, builder: (_, _) => const AdminTastePage()),
      GoRoute(path: AdminOffersPage.route, builder: (_, _) => const AdminOffersPage()),
      GoRoute(path: AdminOffersResultsPage.route, builder: (_, _) => const AdminOffersResultsPage()),
      GoRoute(path: AdminSeasonsPage.route, builder: (_, _) => const AdminSeasonsPage()),
      GoRoute(
        path: DailyOfferPage.route,
        builder: (_, state) => DailyOfferPage(article: state.uri.queryParameters['article']),
      ),
      GoRoute(
        path: ProductQuestionsPage.route,
        builder: (_, state) => ProductQuestionsPage(productId: state.pathParameters['id']!),
      ),
      GoRoute(path: ShopReviewsPage.route, builder: (_, _) => const ShopReviewsPage()),
      GoRoute(path: ShopCustomersPage.route, builder: (_, _) => const ShopCustomersPage()),
      GoRoute(path: ShopSharePage.route, builder: (_, _) => const ShopSharePage()),
      GoRoute(path: ShopHelpPage.route, builder: (_, _) => const ShopHelpPage()),
      GoRoute(path: BadgePage.route, builder: (_, _) => const BadgePage()),
      GoRoute(
        path: SellerOrdersPage.route,
        builder: (_, state) => SellerOrdersPage(initial: state.uri.queryParameters['etape']),
      ),
      GoRoute(
        path: SellerOrderPage.route,
        builder: (_, state) => SellerOrderPage(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: MyProductsPage.route,
        builder: (_, state) => MyProductsPage(filter: state.uri.queryParameters['filtre'] ?? 'all'),
      ),
      GoRoute(
        path: AdminProductEditorPage.sellerRoute,
        builder: (_, state) => AdminProductEditorPage(
          productId: state.pathParameters['id'] == 'nouveau' ? null : state.pathParameters['id'],
          seller: true,
        ),
      ),
      GoRoute(path: ShopsPage.route, builder: (_, _) => const ShopsPage()),
      GoRoute(path: BrandsPage.route, builder: (_, _) => const BrandsPage()),
      GoRoute(
        path: PublicShopPage.route,
        builder: (_, state) => PublicShopPage(shopId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: ReportPage.route,
        builder: (_, state) =>
            ReportPage(shopId: state.pathParameters['id']!, productId: state.uri.queryParameters['article']),
      ),
      GoRoute(path: FavoritesPage.route, builder: (_, _) => const FavoritesPage()),
      GoRoute(path: CartPage.route, builder: (_, _) => const CartPage()),
      GoRoute(path: CheckoutPage.route, builder: (_, _) => const CheckoutPage()),
      GoRoute(path: NotificationsPage.route, builder: (_, _) => const NotificationsPage()),
      GoRoute(
        path: AdminOrdersPage.route,
        builder: (_, state) => AdminOrdersPage(initialStatus: state.uri.queryParameters['statut']),
      ),
      GoRoute(
        path: AdminPrintPage.route,
        builder: (_, state) {
          final e = state.extra as ({List<String>? ids, PrintKind kind})?;
          return AdminPrintPage(ids: e?.ids, kind: e?.kind ?? PrintKind.slips);
        },
      ),
      GoRoute(path: MyOrdersPage.route, builder: (_, _) => const MyOrdersPage()),
      GoRoute(path: FeedbackSettingsPage.route, builder: (_, _) => const FeedbackSettingsPage()),
      GoRoute(path: MyPreferencesPage.route, builder: (_, _) => const MyPreferencesPage()),
      GoRoute(path: TextSizePage.route, builder: (_, _) => const TextSizePage()),
      GoRoute(path: TeamSettingsPage.route, builder: (_, _) => const TeamSettingsPage()),
      GoRoute(path: AdminDeliveryRulesPage.route, builder: (_, _) => const AdminDeliveryRulesPage()),
      GoRoute(path: AdminNoticePage.route, builder: (_, _) => const AdminNoticePage()),
      GoRoute(path: AdminDailyPage.route, builder: (_, _) => const AdminDailyPage()),
      GoRoute(path: AdminDailyResultsPage.route, builder: (_, _) => const AdminDailyResultsPage()),
      GoRoute(path: AdminGuidePage.route, builder: (_, _) => const AdminGuidePage()),
      GoRoute(path: AdminCommissionPage.route, builder: (_, _) => const AdminCommissionPage()),
      GoRoute(path: AdminTeamAlertsPage.route, builder: (_, _) => const AdminTeamAlertsPage()),
      GoRoute(path: MyReturnsPage.route, builder: (_, _) => const MyReturnsPage()),
      GoRoute(
        path: ReturnPage.route,
        builder: (_, state) => ReturnPage(id: state.pathParameters['id']!),
      ),
      GoRoute(path: SellerReturnsPage.route, builder: (_, _) => const SellerReturnsPage()),
      GoRoute(
        path: SellerReturnPage.route,
        builder: (_, state) => SellerReturnPage(id: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminLegalPage.route, builder: (_, _) => const AdminLegalPage()),
      GoRoute(
        path: AdminLegalEditPage.route,
        builder: (_, state) => AdminLegalEditPage(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AdminReviewsPage.route,
        builder: (_, state) => AdminReviewsPage(questions: state.uri.queryParameters['vue'] == 'questions'),
      ),
      GoRoute(path: AdminExpensesPage.route, builder: (_, _) => const AdminExpensesPage()),
      GoRoute(path: AdminSuppliersPage.route, builder: (_, _) => const AdminSuppliersPage()),
      GoRoute(
        path: AdminSupplierPage.route,
        builder: (_, state) => AdminSupplierPage(supplierId: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminTestDataPage.route, builder: (_, _) => const AdminTestDataPage()),
      GoRoute(path: AdminSettingsPage.route, builder: (_, _) => const AdminSettingsPage()),
      GoRoute(path: AdminDeliveriesPage.route, builder: (_, _) => const AdminDeliveriesPage()),
      GoRoute(path: AdminCustomersPage.route, builder: (_, _) => const AdminCustomersPage()),
      GoRoute(
        path: AdminCustomerPage.route,
        builder: (_, state) => AdminCustomerPage(customerId: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminPaymentsPage.route, builder: (_, _) => const AdminPaymentsPage()),
      GoRoute(path: AdminCashPage.route, builder: (_, _) => const AdminCashPage()),
      GoRoute(path: AdminAuditPage.route, builder: (_, _) => const AdminAuditPage()),
      GoRoute(path: MyPointsPage.route, builder: (_, _) => const MyPointsPage()),
      GoRoute(path: AdminEmailTemplatesPage.route, builder: (_, _) => const AdminEmailTemplatesPage()),
      GoRoute(
        path: AdminEmailTemplatePage.route,
        builder: (_, state) => AdminEmailTemplatePage(event: state.pathParameters['event']!),
      ),
      GoRoute(
        path: AdminEmailTemplatesPage.clientRoute,
        builder: (_, _) => const AdminEmailTemplatesPage(kind: EmailKind.client),
      ),
      GoRoute(
        path: AdminEmailTemplatePage.clientRoute,
        builder: (_, state) => AdminEmailTemplatePage(event: state.pathParameters['event']!, kind: EmailKind.client),
      ),
      GoRoute(path: AdminStatsPage.route, builder: (_, _) => const AdminStatsPage()),
      GoRoute(path: AdminNewOrderPage.route, builder: (_, _) => const AdminNewOrderPage()),
      GoRoute(
        path: AdminOrderEditPage.route,
        builder: (_, state) => AdminOrderEditPage(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AdminOrderGroupPage.route,
        builder: (_, state) => AdminOrderGroupPage(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AdminOrderPage.route,
        builder: (_, state) => AdminOrderPage(orderId: state.pathParameters['id']!),
      ),
      GoRoute(path: AdminNotificationsPage.route, builder: (_, _) => const AdminNotificationsPage()),
      GoRoute(path: AdminReturnsPage.route, builder: (_, _) => const AdminReturnsPage()),
      GoRoute(path: AdminFaqPage.route, builder: (_, _) => const AdminFaqPage()),
      GoRoute(path: HelpCenterPage.route, builder: (_, _) => const HelpCenterPage()),
      GoRoute(path: AdminPaymentProofsPage.route, builder: (_, _) => const AdminPaymentProofsPage()),
      GoRoute(path: AdminMobileMoneySettingsPage.route, builder: (_, _) => const AdminMobileMoneySettingsPage()),
      GoRoute(path: AdminSizeGuidesPage.route, builder: (_, _) => const AdminSizeGuidesPage()),
      GoRoute(path: AdminHomeBannersPage.route, builder: (_, _) => const AdminHomeBannersPage()),
      GoRoute(path: AdminPromotionsPage.route, builder: (_, _) => const AdminPromotionsPage()),
      GoRoute(path: NotificationPreferencesPage.route, builder: (_, _) => const NotificationPreferencesPage()),
      GoRoute(
        path: OrderGroupPage.route,
        builder: (_, state) => OrderGroupPage(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: OrderDetailPage.route,
        builder: (_, state) => OrderDetailPage(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AdminProductEditorPage.route,
        builder: (_, state) {
          final id = state.pathParameters['id'];
          return AdminProductEditorPage(productId: id == 'nouveau' ? null : id);
        },
      ),
    ],
  );
});
