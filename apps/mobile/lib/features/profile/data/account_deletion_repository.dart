import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

typedef DeletionPreview = ({bool isStaff, int openOrders, int keptOrders, int reviews});

/// Suppression de compte (lot 9.2, exigence Google Play) : RPC account_deletion_preview et delete_my_account.
/// Choix « Anonymiser » du 15/12/2026 : les commandes terminées et leurs paiements restent, sans données
/// personnelles ; les commandes en cours sont menées à leur terme puis anonymisées (« on garde ») ; les fichiers
/// sont effacés par une tâche serveur.
class AccountDeletionRepository {
  AccountDeletionRepository(this._client);

  final SupabaseClient _client;

  static const confirmationWord = 'SUPPRIMER';

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (e.code == '22023') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<DeletionPreview> preview() => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>('account_deletion_preview');
    return (
      isStaff: j['is_staff'] as bool? ?? false,
      openOrders: (j['open_orders'] as num? ?? 0).toInt(),
      keptOrders: (j['kept_orders'] as num? ?? 0).toInt(),
      reviews: (j['reviews'] as num? ?? 0).toInt(),
    );
  });

  /// Supprime le compte connecté, puis ferme la session sur l'appareil.
  Future<void> deleteMyAccount(String confirmation) async {
    await _guard(() => _client.rpc<dynamic>('delete_my_account', params: {'p_confirmation': confirmation.trim()}));
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Le compte n'existe plus : seule la session locale compte, elle est effacée quoi qu'il arrive.
    }
  }
}
