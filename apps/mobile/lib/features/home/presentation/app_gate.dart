import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../banners/banner_design.dart' show DanfaniBand;
import '../../../core/format/date_time.dart';
import '../../../core/router/app_router.dart';
import '../../../core/rules/app_rules.dart';
import '../../../core/rules/text_size.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_logo.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider, supportWhatsappProvider;
import '../../shops/shops.dart' show myShopProvider;

/// Enveloppe de l'application (lot 5) : taille du texte, relecture des réglages et page de maintenance.
class AppGate extends ConsumerStatefulWidget {
  const AppGate({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  /// Écrans gardés pendant la maintenance : boutique du vendeur, connexion et textes juridiques.
  static bool staysOpen(String path) =>
      path == Routes.splash ||
      path.startsWith('/ma-boutique') ||
      path.startsWith('/legal') ||
      {Routes.signIn, Routes.forgotPassword, Routes.resetPassword}.contains(path);

  @override
  ConsumerState<AppGate> createState() => _AppGateState();
}

class _AppGateState extends ConsumerState<AppGate> {
  late final AppLifecycleListener _life;
  Timer? _timer;

  void _reload() => ref.invalidate(appRulesProvider);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _reload);
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _reload());
  }

  @override
  void dispose() {
    _life.dispose();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final off = ref.watch(appRulesProvider).value?.maintenance;
    // Droits encore inconnus : on attend, pour ne pas montrer la page à l'équipe.
    final perms = off?.on ?? false ? ref.watch(myPermissionsProvider) : null;
    final closed = perms != null && !perms.isLoading && (perms.value ?? const {}).isEmpty;
    return TextSizeScope(
      child: !closed
          ? widget.child
          : ListenableBuilder(
              listenable: widget.router.routerDelegate,
              builder: (_, _) => Stack(
                children: [
                  widget.child,
                  if (!AppGate.staysOpen(widget.router.routerDelegate.currentConfiguration.uri.path))
                    Positioned.fill(
                      child: MaintenancePage(rules: off!, onRetry: _reload, open: widget.router.push),
                    ),
                ],
              ),
            ),
    );
  }
}

/// Page de maintenance des clients (maquette L5-11).
class MaintenancePage extends ConsumerWidget {
  const MaintenancePage({super.key, required this.rules, required this.onRetry, required this.open});

  final Maintenance rules;
  final VoidCallback onRetry;
  final void Function(String route) open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(appRulesProvider).isLoading;
    final whatsapp = ref.watch(supportWhatsappProvider).value;
    final shop = ref.watch(myShopProvider).value;
    final guest = ref.watch(isGuestProvider);
    const white = TextStyle(color: MmColors.onPrimary, fontSize: 15.5, height: 1.4);
    return Scaffold(
      key: const ValueKey('maintenance'),
      backgroundColor: const Color(0xFF14361A),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    spacing: 16,
                    children: [
                      const MmLogo(height: 56, onDark: true),
                      const CircleAvatar(
                        radius: 48,
                        backgroundColor: MmColors.primary,
                        child: Icon(Icons.build_outlined, size: 38, color: MmColors.highlight),
                      ),
                      const Text(
                        'BurkiBuy s’améliore',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: MmFonts.heading,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: MmColors.onPrimary,
                        ),
                      ),
                      Text(rules.shown, textAlign: TextAlign.center, style: white),
                      if (rules.until case final at?)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(10)),
                          child: Column(
                            children: [
                              const Text('Retour prévu le', style: white),
                              Text(
                                mmDateTime(at),
                                style: const TextStyle(
                                  fontFamily: MmFonts.heading,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: MmColors.highlight,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Text(
                        'Votre panier et vos commandes sont gardés.',
                        textAlign: TextAlign.center,
                        style: white,
                      ),
                      if (shop != null)
                        TextButton(
                          key: const ValueKey('maintenance-shop'),
                          onPressed: () => open('/ma-boutique'),
                          child: const Text('Ma boutique', style: TextStyle(color: MmColors.highlight)),
                        )
                      else if (guest)
                        TextButton(
                          onPressed: () => open(Routes.signIn),
                          child: const Text(
                            'Vendeur ou équipe : se connecter',
                            style: TextStyle(color: MmColors.highlight),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const CustomPaint(size: Size(double.infinity, 8), painter: DanfaniBand()),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('maintenance-retry'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: MmColors.onPrimary,
                        side: const BorderSide(color: MmColors.onPrimary),
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: loading ? null : onRetry,
                      child: Text(loading ? 'Vérification…' : 'Réessayer'),
                    ),
                  ),
                  if (whatsapp != null)
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: MmColors.brandYellow,
                          foregroundColor: MmColors.ink,
                          minimumSize: const Size.fromHeight(50),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => ref.read(externalLinkLauncherProvider)(
                          Uri.https('wa.me', '/${whatsapp.replaceAll('+', '')}'),
                        ),
                        child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Écrire à BurkiBuy')),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
