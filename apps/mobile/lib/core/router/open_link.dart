import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/home/presentation/home_shell_page.dart' show homeAccountTab, homeTabRequestProvider;
import '../../features/daily/daily.dart';
import 'app_router.dart';

/// Lien touché pendant le démarrage de l'application (notification, application fermée) : l'écran de démarrage
/// l'ouvre lui-même une fois l'accueil posé. Ouvert tout de suite, l'accueil le remplacerait.
class PendingLink extends Notifier<String?> {
  @override
  String? build() => null;

  void keep(String link) => state = link;

  String? take() {
    final link = state;
    state = null;
    return link;
  }
}

final pendingLinkProvider = NotifierProvider<PendingLink, String?>(PendingLink.new);

/// Ouvre l'écran d'une notification, sur le téléphone comme dans la liste ; compte l'ouverture du rendez-vous du jour.
final linkOpenerProvider = Provider<Future<void> Function(GoRouter router, String link)>(
  (ref) => (router, link) async {
    final config = router.routerDelegate.currentConfiguration;
    if (config.isEmpty || config.uri.path == Routes.splash) return ref.read(pendingLinkProvider.notifier).keep(link);
    final (:route, :sendId) = splitDailyRoute(link);
    if (sendId != null) ref.read(dailyRepositoryProvider).opened(sendId).ignore();
    final uri = Uri.parse(route);
    if (uri.path != Routes.home) {
      await router.push<Object?>(route);
      return;
    }
    // L'accueil ne s'empile pas sur lui-même.
    if (uri.queryParameters['onglet'] == 'compte') ref.read(homeTabRequestProvider.notifier).open(homeAccountTab);
    router.go(Routes.home);
  },
);
