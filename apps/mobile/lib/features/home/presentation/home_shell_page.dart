import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/tokens.g.dart';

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
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Appuyez encore pour quitter'), duration: Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    const pending = {
      0: ('Accueil', 'Les collections et les nouveautés arrivent au jalon 3.'),
      1: ('Boutique', 'Le catalogue arrive au jalon 3.'),
      2: ('Créer', 'L\'éditeur de personnalisation arrive au jalon 4.'),
      3: ('Commandes', 'Les commandes et leur suivi arrivent au jalon 6.'),
    };
    final body = _tab == 4 ? const _ProfileTab() : _Pending(title: pending[_tab]!.$1, message: pending[_tab]!.$2);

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

/// Onglet Profil : accès « Administration » affiché seulement si le serveur
/// renvoie au moins une permission (décision D3). Déconnexion.
class _ProfileTab extends ConsumerWidget {
  const _ProfileTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final email = ref.watch(supabaseClientProvider).auth.currentUser?.email ?? '';
    final permissions = ref.watch(myPermissionsProvider);
    final isStaff = permissions.value?.isNotEmpty ?? false;

    return ListView(
      padding: const EdgeInsets.all(MmSpace.s6),
      children: [
        Text('Mon compte', style: text.headlineMedium),
        const SizedBox(height: MmSpace.s2),
        Text(email, style: text.bodyMedium?.copyWith(color: MmColors.inkMuted)),
        const SizedBox(height: MmSpace.s6),
        if (isStaff)
          ListTile(
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('Administration'),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
              decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.sm)),
              child: const Text(
                'Admin',
                style: TextStyle(color: MmColors.onPrimary, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
            onTap: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => _AdminPreview(permissions: permissions.value ?? const {}),
            ),
          ),
        if (permissions.isLoading) const LinearProgressIndicator(color: MmColors.primary),
        const SizedBox(height: MmSpace.s8),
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

/// Aperçu du module admin du jalon 2 : modules auxquels le compte a droit.
class _AdminPreview extends StatelessWidget {
  const _AdminPreview({required this.permissions});
  final Set<String> permissions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final modules = permissions.map((p) => p.split('.').first).toSet().toList()..sort();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(MmSpace.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Administration', style: text.titleLarge),
            const SizedBox(height: MmSpace.s2),
            Text('Modules accessibles avec vos rôles :', style: text.bodyMedium),
            const SizedBox(height: MmSpace.s3),
            Wrap(
              spacing: MmSpace.s2,
              runSpacing: MmSpace.s2,
              children: [for (final m in modules) Chip(label: Text(m))],
            ),
          ],
        ),
      ),
    );
  }
}
