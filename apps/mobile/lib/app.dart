import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/feedback/feedback.dart';
import 'core/push/push_service.dart';
import 'core/router/app_router.dart';
import 'design_system/components/mm_toast.dart';
import 'design_system/theme.dart';
import 'features/home/presentation/app_gate.dart';

class BurkiBuyApp extends ConsumerStatefulWidget {
  const BurkiBuyApp({super.key});

  @override
  ConsumerState<BurkiBuyApp> createState() => _BurkiBuyAppState();
}

class _BurkiBuyAppState extends ConsumerState<BurkiBuyApp> {
  @override
  void initState() {
    super.initState();
    // Notifications push : jeton enregistré à la connexion ; une notification touchée ouvre son écran.
    ref.read(pushServiceProvider).start((route) {
      final router = ref.read(routerProvider);
      // L'accueil ne s'empile pas sur lui-même (annonce qui l'ouvre).
      route == Routes.home ? router.go(route) : router.push(route);
    }, onForeground: _onForegroundPush);
  }

  /// Notification reçue application ouverte : nouvelle commande → carillon, sinon son discret ; bandeau en haut.
  void _onForegroundPush(String? title, String? body, String? route) {
    final newOrder = route != null && route.startsWith('/admin/commandes/');
    ref.read(feedbackProvider).fire(newOrder ? MmSound.order : MmSound.tap, MmHaptic.medium);
    final context = ref.read(routerProvider).routerDelegate.navigatorKey.currentContext;
    final text = [title, body].whereType<String>().where((t) => t.trim().isNotEmpty).join(' · ');
    if (context != null && text.isNotEmpty) MmToast.show(context, text, duration: const Duration(seconds: 5));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'BurkiBuy',
      debugShowCheckedModeBanner: false,
      theme: MmTheme.light(),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('fr'),
      builder: (_, child) => AppGate(router: ref.read(routerProvider), child: child ?? const SizedBox.shrink()),
    );
  }
}
