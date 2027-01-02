import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Rendez-vous du jour (maquettes MK-1 à MK-4, 02/01/2027) : une notification par jour au plus.

/// Sujets possibles, dans l'ordre du menu de la console.
const dailyTopics = <String, String>{
  'deal': 'La meilleure promo',
  'new': 'Les nouveautés',
  'favorites': 'Ses favoris en promo',
  'shop': 'Une boutique à découvrir',
  'none': 'Rien',
};

const weekDays = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

class DailyPlan {
  const DailyPlan({
    this.on = true,
    this.time = '18:30',
    this.week = const ['deal', 'new', 'favorites', 'deal', 'shop', 'deal', 'none'],
    this.strict = true,
    this.slow = true,
  });

  factory DailyPlan.fromJson(Object? v) {
    const d = DailyPlan();
    if (v is! Map) return d;
    final week = [for (final t in v['week'] as List? ?? const []) '$t'];
    return DailyPlan(
      on: v['on'] == true,
      time: v['time'] as String? ?? d.time,
      week: week.length == 7 ? week : d.week,
      strict: v['strict'] != false,
      slow: v['slow'] != false,
    );
  }

  final bool on;
  final String time;

  /// Sujet de chaque jour, lundi en premier.
  final List<String> week;

  /// Rien n'est envoyé un jour sans promo (ou sans nouveauté).
  final bool strict;

  /// Une personne qui n'ouvre plus n'en reçoit qu'une par semaine.
  final bool slow;

  Map<String, dynamic> toJson() => {'on': on, 'time': time, 'week': week, 'strict': strict, 'slow': slow};

  DailyPlan copyWith({bool? on, String? time, List<String>? week, bool? strict, bool? slow}) => DailyPlan(
    on: on ?? this.on,
    time: time ?? this.time,
    week: week ?? this.week,
    strict: strict ?? this.strict,
    slow: slow ?? this.slow,
  );
}

typedef DailyOffer = ({String? productId, DateTime? endsAt});
typedef DailyTopicResult = ({String topic, int sent, int opened, int orders});

class DailyResults {
  const DailyResults({
    this.sent = 0,
    this.people = 0,
    this.opened = 0,
    this.orders = 0,
    this.sales = 0,
    this.topics = const [],
    this.muted = 0,
    this.slowed = 0,
  });

  factory DailyResults.fromJson(Map<String, dynamic> j) {
    int n(Map<String, dynamic> m, String k) => (m[k] as num?)?.toInt() ?? 0;
    return DailyResults(
      sent: n(j, 'sent'),
      people: n(j, 'people'),
      opened: n(j, 'opened'),
      orders: n(j, 'orders'),
      sales: n(j, 'sales_fcfa'),
      topics: [
        for (final t in (j['topics'] as List? ?? const []).cast<Map<String, dynamic>>())
          (topic: t['topic'] as String, sent: n(t, 'sent'), opened: n(t, 'opened'), orders: n(t, 'orders')),
      ],
      muted: n(j, 'muted'),
      slowed: n(j, 'slowed'),
    );
  }

  final int sent;
  final int people;
  final int opened;
  final int orders;
  final int sales;
  final List<DailyTopicResult> topics;
  final int muted;
  final int slowed;
}

class DailyRepository {
  const DailyRepository(this._client);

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

  /// [article] : celui de la notification, tant qu'il est en promotion ; sinon la meilleure promo.
  Future<DailyOffer> offer([String? article]) async {
    final j = await _rpc<Map<String, dynamic>>('daily_offer', {'p_article': ?article});
    return (productId: j['product_id'] as String?, endsAt: DateTime.tryParse(j['ends_at'] as String? ?? '')?.toLocal());
  }

  /// Rendez-vous ouvert par la personne : compté une fois, sans rien bloquer si l'appel échoue.
  Future<void> opened(String sendId) async {
    try {
      await _client.rpc<dynamic>('daily_opened', params: {'p_id': sendId});
    } catch (_) {}
  }

  /// M'envoie le rendez-vous du jour ; rend son titre.
  Future<String> test() => _rpc<String>('admin_daily_test');

  Future<DailyResults> results(int days) async =>
      DailyResults.fromJson(await _rpc<Map<String, dynamic>>('admin_daily_results', {'p_days': days}));
}

final dailyRepositoryProvider = Provider((ref) => DailyRepository(ref.watch(supabaseClientProvider)));

final dailyOfferProvider = FutureProvider.autoDispose.family<DailyOffer, String?>(
  (ref, article) => ref.watch(dailyRepositoryProvider).offer(article),
  retry: (_, _) => null,
);

final dailyResultsProvider = FutureProvider.autoDispose.family<DailyResults, int>(
  (ref, days) => ref.watch(dailyRepositoryProvider).results(days),
  retry: (_, _) => null,
);

/// Lien d'une notification : l'écran à ouvrir, et l'envoi du rendez-vous à compter (`?rdv=…`) s'il y en a un.
({String route, String? sendId}) splitDailyRoute(String route) {
  final uri = Uri.tryParse(route);
  final id = uri?.queryParameters['rdv'];
  if (uri == null || id == null) return (route: route, sendId: null);
  final rest = {...uri.queryParameters}..remove('rdv');
  return (route: Uri(path: uri.path, queryParameters: rest.isEmpty ? null : rest).toString(), sendId: id);
}
