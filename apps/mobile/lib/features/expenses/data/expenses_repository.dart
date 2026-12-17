import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Dépenses (P2-B, C9, D101) : permission « Dépenses ». Une dépense annulée reste listée, hors des totaux.
const expenseMethods = <String, String>{
  'cash': 'Espèces',
  'orange_money': 'Orange Money',
  'moov_money': 'Moov Money',
  'transfer': 'Virement',
};

typedef ExpenseCategory = ({String id, String name, bool active, bool used});

class Expense {
  const Expense({
    required this.id,
    required this.spentOn,
    required this.amount,
    required this.categoryId,
    required this.category,
    required this.method,
    this.note,
    this.proofPath,
    this.createdBy,
    this.cancelledAt,
    this.cancelReason,
  });

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
    id: j['id'] as String,
    spentOn: DateTime.parse(j['spent_on'] as String),
    amount: (j['amount_fcfa'] as num).toInt(),
    categoryId: j['category_id'] as String,
    category: j['category'] as String,
    method: j['method'] as String,
    note: j['note'] as String?,
    proofPath: j['proof_path'] as String?,
    createdBy: j['created_by_name'] as String?,
    cancelledAt: DateTime.tryParse(j['cancelled_at'] as String? ?? ''),
    cancelReason: j['cancel_reason'] as String?,
  );

  final String id;
  final DateTime spentOn;
  final int amount;
  final String categoryId;
  final String category;
  final String method;
  final String? note;
  final String? proofPath;
  final String? createdBy;
  final DateTime? cancelledAt;
  final String? cancelReason;

  bool get cancelled => cancelledAt != null;
}

typedef ExpenseList = ({
  int total,
  int count,
  int cancelled,
  List<({String name, int amount})> byCategory,
  List<Expense> items,
});

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class ExpensesRepository {
  ExpensesRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<List<ExpenseCategory>> categories() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('expense_categories_list');
    return [
      for (final c in rows.cast<Map<String, dynamic>>())
        (
          id: c['id'] as String,
          name: c['name'] as String,
          active: c['active'] as bool? ?? true,
          used: c['used'] as bool? ?? false,
        ),
    ];
  });

  Future<ExpenseList> list(DateTime from, DateTime to) => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>(
      'expenses_list',
      params: {'p_from': _day(from), 'p_to': _day(to), 'p_category_id': null, 'p_method': null},
    );
    return (
      total: (j['total_fcfa'] as num? ?? 0).toInt(),
      count: (j['count'] as num? ?? 0).toInt(),
      cancelled: (j['cancelled'] as num? ?? 0).toInt(),
      byCategory: [
        for (final c in (j['by_category'] as List? ?? const []).cast<Map<String, dynamic>>())
          (name: c['name'] as String, amount: (c['amount_fcfa'] as num).toInt()),
      ],
      items: [for (final e in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) Expense.fromJson(e)],
    );
  });

  Future<void> save({
    String? id,
    required DateTime spentOn,
    required int amount,
    required String categoryId,
    required String method,
    String? note,
    String? proofPath,
  }) => _guard(
    () => _client.rpc<dynamic>(
      'expense_save',
      params: {
        'p_id': id,
        'p_spent_on': _day(spentOn),
        'p_amount': amount,
        'p_category_id': categoryId,
        'p_method': method,
        'p_note': note,
        'p_proof_path': proofPath,
      },
    ),
  );

  Future<void> cancel(String id, String reason) =>
      _guard(() => _client.rpc<dynamic>('expense_cancel', params: {'p_id': id, 'p_reason': reason}));
}

final expensesRepositoryProvider = Provider<ExpensesRepository>(
  (ref) => ExpensesRepository(ref.watch(supabaseClientProvider)),
);

final expenseCategoriesProvider = FutureProvider.autoDispose<List<ExpenseCategory>>(
  (ref) => ref.watch(expensesRepositoryProvider).categories(),
);

final expensesProvider = FutureProvider.autoDispose.family<ExpenseList, (DateTime, DateTime)>(
  (ref, p) => ref.watch(expensesRepositoryProvider).list(p.$1, p.$2),
);
