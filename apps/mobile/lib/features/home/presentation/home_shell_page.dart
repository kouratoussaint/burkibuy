import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/rules/app_guide.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/home_tab.dart';
import '../../catalog/presentation/shop/market_pages.dart';
import '../../catalog/presentation/shop/product_page.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_tab.dart';
import '../../orders/presentation/my_orders_section.dart' show MyOrdersPage;
import '../../profile/presentation/account_tab.dart';
import '../../legal/terms_update_page.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../catalog/presentation/shop/search_page.dart';
import 'home_bubbles.dart';
import '../../taste/taste.dart';
import '../../offers/offers.dart';

/// Coquille de l'espace client, design mixte validé le 27/12/2026 (maquettes KM) : Accueil · Catégories ·
/// Articles (bouton rond central) · Boutiques · Compte. Le panier est l'icône du haut de chaque écran ; les commandes
/// s'ouvrent depuis le Compte. Bouton retour : double appui pour quitter depuis l'Accueil.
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

/// Onglets de la barre du bas.
const homeCategoriesTab = 1;

/// Onglet « Tous les articles » (bouton rond central).
const homeShopTab = 2;
const homeShopsTab = 3;
const homeAccountTab = 4;

/// « Voir les produits » depuis un écran vide.
void openProducts(BuildContext context, WidgetRef ref) {
  ref.read(homeTabRequestProvider.notifier).open(homeShopTab);
  context.go(Routes.home);
}

/// « Revoir le guide » (Compte) : ses pages, ou directement les bulles si elles sont seules.
void replayGuide(BuildContext context, WidgetRef ref) {
  final guide = ref.read(appGuideProvider).value ?? const AppGuide();
  if (guide.order.on || guide.protection.on) {
    context.push('${Routes.onboarding}?revoir=1');
    return;
  }
  ref.read(homeTabRequestProvider.notifier).open(0);
  ref.read(homeBubblesProvider.notifier).start();
}

/// Ouvre « Mes commandes » (l'étape éventuelle est demandée par [orderStageRequestProvider]).
void openMyOrders(BuildContext context) => context.push(MyOrdersPage.route);

class _HomeShellPageState extends ConsumerState<HomeShellPage> {
  int _tab = 0;
  DateTime? _lastBack;

  /// Onglets quittés par un raccourci du contenu (une catégorie vers les articles, « Voir la boutique »…) : le bouton
  /// Retour y revient, au lieu de l'Accueil. Un appui sur la barre du bas efface cet historique.
  final _history = <int>[];

  /// Accueil ou Articles rouverts : l'ordre suit ce qui vient d'être regardé.
  void _freshFeed() {
    if (_tab == 0 || _tab == homeShopTab) ref.read(feedProvider.notifier).refreshIfNeeded();
  }

  void _goTab(int tab) {
    if (tab == _tab) return;
    setState(() {
      _history.add(_tab);
      _tab = tab;
    });
    _freshFeed();
  }

  /// Articles, avec un filtre éventuel ; Retour ramène à l'écran d'avant.
  void _openArticles([ShopFilter? filter]) {
    if (filter != null) ref.read(shopFilterProvider.notifier).set(filter);
    _goTab(homeShopTab);
  }

  bool _reminderShown = false;
  bool _termsShown = false;

  @override
  void initState() {
    super.initState();
    final asked = ref.read(homeTabRequestProvider);
    if (asked != null) {
      _tab = asked.clamp(0, homeAccountTab);
      Future.microtask(() => ref.read(homeTabRequestProvider.notifier).clear());
    }
    Future.microtask(_visit);
  }

