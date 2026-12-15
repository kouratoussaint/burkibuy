import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../cart/presentation/cart_page.dart';
import '../../../core/features.dart';
import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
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

/// Coquille de l'espace client (design A, D21) : Accueil, Boutique, Panier (avec le nombre d'articles),
/// Commandes, Compte ; « Créer » seulement si la personnalisation est active (D20).
/// Bouton retour : double appui pour quitter depuis l'écran principal.
class HomeShellPage extends ConsumerStatefulWidget {
  const HomeShellPage({super.key});

  @override
  ConsumerState<HomeShellPage> createState() => _HomeShellPageState();
}

class _HomeShellPageState extends ConsumerState<HomeShellPage> {
  int _tab = 0;
  DateTime? _lastBack;
  bool _reminderShown = false;
  bool _termsShown = false;

  @override
  void initState() {
    super.initState();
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
    final profile = ref.read(profileProvider).value;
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
        onSearch: () {
          ref.read(shopFilterProvider.notifier).set(const ShopFilter());
          ref.read(shopSearchFocusProvider.notifier).request();
          setState(() => _tab = 1);
        },
        onCreate: () {
          setState(() => _tab = 1);
          if (customize) MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      1 => const ShopTab(),
      2 => CreateTab(
        onCreateFree: () {
          setState(() => _tab = 1);
          MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      3 => const CartView(title: 'Panier'),
      4 => const _OrdersTab(),
      _ => const _ProfileTab(),
    };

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
        bottomNavigationBar: _ShopNavigationBar(
          destinations: [for (final t in visible) _destinations[t]],
          selectedIndex: visible.indexOf(_tab),
          cartCount: ref.watch(cartProvider).value?.items.length ?? 0,
          onSelected: (i) => setState(() => _tab = visible[i]),
        ),
      ),
    );
  }
}

typedef _Destination = ({IconData icon, IconData selected, String label});

const _destinations = <_Destination>[
  (icon: Icons.home_outlined, selected: Icons.home, label: 'Accueil'),
  (icon: Icons.grid_view_outlined, selected: Icons.grid_view_rounded, label: 'Boutique'),
  (icon: Icons.add_circle_outline, selected: Icons.add_circle, label: 'Créer'),
  (icon: Icons.shopping_cart_outlined, selected: Icons.shopping_cart, label: 'Panier'),
  (icon: Icons.inventory_2_outlined, selected: Icons.inventory_2, label: 'Commandes'),
  (icon: Icons.person_outline, selected: Icons.person, label: 'Compte'),
];

/// Barre du bas du design A : fond blanc, icône active orange, libellé actif en noir gras (contraste AA),
/// pastille orange du nombre d'articles du panier.
class _ShopNavigationBar extends StatelessWidget {
  const _ShopNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.cartCount,
    required this.onSelected,
  });

  final List<_Destination> destinations;
  final int selectedIndex;
  final int cartCount;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        backgroundColor: MmColors.surface,
        indicatorColor: Colors.transparent,
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? MmColors.ink : MmColors.inkMuted,
          ),
        ),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: MmColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onSelected,
          destinations: [
            for (final d in destinations)
              NavigationDestination(
                icon: _badge(d, Icon(d.icon, color: MmColors.inkMuted)),
                selectedIcon: _badge(d, Icon(d.selected, color: MmColors.primary)),
                label: d.label,
                tooltip: d.label == 'Panier' && cartCount > 0
                    ? 'Panier, $cartCount article${cartCount > 1 ? 's' : ''}'
                    : d.label,
              ),
          ],
        ),
      ),
    );
  }

  Widget _badge(_Destination d, Widget icon) => d.label == 'Panier' && cartCount > 0
      ? Badge(
          label: Text('$cartCount', style: const TextStyle(fontWeight: FontWeight.w700)),
          backgroundColor: MmColors.primary,
          textColor: MmColors.onPrimary,
          child: icon,
        )
      : icon;
}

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
    final fullName = [profile?.firstName, profile?.lastName].whereType<String>().join(' ').trim();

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
            await ref.read(authRepositoryProvider).signOut();
            if (context.mounted) context.go(Routes.signIn);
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
