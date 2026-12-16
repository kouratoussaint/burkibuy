import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Accueil de la console (lot 10.6) : montants du jour et compteurs « à traiter », selon le rôle.
class ConsoleOverview {
  const ConsoleOverview(this._j);

  factory ConsoleOverview.fromJson(Map<String, dynamic> j) => ConsoleOverview(j);

  final Map<String, dynamic> _j;

  /// Compteur, ou null si le rôle ne le voit pas.
  int? count(String key) => (_j[key] as num?)?.toInt();

  List<({String id, String number, String status, int totalFcfa, String customer, DateTime createdAt})> get recent => [
    for (final r in (_j['recent'] as List? ?? const []).cast<Map<String, dynamic>>())
      (
        id: r['id'] as String,
        number: r['number'] as String,
        status: r['status'] as String,
        totalFcfa: (r['total_fcfa'] as num).toInt(),
        customer: r['customer'] as String? ?? '—',
        createdAt: DateTime.parse(r['created_at'] as String),
      ),
  ];
}

class ConsoleRepository {
  ConsoleRepository(this._client);

  final SupabaseClient _client;

  Future<ConsoleOverview> overview() async {
    try {
      return ConsoleOverview.fromJson(
        Map<String, dynamic>.from(await _client.rpc<Map<String, dynamic>>('console_overview')),
      );
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<void> setRouteOrder(List<String> orderIds) async {
    try {
      await _client.rpc<dynamic>('set_route_order', params: {'p_order_ids': orderIds});
    } catch (e) {
      throw mapCatalogError(e);
    }
  }
}

final consoleRepositoryProvider = Provider<ConsoleRepository>(
  (ref) => ConsoleRepository(ref.watch(supabaseClientProvider)),
);

final consoleOverviewProvider = FutureProvider.autoDispose<ConsoleOverview>(
  (ref) => ref.watch(consoleRepositoryProvider).overview(),
);
