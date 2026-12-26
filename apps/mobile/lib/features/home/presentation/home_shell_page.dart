import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/presentation/guest_widgets.dart';

import '../../cart/presentation/cart_page.dart';
import '../../../core/features.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/home_tab.dart';
import '../../catalog/presentation/shop/market_pages.dart';
import '../../catalog/presentation/shop/product_page.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_tab.dart';
import '../../orders/presentation/my_orders_section.dart';
import '../../personalization/presentation/creations_providers.dart';
import '../../personalization/presentation/my_creations_page.dart';
import '../../profile/presentation/account_tab.dart';
import '../../legal/legal_page.dart';
import '../../legal/terms_update_page.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../notifications/presentation/notification_preferences_page.dart';
import '../../catalog/presentation/shop/search_page.dart';
import '../../returns/returns_widgets.dart';

/// Coquille de l'espace client (v2, D27) : Accueil, Catégories, Panier (avec le nombre d'articles),
/// Commandes, Compte ; « Créer » seulement si la personnalisation est active (D20).
/// Bouton retour : double appui pour quitter depuis l'écran principal.
class HomeShellPage extends ConsumerStatefulWidget {
  const HomeShellPage({super.key});

  @override
  ConsumerState<HomeShellPage> createState() => _HomeShellPageState();
}

/// Onglet à ouvrir depuis un autre écran (ex. « Ajouter d'autres articles » à la validation de commande).
class HomeTabRequest extends Notifier<int?> {
  @override
  int? build() => null;

  void open(int tab) => state = tab;

  void clear() => state = null;
}

final homeTabRequestProvider = NotifierProvider<HomeTabRequest, int?>(HomeTabRequest.new);

/// Onglet Boutique de l'accueil.
const homeShopTab = 1;

/// « Voir les produits » depuis un écran vide.
void openProducts(BuildContext context, WidgetRef ref) {
  ref.read(homeTabRequestProvider.notifier).open(homeShopTab);
  context.go(Routes.home);
}

class _HomeShellPageState extends ConsumerState<HomeShellPage> {
  int _tab = 0;

  /// Onglet Catégories : la liste des catégories (vrai) ou les articles filtrés (faux).
  bool _browse = true;
  DateTime? _lastBack;

  /// Onglets quittés par un raccourci du contenu (« Mes commandes » du Compte, « Voir la boutique »…) : le bouton
  /// Retour y revient, au lieu de l'Accueil. Un appui sur la barre du bas efface cet historique.
  final _history = <int>[];

  void _goTab(int tab) {
    if (tab == _tab) return;
    setState(() {
      _history.add(_tab);
      _tab = tab;
    });
  }

  /// Articles, avec un filtre éventuel ; Retour ramène aux catégories ou à l'écran d'avant.
  void _openArticles([ShopFilter? filter]) {
    if (filter != null) ref.read(shopFilterProvider.notifier).set(filter);
    _fromCategories = _tab == homeShopTab && _browse;
    setState(() => _browse = false);
    _goTab(homeShopTab);
  }

  bool _fromCategories = false;

  void _backToCategories() => setState(() {
    _browse = true;
    _fromCategories = false;
  });

  bool _reminderShown = false;
  bool _termsShown = false;

