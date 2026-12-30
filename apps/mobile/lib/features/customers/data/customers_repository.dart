import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

/// Indicateurs d'un client (lot 8.4). Définitions : commandes, annulées comprises ; commandé = total des
/// commandes non annulées ; encaissé = encaissements non annulés ; reste à payer = commandé non encore encaissé.
class CustomerStats {
  const CustomerStats({
    required this.ordersCount,
    required this.cancelledCount,
    required this.orderedFcfa,
    required this.paidFcfa,
    required this.balanceFcfa,
    this.lastOrderAt,
  });

  factory CustomerStats.fromJson(Map<String, dynamic> j) => CustomerStats(
    ordersCount: (j['orders_count'] as num? ?? 0).toInt(),
    cancelledCount: (j['cancelled_count'] as num? ?? 0).toInt(),
    orderedFcfa: (j['ordered_fcfa'] as num? ?? 0).toInt(),
    paidFcfa: (j['paid_fcfa'] as num? ?? 0).toInt(),
    balanceFcfa: (j['balance_fcfa'] as num? ?? 0).toInt(),
    lastOrderAt: j['last_order_at'] == null ? null : DateTime.parse(j['last_order_at'] as String).toLocal(),
  );

  final int ordersCount;
  final int cancelledCount;
  final int orderedFcfa;
  final int paidFcfa;
  final int balanceFcfa;
  final DateTime? lastOrderAt;
}

class CustomerRow {
  const CustomerRow({
    required this.id,
    required this.stats,
    required this.suspended,
    required this.createdAt,
    this.name,
    this.email,
    this.whatsapp,
    this.gender,
    this.isGuest = false,
  });

  factory CustomerRow.fromJson(Map<String, dynamic> j) => CustomerRow(
    isGuest: j['is_guest'] as bool? ?? false,
    id: j['id'] as String,
    name: j['name'] as String?,
    email: j['email'] as String?,
    whatsapp: j['whatsapp'] as String?,
    gender: j['gender'] as String?,
    suspended: j['status'] == 'suspended',
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    stats: CustomerStats.fromJson(j),
  );

  final String id;

  /// Client ayant commandé sans compte (session invitée).
  final bool isGuest;
  final String? name;
  final String? email;
  final String? whatsapp;

  /// `female`, `male` ou null : facultatif, vu par l'équipe seulement (lot 5).
  final String? gender;
  String? get genderLabel => switch (gender) {
    'female' => 'Femme',
    'male' => 'Homme',
    _ => null,
  };
  final bool suspended;
  final DateTime createdAt;
  final CustomerStats stats;

  String get displayName => name ?? email ?? 'Client sans nom';
}

typedef CustomerAddress = ({
  String? label,
  String city,
  String? district,
  String? sector,
  String? landmark,
  String? phone,
  bool isDefault,
});
typedef CustomerOrder = ({
  String id,
  String number,
  String status,
  int totalFcfa,
  int dueFcfa,
  int paidFcfa,
  int articles,
  DateTime createdAt,
  List<String> thumbs,

  /// « Chemise en pagne et 1 autre » (lot 3) ; vide si la commande n'a plus d'article.
  String? title,
});

/// Profil calculé sur les commandes non annulées (fiche client v4) : rien n'est saisi ni supposé.
typedef CustomerInsights = ({
  int? avgBasketFcfa,
  String? preferredPayment,
  List<String> sizes,
  String? topCategory,
  bool loyal,
});

typedef CustomerReview = ({int rating, String? comment, String productName, DateTime createdAt, bool hidden});

class CustomerDetail {
  const CustomerDetail({
    required this.row,
    required this.isStaff,
    required this.profileCompleted,
    required this.reviewsCount,
    required this.addresses,
    required this.orders,
    required this.canManage,
    this.isGuest = false,
    this.notesCount = 0,
    this.lastSeenAt,
    this.insights = (avgBasketFcfa: null, preferredPayment: null, sizes: const [], topCategory: null, loyal: false),
    this.reviews = const [],
  });

