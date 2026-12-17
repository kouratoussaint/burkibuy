import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Lot C4 : espèces détenues par chaque membre de l'équipe, remises à la boutique, clôture du jour.
class CashPerson {
  const CashPerson({
    required this.userId,
    required this.name,
    required this.heldFcfa,
    this.dayCashFcfa = 0,
    this.dayMobileFcfa = 0,
    this.dayHandedFcfa = 0,
  });

  factory CashPerson.fromJson(Map<String, dynamic> j) => CashPerson(
    userId: j['user_id'] as String,
    name: j['name'] as String?,
    heldFcfa: (j['held_fcfa'] as num).toInt(),
    dayCashFcfa: (j['day_cash_fcfa'] as num?)?.toInt() ?? 0,
    dayMobileFcfa: (j['day_mobile_fcfa'] as num?)?.toInt() ?? 0,
    dayHandedFcfa: (j['day_handed_fcfa'] as num?)?.toInt() ?? 0,
  );

  final String userId;
  final String? name;
  final int heldFcfa;
  final int dayCashFcfa;
  final int dayMobileFcfa;
  final int dayHandedFcfa;
}

class CashHandover {
  const CashHandover({
    required this.id,
    required this.fromName,
    required this.amountFcfa,
    required this.at,
    this.receivedByName,
    this.note,
    this.voided = false,
    this.voidReason,
  });

  factory CashHandover.fromJson(Map<String, dynamic> j) => CashHandover(
    id: j['id'] as String,
    fromName: j['from_name'] as String?,
    amountFcfa: (j['amount_fcfa'] as num).toInt(),
    at: DateTime.parse(j['created_at'] as String).toLocal(),
    receivedByName: j['received_by_name'] as String?,
    note: j['note'] as String?,
    voided: j['voided'] as bool? ?? false,
    voidReason: j['void_reason'] as String?,
  );

  final String id;
  final String? fromName;
  final int amountFcfa;
  final DateTime at;
  final String? receivedByName;
  final String? note;
  final bool voided;
  final String? voidReason;
}

typedef CashOverview = ({bool canManage, List<CashPerson> people, List<CashHandover> handovers});

class CashRepository {
  CashRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    }
  }

  Future<CashOverview> overview({DateTime? day}) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'cash_overview',
      params: {
        'p_day': day == null
            ? null
            : '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
      },
    );
    return (
      canManage: r['can_manage'] as bool? ?? false,
      people: [for (final p in (r['people'] as List).cast<Map<String, dynamic>>()) CashPerson.fromJson(p)],
      handovers: [for (final h in (r['handovers'] as List).cast<Map<String, dynamic>>()) CashHandover.fromJson(h)],
    );
  });

  Future<void> recordHandover(String from, int amount, String note) => _guard(
    () => _client.rpc<dynamic>(
      'record_cash_handover',
      params: {'p_from': from, 'p_amount': amount, 'p_note': note.trim().isEmpty ? null : note.trim()},
    ),
  );

  Future<void> voidHandover(String id, String reason) =>
      _guard(() => _client.rpc<dynamic>('void_cash_handover', params: {'p_id': id, 'p_reason': reason}));
}

final cashRepositoryProvider = Provider<CashRepository>((ref) => CashRepository(ref.watch(supabaseClientProvider)));
final cashOverviewProvider = FutureProvider.autoDispose<CashOverview>(
  (ref) => ref.watch(cashRepositoryProvider).overview(),
);
