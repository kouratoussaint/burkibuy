import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../loyalty/presentation/my_points_page.dart';
import '../../auth/presentation/guest_widgets.dart';

import '../../cart/presentation/cart_page.dart';
import '../../../core/features.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../catalog/domain/shop_models.dart';
import '../../catalog/presentation/shop/home_tab.dart';
import '../../catalog/presentation/shop/product_page.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_tab.dart';
import '../../orders/presentation/my_orders_section.dart';
import '../../personalization/presentation/creations_providers.dart';
import '../../personalization/presentation/my_creations_page.dart';
import '../../profile/presentation/credits_page.dart';
import '../../profile/presentation/delete_account_page.dart';
import '../../legal/legal_page.dart';
import '../../legal/terms_update_page.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../core/push/push_service.dart';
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

class _HomeShellPageState extends ConsumerState<HomeShellPage> {
  int _tab = 0;
  DateTime? _lastBack;
  bool _reminderShown = false;
  bool _termsShown = false;

  @override
  void initState() {
    super.initState();
    final asked = ref.read(homeTabRequestProvider);
    if (asked != null) {
      _tab = asked;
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
              : filter.copyWith(query: r.query, categoryId: () => null),
        );
    setState(() => _tab = 1);
  }

  void _onBack() {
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
      setState(() => _tab = tab);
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
        onOpenShop: (categoryId) {
          ref.read(shopFilterProvider.notifier).set(ShopFilter(categoryId: categoryId));
          setState(() => _tab = 1);
        },
        onOpenShopFilter: (filter) {
          ref.read(shopFilterProvider.notifier).set(filter);
          setState(() => _tab = 1);
        },
        onSearch: _openSearch,
        onCreate: () {
          setState(() => _tab = 1);
          if (customize) MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      1 => ShopTab(onSearch: _openSearch),
      2 => CreateTab(
        onCreateFree: () {
          setState(() => _tab = 1);
          MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      3 => CartView(title: 'Panier', onBrowse: () => setState(() => _tab = 1)),
      4 => const _OrdersTab(),
      _ => const _ProfileTab(),
    };

    final cartCount = ref.watch(cartProvider).value?.items.length ?? 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: MmMotion.transition,
            child: KeyedSubtree(key: ValueKey(_tab), child: body),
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
          onSelected: (i) => setState(() => _tab = visible[i]),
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

/// Onglet Profil (règle UI-01 : sections sur tuiles blanches).
/// L'accès « Administration » n'apparaît que si le serveur renvoie au moins une
/// permission (décision D3) ; les droits restent vérifiés en base.
class _ProfileTab extends ConsumerWidget {
  const _ProfileTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final email = ref.watch(supabaseClientProvider).auth.currentUser?.email ?? '';
    final permissions = ref.watch(myPermissionsProvider);
    final isStaff = permissions.value?.isNotEmpty ?? false;
    final profile = ref.watch(profileProvider).value;
    final fullName = [profile?.lastName, profile?.firstName].whereType<String>().join(' ').trim();
    if (ref.watch(isGuestProvider)) return const _GuestProfileTab();

    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        Text('Mon compte', style: text.headlineMedium),
        const SizedBox(height: MmSpace.s4),
        MmTile(
          children: [
            Row(
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: MmColors.iconTint,
                  child: Icon(Icons.person, color: MmColors.ink),
                ),
                const SizedBox(width: MmSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fullName.isEmpty ? 'Mon profil' : fullName,
                        style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                      Text(email, style: text.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            if (profile != null && !profile.isComplete)
              const MmBanner(
                kind: MmBannerKind.warning,
                message: 'Profil incomplet : il sera demandé avant votre première commande.',
              ),
          ],
        ),
        const SizedBox(height: MmSpace.s4),
        MmTile(
          padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
          children: [
            _MenuRow(
              icon: Icons.badge_outlined,
              label: 'Mes informations',
              onTap: () => context.push(Routes.completeProfile),
            ),
            _MenuRow(
              icon: Icons.location_on_outlined,
              label: 'Mes adresses',
              onTap: () => context.push(Routes.addresses),
            ),
            if (personalizationEnabled(ref))
              _MenuRow(
                icon: Icons.brush_outlined,
                label: 'Mes créations',
                onTap: () => context.push(MyCreationsPage.route),
              ),
            _MenuRow(icon: Icons.favorite_border, label: 'Favoris', onTap: () => context.push(FavoritesPage.route)),
            _MenuRow(icon: Icons.stars_outlined, label: 'Mes points', onTap: () => context.push(MyPointsPage.route)),
            _MenuRow(
              icon: Icons.notifications_none_rounded,
              label: 'Notifications',
              onTap: () => context.push(NotificationPreferencesPage.route),
            ),
            _MenuRow(
              icon: Icons.help_outline,
              label: 'Aide et contact',
              onTap: () => context.push(HelpCenterPage.route),
            ),
            _MenuRow(
              icon: Icons.policy_outlined,
              label: 'Conditions et confidentialité',
              onTap: () => context.push(LegalIndexPage.route),
            ),
            // Crédits des modèles 3D : seulement avec la personnalisation (D20).
            if (personalizationEnabled(ref))
              _MenuRow(icon: Icons.info_outline, label: 'Crédits', onTap: () => context.push(CreditsPage.route)),
            if (isStaff)
              _MenuRow(
                icon: Icons.admin_panel_settings_outlined,
                label: 'Administration',
                badge: 'Admin',
                onTap: () => context.push(Routes.admin),
              ),
          ],
        ),
        if (permissions.isLoading) const LinearProgressIndicator(color: MmColors.primary),
        const SizedBox(height: MmSpace.s6),
        MmButton(
          label: 'Déconnexion',
          variant: MmButtonVariant.danger,
          icon: Icons.logout,
          onPressed: () async {
            await ref.read(pushServiceProvider).beforeSignOut();
            await ref.read(authRepositoryProvider).signOut();
            // Retour à la boutique, en visiteur.
            if (context.mounted) context.go(Routes.home);
          },
        ),
        const SizedBox(height: MmSpace.s2),
        Center(
          child: TextButton(
            key: const ValueKey('delete-account'),
            style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
            onPressed: () => context.push(DeleteAccountPage.route),
            child: const Text('Supprimer mon compte'),
          ),
        ),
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
  const _MenuRow({required this.icon, required this.label, required this.onTap, this.badge});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? badge;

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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (badge != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
              decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.sm)),
              child: Text(
                badge!,
                style: const TextStyle(color: MmColors.onPrimary, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          const Icon(Icons.chevron_right, color: MmColors.inkMuted),
        ],
      ),
      onTap: onTap,
    );
  }
}