  factory CustomerDetail.fromJson(Map<String, dynamic> j) => CustomerDetail(
    row: CustomerRow.fromJson({...j, ...(j['stats'] as Map<String, dynamic>)}),
    isStaff: j['is_staff'] as bool? ?? false,
    profileCompleted: j['profile_completed'] as bool? ?? false,
    reviewsCount: (j['reviews_count'] as num? ?? 0).toInt(),
    canManage: j['can_manage'] as bool? ?? false,
    isGuest: j['is_guest'] as bool? ?? false,
    notesCount: (j['notes_count'] as num? ?? 0).toInt(),
    lastSeenAt: DateTime.tryParse(j['last_seen_at'] as String? ?? '')?.toLocal(),
    insights: switch (j['insights']) {
      final Map<String, dynamic> i => (
        avgBasketFcfa: (i['avg_basket_fcfa'] as num?)?.toInt(),
        preferredPayment: i['preferred_payment'] as String?,
        sizes: [for (final s in (i['sizes'] as List? ?? const [])) s as String],
        topCategory: i['top_category'] as String?,
        loyal: i['loyal'] as bool? ?? false,
      ),
      _ => (avgBasketFcfa: null, preferredPayment: null, sizes: const <String>[], topCategory: null, loyal: false),
    },
    reviews: [
      for (final r in (j['reviews'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          rating: (r['rating'] as num).toInt(),
          comment: r['comment'] as String?,
          productName: r['product_name'] as String,
          createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
          hidden: r['status'] == 'hidden',
        ),
    ],
    addresses: [
      for (final a in (j['addresses'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          label: a['label'] as String?,
          city: a['city'] as String,
          district: a['district'] as String?,
          sector: a['sector'] as String?,
          landmark: a['landmark'] as String?,
          phone: a['phone'] as String?,
          isDefault: a['is_default'] as bool? ?? false,
        ),
    ],
    orders: [
      for (final o in (j['orders'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          id: o['id'] as String,
          number: o['number'] as String,
          status: o['status'] as String,
          totalFcfa: (o['total_fcfa'] as num).toInt(),
          dueFcfa: (o['due_fcfa'] as num? ?? o['total_fcfa'] as num).toInt(),
          paidFcfa: (o['paid_fcfa'] as num? ?? 0).toInt(),
          articles: (o['articles'] as num? ?? 0).toInt(),
          createdAt: DateTime.parse(o['created_at'] as String).toLocal(),
          thumbs: [for (final t in (o['thumbs'] as List? ?? const [])) t as String],
          title: (j['titles'] as Map?)?[o['id']] as String?,
        ),
    ],
  );

  final CustomerRow row;
  final bool isStaff;
  final bool profileCompleted;
  final int reviewsCount;
  final List<CustomerAddress> addresses;
  final List<CustomerOrder> orders;
  final bool canManage;

  /// Notes de l'équipe sur ce client (P2-A, C14).
  final int notesCount;
  final bool isGuest;
  final DateTime? lastSeenAt;
  final CustomerInsights insights;
  final List<CustomerReview> reviews;
}

enum CustomerSort {
  recent('recent', 'Dernière commande'),
  newest('new', 'Inscription récente'),
  orders('orders', 'Nombre de commandes'),
  amount('amount', 'Montant commandé'),
  name('name', 'Nom');

  const CustomerSort(this.code, this.label);
  final String code;
  final String label;
}

typedef CustomerPage = ({List<CustomerRow> items, int total});

/// Clients (lot 8.4) : RPC admin_list_customers, admin_get_customer, set_profile_status (customers.manage).
class CustomersRepository {
  CustomersRepository(this._client);

  final SupabaseClient _client;

  static const pageSize = 50;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<CustomerPage> list({String? search, CustomerSort sort = CustomerSort.recent, int page = 0}) =>
      _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>(
          'admin_list_customers',
          params: {
            'p_search': (search?.trim().isEmpty ?? true) ? null : search!.trim(),
            'p_sort': sort.code,
            'p_limit': pageSize,
            'p_offset': page * pageSize,
          },
        );
        return (
          items: [for (final i in (r['items'] as List).cast<Map<String, dynamic>>()) CustomerRow.fromJson(i)],
          total: (r['total'] as num).toInt(),
        );
      });

  /// Chiffres clés de la page Clients (console v3) : total, nouveaux sur 7 jours, fidèles.
  Future<({int total, int new7d, int loyal})> kpis() => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('customer_kpis');
    int n(String k) => (r[k] as num? ?? 0).toInt();
    return (total: n('total'), new7d: n('new_7d'), loyal: n('loyal'));
  });

  Future<CustomerDetail> detail(String id) => _guard(
    () async => CustomerDetail.fromJson(
      await _client.rpc<Map<String, dynamic>>('admin_get_customer', params: {'p_user_id': id}),
    ),
  );

  Future<void> setSuspended(String id, {required bool suspended}) => _guard(
    () => _client.rpc<dynamic>(
      'set_profile_status',
      params: {'p_user_id': id, 'p_status': suspended ? 'suspended' : 'active'},
    ),
  );
}
