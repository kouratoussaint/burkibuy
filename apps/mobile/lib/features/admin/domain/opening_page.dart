import 'package:shared_preferences/shared_preferences.dart';

import '../data/rules_repository.dart';

/// Page d'ouverture choisie par un membre de l'équipe (lot 5), gardée aussi sur le téléphone : l'application s'ouvre
/// dessus sans attendre le réseau. Rangée par compte : un autre compte du même téléphone garde la sienne.
abstract final class OpeningMemory {
  static String _key(String userId) => 'team.opening.$userId';

  static Future<void> save(String? userId, OpeningPage page) async {
    if (userId == null) return;
    try {
      await (await SharedPreferences.getInstance()).setString(_key(userId), page.name);
    } catch (_) {}
  }

  /// Écrans à empiler sur l'accueil des clients ; vide : on reste à l'accueil.
  static List<String> routesFor(SharedPreferences prefs, String? userId) {
    if (userId == null) return const [];
    final page = OpeningPage.values.where((p) => p.name == prefs.getString(_key(userId))).firstOrNull;
    return switch (page) {
      null || OpeningPage.client => const [],
      OpeningPage.team => const ['/admin'],
      OpeningPage.orders => const ['/admin', '/admin/commandes'],
      OpeningPage.deliveries => const ['/admin', '/admin/livraisons'],
      OpeningPage.proofs => const ['/admin', '/admin/captures'],
    };
  }
}