  /// Visite du jour : points si l'offre est ouverte ; le serveur ne la compte qu'une fois par jour.
  Future<void> _visit() async {
    if (!mounted || ref.read(currentUserIdProvider) == null || ref.read(isGuestProvider)) return;
    try {
      final n = await ref.read(offersRepositoryProvider).visit();
      if (n > 0 && mounted) MmToast.show(context, 'Visite du jour : $n point${n > 1 ? 's' : ''} pour vous.');
    } catch (_) {}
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

  /// Recherche plein écran : le terme ou la catégorie choisis s'affichent dans « Tous les articles ».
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
    // Bulles du guide : Retour les ferme.
    if (ref.read(homeBubblesProvider) != null) return ref.read(homeBubblesProvider.notifier).stop();
    if (_history.isNotEmpty) {
      setState(() => _tab = _history.removeLast());
      _freshFeed();
      return;
    }
    if (_tab != 0) {
      setState(() => _tab = 0);
      _freshFeed();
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

  void _select(int tab) {
    // « Articles » depuis la barre : tous les articles, en gardant le tri choisi.
    if (tab == homeShopTab) {
      ref.read(shopFilterProvider.notifier).set(ShopFilter(sort: ref.read(shopFilterProvider).sort));
    }
    setState(() {
      _history.clear();
      _tab = tab;
    });
    _freshFeed();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homeTabRequestProvider, (_, tab) {
      if (tab == null) return;
      tab == homeShopTab ? _openArticles() : _goTab(tab.clamp(0, homeAccountTab));
      ref.read(homeTabRequestProvider.notifier).clear();
    });
    // Catégorie ouverte, d'où que ce soit : compte pour les goûts.
    ref.listen(shopFilterProvider.select((f) => f.categoryId), (_, id) {
      if (id != null) ref.read(feedProvider.notifier).log(categoryId: id);
    });
    ref.listen(profileProvider, (_, _) => _maybeRemindProfile());
    ref.listen(currentTermsVersionProvider, (_, _) => _maybeRemindProfile());
    _maybeRemindProfile();
    final body = switch (_tab) {
      0 => HomeTab(
        onOpenShop: (categoryId) => _openArticles(ShopFilter(categoryId: categoryId)),
        onOpenShopFilter: _openArticles,
        onSearch: _openSearch,
        onOpenCategories: () => _goTab(homeCategoriesTab),
        onOpenOrders: () => openMyOrders(context),
      ),
      homeCategoriesTab => CategoriesView(onOpen: _openArticles, onSearch: _openSearch),
      homeShopTab => ShopTab(onSearch: _openSearch, onBack: _history.isEmpty ? null : _onBack),
      homeShopsTab => const ShopsView(),
      _ => _ProfileTab(onOpenOrders: () => openMyOrders(context)),
    };

    // En-tête vert jusque sous l'heure du téléphone, sauf Articles et Boutiques (en-têtes blancs).
    final green = _tab != homeShopsTab && _tab != homeShopTab;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Stack(
        children: [
          Scaffold(
            body: AnnotatedRegion<SystemUiOverlayStyle>(
              value: green ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
              child: SafeArea(
                top: !green,
                child: AnimatedSwitcher(
                  duration: MmMotion.transition,
                  child: KeyedSubtree(key: ValueKey(_tab), child: body),
                ),
              ),
            ),
            bottomNavigationBar: GuideTarget(
              spot: GuideSpot.articles,
              child: MmCenterNav(
                items: [for (final d in _destinations) (icon: d.icon, selected: d.selected, label: d.label, badge: 0)],
                selectedIndex: _tab,
                onSelected: _select,
              ),
            ),
          ),
          if (_tab == 0) const Positioned.fill(child: HomeBubblesLayer()),
        ],
      ),
    );
  }
}

typedef _Destination = ({IconData icon, IconData selected, String label});

// Barre du design mixte (27/12/2026) : Accueil · Catégories · Articles · Boutiques · Compte.
const _destinations = <_Destination>[
  (icon: Icons.home_outlined, selected: Icons.home, label: 'Accueil'),
  (icon: Icons.category_outlined, selected: Icons.category, label: 'Catégories'),
  (icon: Icons.grid_view_rounded, selected: Icons.grid_view_rounded, label: 'Articles'),
  (icon: Icons.storefront_outlined, selected: Icons.storefront, label: 'Boutiques'),
  (icon: Icons.person_outline, selected: Icons.person, label: 'Compte'),
];

/// Onglet Compte : « Mon compte » variante A (D109) ; invité : écran dédié.
class _ProfileTab extends ConsumerWidget {
  const _ProfileTab({required this.onOpenOrders});

  final VoidCallback onOpenOrders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isGuestProvider)) return const GuestAccountTab();
    return Stack(
      children: [
        AccountTab(onOpenOrders: onOpenOrders),
        if (ref.watch(myPermissionsProvider).isLoading)
          const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(color: MmColors.primary)),
      ],
    );
  }
}