  @override
  void initState() {
    super.initState();
    final asked = ref.read(homeTabRequestProvider);
    if (asked != null) {
      _tab = asked;
      _browse = asked != homeShopTab;
      Future.microtask(() => ref.read(homeTabRequestProvider.notifier).clear());
    }
    // Reprise après fermeture forcée : les brouillons restés sur le téléphone sont renvoyés.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        ref.read(creationSyncProvider).pushPending().catchError((_) {});
      } catch (_) {
        // Stockage ou client indisponible : nouvel essai à l'ouverture de « Mes créations ».
      }
    });
  }

  /// Après connexion, propose « Compléter mon profil » une fois par lancement
  /// (« Plus tard » est permis ; le profil sera exigé avant la première commande).
  void _maybeRemindProfile() {
    // Invité : ni conditions à réaccepter ni profil à compléter (coordonnées demandées à la commande).
    if (ref.read(isGuestProvider)) return;
    // Changement de compte (invité puis vrai compte) : attendre le profil du compte connecté, jamais celui de la
    // session précédente encore en mémoire (D70).
    final state = ref.read(profileProvider);
    if (state.isLoading) return;
    final profile = state.value;
    if (profile?.id != null && profile!.id != ref.read(currentUserIdProvider)) return;
    // Nouvelle version des conditions : acceptation exigée avant tout (lot 9.3).
    final terms = ref.read(currentTermsVersionProvider).value;
    if (!_termsShown && profile != null && terms != null && profile.termsVersion != terms) {
      _termsShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.push('${TermsUpdatePage.route}?version=$terms');
      });
      return;
    }
    if (_reminderShown || ref.read(profileReminderDismissedProvider)) return;
    if (profile == null || profile.isComplete) return;
    _reminderShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.push(Routes.completeProfile);
    });
  }

  /// Recherche plein écran : le terme ou la catégorie choisis s'affichent dans l'onglet Catégories.
  Future<void> _openSearch() async {
    final filter = ref.read(shopFilterProvider);
    final r = await Navigator.of(context).push<SearchResult>(
      MaterialPageRoute(
        builder: (_) =>
            SearchPage(initial: filter.query, onOpenProduct: (p) => context.push(ProductPage.routeFor(p.id))),
      ),
    );
    if (r == null || !mounted) return;
    ref
        .read(shopFilterProvider.notifier)
        .set(
          r.categoryId != null
              ? ShopFilter(categoryId: r.categoryId, sort: filter.sort)
              : ShopFilter(query: r.query, sort: filter.sort),
        );
    _openArticles();
  }

  void _onBack() {
    if (_tab == homeShopTab && !_browse && _fromCategories) return _backToCategories();
    if (_history.isNotEmpty) {
      setState(() => _tab = _history.removeLast());
      return;
    }
    if (_tab != 0) {
      setState(() => _tab = 0);
      return;
    }
    final now = DateTime.now();
    if (_lastBack != null && now.difference(_lastBack!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    MmToast.show(context, 'Appuyez encore pour quitter', duration: const Duration(seconds: 2));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homeTabRequestProvider, (_, tab) {
      if (tab == null) return;
      tab == homeShopTab ? _openArticles() : _goTab(tab);
      ref.read(homeTabRequestProvider.notifier).clear();
    });
    ref.listen(profileProvider, (_, _) => _maybeRemindProfile());
    ref.listen(currentTermsVersionProvider, (_, _) => _maybeRemindProfile());
    _maybeRemindProfile();
    // Personnalisation en pause (D20) : onglet « Créer » masqué ; les autres gardent leur rôle.
    final customize = personalizationEnabled(ref);
    final visible = [0, 1, if (customize) 2, 3, 4, 5];
    if (!visible.contains(_tab)) _tab = 0;
    final body = switch (_tab) {
      0 => HomeTab(
        onOpenShop: (categoryId) => _openArticles(ShopFilter(categoryId: categoryId)),
        onOpenShopFilter: _openArticles,
        onSearch: _openSearch,
        onOpenCategories: () {
          _backToCategories();
          _goTab(homeShopTab);
        },
        onOpenOrders: () => _goTab(homeOrdersTab),
        onCreate: () {
          _openArticles();
          if (customize) MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      1 when _browse => CategoriesView(onOpen: _openArticles, onSearch: _openSearch),
      1 => ShopTab(onSearch: _openSearch, onCategories: _backToCategories),
      2 => CreateTab(
        onCreateFree: () {
          _openArticles();
          MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      3 => CartView(title: 'Panier', onBrowse: () => _openArticles(const ShopFilter())),
      4 => const _OrdersTab(),
      _ => _ProfileTab(onOpenOrders: () => _goTab(homeOrdersTab)),
    };

    final green = _tab == 0 || (_tab == homeShopTab && _browse);
    final cartCount = ref.watch(cartProvider).value?.items.length ?? 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        // Accueil et Catégories : le bandeau vert monte jusque sous l'heure du téléphone.
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: green ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: SafeArea(
            top: !green,
            child: AnimatedSwitcher(
              duration: MmMotion.transition,
              child: KeyedSubtree(key: ValueKey((_tab, _tab == homeShopTab && _browse)), child: body),
            ),
          ),
        ),
        bottomNavigationBar: MmBottomNav(
          items: [
            for (final t in visible)
              (
                icon: _destinations[t].icon,
                selected: _destinations[t].selected,
                label: _destinations[t].label,
                badge: t == 3 ? cartCount : 0,
              ),
          ],
          selectedIndex: visible.indexOf(_tab),
          onSelected: (i) => setState(() {
            _history.clear();
            _tab = visible[i];
            _browse = true;
            _fromCategories = false;
          }),
        ),
      ),
    );
  }
}

typedef _Destination = ({IconData icon, IconData selected, String label});

// Barre validée (V2, D27) : Accueil · Catégories · Panier · Commandes · Compte (« Créer » si la personnalisation
// est active).
const _destinations = <_Destination>[
  (icon: Icons.home_outlined, selected: Icons.home, label: 'Accueil'),
  (icon: Icons.grid_view_outlined, selected: Icons.grid_view_rounded, label: 'Catégories'),
  (icon: Icons.add_circle_outline, selected: Icons.add_circle, label: 'Créer'),
  (icon: Icons.shopping_cart_outlined, selected: Icons.shopping_cart, label: 'Panier'),
  (icon: Icons.inventory_2_outlined, selected: Icons.inventory_2, label: 'Commandes'),
  (icon: Icons.person_outline, selected: Icons.person, label: 'Compte'),
];

/// Onglet Commandes : suivi des commandes passées.
class _OrdersTab extends StatelessWidget {
  const _OrdersTab();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: MmColors.surfaceMuted,
    child: ListView(padding: const EdgeInsets.all(MmSizes.pageGutter), children: const [MyOrdersSection()]),
  );
}

