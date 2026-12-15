import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
import '../../personalization/presentation/creations_providers.dart';
import '../../personalization/presentation/my_creations_page.dart';
import '../../profile/presentation/credits_page.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';

/// Coquille de l'espace client : navigation Accueil, Boutique, Créer, Commandes,
/// Profil (Design System). Les onglets se remplissent aux jalons suivants.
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
    if (_reminderShown || ref.read(profileReminderDismissedProvider)) return;
    final profile = ref.read(profileProvider).value;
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
    _maybeRemindProfile();
    const pending = {3: ('Commandes', 'Les commandes et leur suivi arrivent au jalon 6.')};
    final body = switch (_tab) {
      0 => HomeTab(
        onOpenShop: (categoryId) {
          ref.read(shopFilterProvider.notifier).set(ShopFilter(categoryId: categoryId));
          setState(() => _tab = 1);
        },
        onCreate: () {
          setState(() => _tab = 1);
          MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      1 => const ShopTab(),
      2 => CreateTab(
        onCreateFree: () {
          setState(() => _tab = 1);
          MmToast.show(context, 'Choisissez l\'article à personnaliser.');
        },
      ),
      4 => const _ProfileTab(),
      _ => _Pending(title: pending[_tab]!.$1, message: pending[_tab]!.$2),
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
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          backgroundColor: MmColors.surface,
          indicatorColor: MmColors.primary.withValues(alpha: 0.15),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Accueil',
            ),
            const NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view),
              label: 'Boutique',
            ),
            NavigationDestination(
              icon: Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(color: MmColors.primary, shape: BoxShape.circle),
                child: const Icon(Icons.add, color: MmColors.onPrimary),
              ),
              label: 'Créer',
            ),
            const NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2),
              label: 'Commandes',
            ),
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profil',
            ),
          ],
        ),
      ),
    );
  }
}

class _Pending extends StatelessWidget {
  const _Pending({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(MmSpace.s6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, textAlign: TextAlign.center, style: text.headlineMedium),
          const SizedBox(height: MmSpace.s3),
          Text(
            message,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: MmColors.inkMuted),
          ),
        ],
      ),
    );
  }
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
            _MenuRow(
              icon: Icons.brush_outlined,
              label: 'Mes créations',
              onTap: () => context.push(MyCreationsPage.route),
            ),
            _MenuRow(icon: Icons.favorite_border, label: 'Favoris', onTap: () => context.push(FavoritesPage.route)),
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
