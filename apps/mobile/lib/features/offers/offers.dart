import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Offres aux clients (lot 11) : bons, parrainage, points de visite, panier oublié, ventes de saison.

int _n(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime _at(Object? v) => DateTime.parse(v as String).toLocal();

typedef Voucher = ({String code, int amount, int min, DateTime endsAt, String origin});

class Referral {
  const Referral({
    required this.code,
    required this.referrer,
    required this.referred,
    required this.min,
    this.joined = 0,
    this.rewarded = 0,
    this.canEnter = false,
    this.entered = false,
  });

  final String code;

  /// Bon du parrain et bon du filleul (F).
  final int referrer;
  final int referred;
  final int min;
  final int joined;
  final int rewarded;
  final bool canEnter;
  final bool entered;
}

typedef VisitPoints = ({int points, int monthly, int month});

class MyOffers {
  const MyOffers({this.vouchers = const [], this.referral, this.visits});

  factory MyOffers.fromJson(Map<String, dynamic> j) {
    final r = j['referral'] as Map<String, dynamic>?;
    final v = j['visits'] as Map<String, dynamic>?;
    return MyOffers(
      vouchers: [
        for (final x in (j['vouchers'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            code: x['code'] as String,
            amount: _n(x['amount']),
            min: _n(x['min']),
            endsAt: _at(x['ends_at']),
            origin: x['origin'] as String? ?? '',
          ),
      ],
      referral: r == null
          ? null
          : Referral(
              code: r['code'] as String,
              referrer: _n(r['referrer']),
              referred: _n(r['referred']),
              min: _n(r['min']),
              joined: _n(r['joined']),
              rewarded: _n(r['rewarded']),
              canEnter: r['can_enter'] == true,
              entered: r['entered'] == true,
            ),
      visits: v == null ? null : (points: _n(v['points']), monthly: _n(v['monthly']), month: _n(v['month'])),
    );
  }

  final List<Voucher> vouchers;
  final Referral? referral;
  final VisitPoints? visits;

  /// Rien d'ouvert et aucun bon : l'entrée du compte disparaît.
  bool get isEmpty => vouchers.isEmpty && referral == null && visits == null;
}

/// Vente de saison en cours.
typedef SeasonNow = ({String id, String name, String message, DateTime endsAt, int count, List<String> products});

/// Vente de saison de la console.
class SeasonSale {
  const SeasonSale({
    this.id,
    required this.name,
    this.message = '',
    required this.startsAt,
    required this.endsAt,
    this.active = false,
    this.invited = false,
    this.state = 'off',
    this.products = 0,
    this.shops = 0,
  });

  factory SeasonSale.fromJson(Map<String, dynamic> j) => SeasonSale(
    id: j['id'] as String,
    name: j['name'] as String,
    message: j['message'] as String? ?? '',
    startsAt: _at(j['starts_at']),
    endsAt: _at(j['ends_at']),
    active: j['active'] == true,
    invited: j['invited_at'] != null,
    state: j['state'] as String? ?? 'off',
    products: _n(j['products']),
    shops: _n(j['shops']),
  );

  final String? id;
  final String name;
  final String message;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool active;
  final bool invited;

  /// `off`, `planned`, `open` ou `ended`.
  final String state;
  final int products;
  final int shops;
}

typedef VoucherResult = ({int given, int used, int cost, int sales});

class OffersResults {
  OffersResults.fromJson(Map<String, dynamic> j)
    : vouchers = {
        for (final e in (j['vouchers'] as Map<String, dynamic>? ?? const {}).entries)
          e.key: (
            given: _n((e.value as Map)['given']),
            used: _n((e.value as Map)['used']),
            cost: _n((e.value as Map)['cost_fcfa']),
            sales: _n((e.value as Map)['sales_fcfa']),
          ),
      },
      joined = _n(j['joined']),
      rewarded = _n(j['rewarded']),
      visitPoints = _n(j['visit_points']),
      visitors = _n(j['visitors']),
      carts = _n(j['carts']),
      cartOrders = _n(j['cart_orders']),
      loyalty = j['loyalty'] == true;

  final Map<String, VoucherResult> vouchers;
  final int joined;
  final int rewarded;
  final int visitPoints;
  final int visitors;
  final int carts;
  final int cartOrders;

  /// Le programme de fidélité est ouvert.
  final bool loyalty;
}

class OffersRepository {
  const OffersRepository(this._client);

  final SupabaseClient _client;

  Future<T> _rpc<T>(String name, [Map<String, dynamic>? params]) async {
    try {
      return await _client.rpc<dynamic>(name, params: params) as T;
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<MyOffers> mine() async => MyOffers.fromJson(await _rpc<Map<String, dynamic>>('my_offers'));

  /// Faux : code inconnu.
  Future<bool> useReferral(String code) async => await _rpc<dynamic>('use_referral_code', {'p_code': code}) == true;

  /// Points gagnés par la visite du jour.
  Future<int> visit() async => _n(await _rpc<dynamic>('daily_visit'));

  Future<SeasonNow?> season({bool items = false}) async {
    final j = await _rpc<Map<String, dynamic>?>('season_now', {'p_items': items});
    return j == null
        ? null
        : (
            id: j['id'] as String,
            name: j['name'] as String,
            message: j['message'] as String? ?? '',
            endsAt: _at(j['ends_at']),
            count: _n(j['count']),
            products: [for (final c in j['items'] as List? ?? const []) (c as Map)['id'] as String],
          );
  }

  Future<List<SeasonSale>> toJoin() async => [
    for (final s in (await _rpc<List<dynamic>>('seasons_to_join')).cast<Map<String, dynamic>>())
      SeasonSale.fromJson({...s, 'active': true}),
  ];
  Future<void> join(String promotionId, String seasonId) =>
      _rpc<dynamic>('join_season', {'p_promotion': promotionId, 'p_season': seasonId});

  Future<List<SeasonSale>> seasons() async => [
    for (final s in (await _rpc<List<dynamic>>('admin_list_seasons')).cast<Map<String, dynamic>>())
      SeasonSale.fromJson(s),
  ];
  Future<void> saveSeason(SeasonSale s) => _rpc<dynamic>('admin_save_season', {
    'p_season': {
      'id': s.id,
      'name': s.name.trim(),
      'message': s.message.trim(),
      'starts_at': s.startsAt.toUtc().toIso8601String(),
      'ends_at': s.endsAt.toUtc().toIso8601String(),
      'active': s.active,
    },
  });
  Future<void> deleteSeason(String id) => _rpc<dynamic>('admin_delete_season', {'p_id': id});
  Future<int> inviteSeason(String id) async => _n(await _rpc<dynamic>('admin_invite_season', {'p_id': id}));
  Future<OffersResults> results(int days) async =>
      OffersResults.fromJson(await _rpc<Map<String, dynamic>>('admin_offers_results', {'p_days': days}));
}

final offersRepositoryProvider = Provider((ref) => OffersRepository(ref.watch(supabaseClientProvider)));

Duration? _noRetry(int _, Object _) => null;

final myOffersProvider = FutureProvider.autoDispose<MyOffers>((ref) async {
  if (ref.watch(currentUserIdProvider) == null || ref.watch(isGuestProvider)) return const MyOffers();
  return ref.watch(offersRepositoryProvider).mine();
}, retry: _noRetry);

final seasonNowProvider = FutureProvider.autoDispose<SeasonNow?>(
  (ref) => ref.watch(offersRepositoryProvider).season(),
  retry: _noRetry,
);
final seasonPageProvider = FutureProvider.autoDispose<({SeasonNow? sale})>(
  (ref) async => (sale: await ref.watch(offersRepositoryProvider).season(items: true)),
  retry: _noRetry,
);
final seasonsToJoinProvider = FutureProvider.autoDispose<List<SeasonSale>>(
  (ref) => ref.watch(offersRepositoryProvider).toJoin(),
  retry: _noRetry,
);
final adminSeasonsProvider = FutureProvider.autoDispose<List<SeasonSale>>(
  (ref) => ref.watch(offersRepositoryProvider).seasons(),
  retry: _noRetry,
);
final offersResultsProvider = FutureProvider.autoDispose.family<OffersResults, int>(
  (ref, days) => ref.watch(offersRepositoryProvider).results(days),
  retry: _noRetry,
);