/// Onglet Compte : « Mon compte » variante A (D109) ; invité : écran dédié.
class _ProfileTab extends ConsumerWidget {
  const _ProfileTab({required this.onOpenOrders});

  final VoidCallback onOpenOrders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isGuestProvider)) return const _GuestProfileTab();
    return Stack(
      children: [
        AccountTab(onOpenOrders: onOpenOrders),
        if (ref.watch(myPermissionsProvider).isLoading)
          const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(color: MmColors.primary)),
      ],
    );
  }
}

/// Onglet Compte d'un invité (maquette V4-Compte-invite).
class _GuestProfileTab extends ConsumerWidget {
  const _GuestProfileTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListView(
    padding: const EdgeInsets.all(MmSizes.pageGutter),
    children: [
      const GuestAccountHeader(),
      const SizedBox(height: MmSpace.s4),
      MmTile(
        padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
        children: [
          _MenuRow(icon: Icons.search, label: 'Retrouver ma commande', onTap: () => context.push(Routes.findOrder)),
          // Notifications : seulement une fois la session invitée ouverte (premier panier).
          if (ref.watch(currentUserIdProvider) != null)
            _MenuRow(
              icon: Icons.notifications_none_rounded,
              label: 'Notifications',
              onTap: () => context.push(NotificationPreferencesPage.route),
            ),
          _MenuRow(icon: Icons.help_outline, label: 'Aide et contact', onTap: () => context.push(HelpCenterPage.route)),
          _MenuRow(
            icon: Icons.policy_outlined,
            label: 'Conditions et confidentialité',
            onTap: () => context.push(LegalIndexPage.route),
          ),
        ],
      ),
      const SizedBox(height: MmSpace.s4),
      const GuestLockedFeatures(),
    ],
  );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: MmSizes.tilePadding),
      leading: Container(
        width: MmSizes.tileIcon,
        height: MmSizes.tileIcon,
        decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(8)),
        child: Icon(icon, size: 18, color: MmColors.ink),
      ),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
      trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
      onTap: onTap,
    );
  }
}
