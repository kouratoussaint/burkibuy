import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/format/date_time.dart';
import '../../core/supabase/providers.dart';
import '../banners/banner_design.dart';
import 'seller_money.dart';
import 'shops.dart';

/// Options d'une boutique (lot 4) : pause, horaires, préparation, stock bas, remerciement, notifications, compte de
/// retrait, promotions, codes, avis, clients et partage. Tout est contrôlé par la base.

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime? _date(Object? v) => DateTime.tryParse(v as String? ?? '')?.toLocal();

const weekDays = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

/// Heures d'ouverture d'un jour, « 08:00 » et « 19:00 » ; null : fermé.
typedef DayHours = ({String open, String close});
typedef ClosedDay = ({DateTime date, String? label});

/// « 8 h », « 8 h 30 ».
String hourLabel(String hhmm) {
  final p = hhmm.split(':');
  return '${int.parse(p[0])} h${p[1] == '00' ? '' : ' ${p[1]}'}';
}

String dayHoursLabel(DayHours h) => '${hourLabel(h.open)} à ${hourLabel(h.close)}';

class Opening {
  const Opening(this.days);

  /// null : la boutique n'a pas donné d'horaires.
  static Opening? fromJson(Object? j) {
    if (j is! Map) return null;
    return Opening({
      for (var d = 1; d <= 7; d++)
        d: switch (j['$d']) {
          final List<dynamic> h when h.length == 2 => (open: h[0] as String, close: h[1] as String),
          _ => null,
        },
    });
  }

  /// Lundi = 1.
  final Map<int, DayHours?> days;

  Map<String, Object?> toJson() => {
    for (var d = 1; d <= 7; d++)
      '$d': switch (days[d]) {
        final DayHours h => [h.open, h.close],
        _ => null,
      },
  };

  static bool _closedOn(List<ClosedDay> closed, DateTime day) =>
      closed.any((c) => c.date.year == day.year && c.date.month == day.month && c.date.day == day.day);

  /// « Ouverte, ferme à 19 h », « Fermée, ouvre lundi à 8 h ».
  ({bool open, String label}) state(DateTime now, [List<ClosedDay> closed = const []]) {
    final hm = mmTime(now);
    for (var i = 0; i < 15; i++) {
      final day = DateTime(now.year, now.month, now.day + i);
      final h = _closedOn(closed, day) ? null : days[day.weekday];
      if (h == null) continue;
      if (i == 0 && hm.compareTo(h.open) >= 0 && hm.compareTo(h.close) < 0) {
        return (open: true, label: 'Ouverte, ferme à ${hourLabel(h.close)}');
      }
      if (i == 0 && hm.compareTo(h.close) >= 0) continue;
      final when = switch (i) {
        0 => '',
        1 => 'demain ',
        < 7 => '${weekDays[day.weekday - 1].toLowerCase()} ',
        _ => 'le ${mmDate(day)} ',
      };
      return (open: false, label: 'Fermée, ouvre $whenà ${hourLabel(h.open)}');
    }
    return (open: false, label: 'Fermée');
  }

  /// « Lundi à vendredi, 8 h à 19 h ; samedi, 8 h à 13 h ».
  String get summary {
    final parts = <String>[];
    for (var d = 1; d <= 7;) {
      final h = days[d];
      var e = d;
      while (e < 7 && days[e + 1] == h) {
        e++;
      }
      if (h != null) {
        final name = d == e ? weekDays[d - 1] : '${weekDays[d - 1]} à ${weekDays[e - 1].toLowerCase()}';
        parts.add('${parts.isEmpty ? name : name.toLowerCase()}, ${dayHoursLabel(h)}');
      }
      d = e + 1;
    }
    return parts.isEmpty ? 'Fermée' : parts.join(' ; ');
  }
}

List<ClosedDay> closedDaysFrom(Object? j) => [
  for (final d in (j as List? ?? const []).cast<Map<String, dynamic>>())
    (date: DateTime.parse(d['date'] as String), label: d['label'] as String?),
];

/// Notifications que le vendeur peut couper ; l'argent, les retraits et la sécurité partent toujours.
enum ShopNotice {
  order('order', 'Nouvelle commande', 'Coupée : elle reste dans la liste, sans alerte', true),
  reminder('reminder', 'Rappel si je ne confirme pas', null, true),
  received('received', 'Le client a reçu sa commande', null, true),
  back('return', 'Demande de retour', null, true),
  review('review', 'Avis et questions', null, false),
  lowStock('low_stock', 'Stock bas', 'Quand un article atteint votre seuil', false),
  tip('tip', 'Conseils de BurkiBuy', 'Annonces et ventes de saison', false);

  const ShopNotice(this.db, this.label, this.hint, this.isOrder);
  final String db;
  final String label;
  final String? hint;
  final bool isOrder;
}

typedef ShopAccount = ({String method, String phone, String holder, bool isDefault});

class ShopOptions {
  const ShopOptions({
    this.slug = '',
    this.pausedUntil,
    this.pauseMessage,
    this.opening,
    this.closedDays = const [],
    this.prepDays = 0,
    this.lowStock = 0,
    this.thanksEnabled = false,
    this.thanksMessage,
    this.muted = const {},
    this.accounts = const [],
    this.banner,
    this.promoCount = 0,
    this.promoEndsAt,
    this.codes = 0,
    this.unanswered = 0,
    this.customers = 0,
    this.returning = 0,
    this.enabled = const {},
    this.pauseMaxDays = 60,
  });

  factory ShopOptions.fromJson(Map<String, dynamic> j) {
    final promo = j['promotions'] as Map<String, dynamic>? ?? const {};
    return ShopOptions(
      slug: j['slug'] as String? ?? '',
      pausedUntil: _date(j['paused_until']),
      pauseMessage: j['pause_message'] as String?,
      opening: Opening.fromJson(j['opening']),
      closedDays: closedDaysFrom(j['closed_days']),
      prepDays: _int(j['prep_days']),
      lowStock: _int(j['low_stock_threshold']),
      thanksEnabled: j['thanks_enabled'] == true,
      thanksMessage: j['thanks_message'] as String?,
      muted: {for (final m in j['muted'] as List? ?? const []) m as String},
      accounts: [
        for (final a in (j['accounts'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            method: a['method'] as String,
            phone: a['phone'] as String,
            holder: a['holder'] as String,
            isDefault: a['is_default'] == true,
          ),
      ],
      banner: BannerDesign.fromJson((j['banner_view'] ?? j['banner_design']) as Map<String, dynamic>?),
      promoCount: _int(promo['count']),
      promoEndsAt: _date(promo['ends_at']),
      codes: _int(j['codes']),
      unanswered: _int(j['unanswered']),
      customers: _int(j['customers']),
      returning: _int(j['returning']),
      enabled: {
        for (final e in (j['enabled'] as Map<String, dynamic>? ?? const {}).entries)
          if (e.value == true) e.key,
      },
      pauseMaxDays: (j['pause_max_days'] as num?)?.toInt() ?? 60,
    );
  }

  final String slug;
  final DateTime? pausedUntil;
  final String? pauseMessage;
  final Opening? opening;
  final List<ClosedDay> closedDays;
  final int prepDays;
  final int lowStock;
  final bool thanksEnabled;
  final String? thanksMessage;
  final Set<String> muted;
  final List<ShopAccount> accounts;
  final BannerDesign? banner;
  final int promoCount;
  final DateTime? promoEndsAt;
  final int codes;
  final int unanswered;
  final int customers;
  final int returning;

  /// Options ouvertes par BurkiBuy : promos, codes, pause, thanks, banner.
  final Set<String> enabled;
  final int pauseMaxDays;

  bool get paused => pausedUntil?.isAfter(DateTime.now()) ?? false;
}

typedef ShopPromotion = ({
  String id,
  String kind,
  int value,
  DateTime startsAt,
  DateTime? endsAt,
  String state,
  List<({String id, String name, String? thumb})> products,
});

/// « −20 % » ou « −1 000 F ».
String discountLabel(String kind, int value, String Function(int) money) =>
    kind == 'percent' ? '−$value %' : '−${money(value)}';

typedef ShopCode = ({
  String? id,
  String code,
  String kind,
  int value,
  int minOrder,
  int? maxUses,
  bool oncePerCustomer,
  DateTime? endsAt,
  bool active,
  String state,
  int uses,
  int discountFcfa,
});

class ShopReviews {
  const ShopReviews({this.rating, this.canReply = false, this.counts = const {}, this.items = const []});

  factory ShopReviews.fromJson(Map<String, dynamic> j) => ShopReviews(
    rating: (j['rating'] as num?)?.toDouble(),
    canReply: j['can_reply'] == true,
    counts: {for (final e in (j['counts'] as Map<String, dynamic>).entries) e.key: _int(e.value)},
    items: [
      for (final r in (j['items'] as List).cast<Map<String, dynamic>>())
        (
          id: r['id'] as String,
          rating: _int(r['rating']),
          comment: r['comment'] as String?,
          author: r['author'] as String,
          at: _date(r['created_at'])!,
          reply: r['reply'] as String?,
          byBurkiBuy: r['reply'] != null && r['reply_from'] == 'burkibuy',
          product: r['product'] as String,
          thumb: r['thumb'] as String?,
        ),
    ],
  );

  final double? rating;
  final bool canReply;
  final Map<String, int> counts;
  final List<
    ({
      String id,
      int rating,
      String? comment,
      String author,
      DateTime at,
      String? reply,
      bool byBurkiBuy,
      String product,
      String? thumb,
    })
  >
  items;
}

typedef ShopCustomer = ({String name, String? city, int orders, int spentFcfa, DateTime lastAt, bool loyal});
typedef ShopCustomers = ({int total, int returning, int basketFcfa, List<ShopCustomer> items});
typedef ShopShare = ({String slug, int week, int month, int orders});
typedef SellerHelp = ({List<({String q, String a})> guides, List<({String q, String a})> faq});

/// Détail d'un mouvement d'argent.
class MovementDetail {
  const MovementDetail(this.json);

  final Map<String, dynamic> json;

  String get kind => json['kind'] as String;
  int fcfa(String key) => _int(json['${key}_fcfa']);
  DateTime? at(String key) => _date(json[key]);
  bool flag(String key) => json[key] == true;
  String? text(String key) => json[key] as String?;
  num get rate => json['commission_rate'] as num? ?? 0;
  int get returnDays => _int(json['return_days']);
  List<String> get methods => [for (final m in json['methods'] as List? ?? const []) m as String];
  List<({String name, int quantity, String? thumb, String? detail})> get items => [
    for (final i in (json['items'] as List? ?? const []).cast<Map<String, dynamic>>())
      (
        name: i['name'] as String,
        quantity: _int(i['quantity']),
        thumb: i['thumb'] as String?,
        detail: (i['detail'] as String?)?.trim().isEmpty ?? true ? null : i['detail'] as String,
      ),
  ];
  Map<String, dynamic>? get payoutJson => json['payout'] as Map<String, dynamic>?;
  SellerPayout? get payout => payoutJson == null ? null : SellerPayout.fromJson(payoutJson!);
  DateTime? get takenAt => _date(payoutJson?['taken_at']);
}

/// Adresse courte de la boutique, à partager et à imprimer.
String shopShortLink(String slug) => 'https://burkibuy.com/app/$slug';

class ShopOptionsRepository {
  ShopOptionsRepository(this._client);

  final SupabaseClient _client;

  Future<T> _rpc<T>(String fn, [Map<String, Object?> params = const {}]) =>
      shopGuard(() => _client.rpc<T>(fn, params: params));

  Future<ShopOptions> options() async => ShopOptions.fromJson(await _rpc<Map<String, dynamic>>('my_shop_options'));
  Future<void> update(Map<String, Object?> changes) => _rpc<dynamic>('update_shop_options', {'p_changes': changes});

  /// [until] vide : la boutique rouvre tout de suite.
  Future<void> pause(DateTime? until, [String? message]) =>
      _rpc<dynamic>('set_shop_pause', {'p_until': until?.toUtc().toIso8601String(), 'p_message': message});

  Future<void> saveAccount(String method, String phone, String holder, {required bool isDefault}) => _rpc<dynamic>(
    'save_shop_payout_account',
    {'p_method': method, 'p_phone': phone, 'p_holder': holder, 'p_default': isDefault},
  );

  Future<void> saveBanner(BannerDesign? d) => _rpc<dynamic>('save_shop_banner', {'p_design': d?.toJson()});

  Future<List<ShopPromotion>> promotions() async => [
    for (final p in (await _rpc<List<dynamic>>('my_shop_promotions')).cast<Map<String, dynamic>>())
      (
        id: p['id'] as String,
        kind: p['kind'] as String,
        value: _int(p['value']),
        startsAt: _date(p['starts_at'])!,
        endsAt: _date(p['ends_at']),
        state: p['state'] as String,
        products: [
          for (final x in (p['products'] as List).cast<Map<String, dynamic>>())
            (id: x['id'] as String, name: x['name'] as String, thumb: x['thumb'] as String?),
        ],
      ),
  ];

  Future<int> createPromotion({
    required String kind,
    required int value,
    required List<String> productIds,
    DateTime? startsAt,
    required DateTime endsAt,
    String? seasonId,
  }) async {
    final r = await _rpc<Map<String, dynamic>>('create_shop_promotion', {
      'p_kind': kind,
      'p_value': value,
      'p_product_ids': productIds,
      'p_starts_at': startsAt?.toUtc().toIso8601String(),
      'p_ends_at': endsAt.toUtc().toIso8601String(),
    });
    if (seasonId != null) await _rpc<dynamic>('join_season', {'p_promotion': r['id'], 'p_season': seasonId});
    return _int(r['products']);
  }

  Future<void> endPromotion(String id) => _rpc<dynamic>('end_shop_promotion', {'p_id': id});

  Future<List<ShopCode>> codes() async => [
    for (final c in (await _rpc<List<dynamic>>('my_shop_codes')).cast<Map<String, dynamic>>())
      (
        id: c['id'] as String,
        code: c['code'] as String,
        kind: c['kind'] as String,
        value: _int(c['value']),
        minOrder: _int(c['min_order_fcfa']),
        maxUses: (c['max_uses'] as num?)?.toInt(),
        oncePerCustomer: c['once_per_customer'] == true,
        endsAt: _date(c['ends_at']),
        active: c['active'] == true,
        state: c['state'] as String,
        uses: _int(c['uses']),
        discountFcfa: _int(c['discount_fcfa']),
      ),
  ];

  Future<void> saveCode(ShopCode c) => _rpc<dynamic>('save_shop_code', {
    'p_code': {
      'id': c.id,
      'code': c.code,
      'kind': c.kind,
      'value': c.value,
      'min_order_fcfa': c.minOrder,
      'max_uses': c.maxUses,
      'once_per_customer': c.oncePerCustomer,
      'ends_at': c.endsAt?.toUtc().toIso8601String(),
      'active': c.active,
    },
  });

  Future<ShopReviews> reviews(String filter) async =>
      ShopReviews.fromJson(await _rpc<Map<String, dynamic>>('my_shop_reviews', {'p_filter': filter, 'p_limit': 100}));

  Future<void> reply(String id, String? text) =>
      _rpc<dynamic>('seller_review_reply', {'p_review_id': id, 'p_reply': text});

  Future<ShopCustomers> customers({String search = '', String sort = 'amount'}) async {
    final j = await _rpc<Map<String, dynamic>>('my_shop_customers', {
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_sort': sort,
      'p_limit': 500,
    });
    return (
      total: _int(j['total']),
      returning: _int(j['returning']),
      basketFcfa: _int(j['basket_fcfa']),
      items: [
        for (final c in (j['items'] as List).cast<Map<String, dynamic>>())
          (
            name: c['name'] as String,
            city: c['city'] as String?,
            orders: _int(c['orders']),
            spentFcfa: _int(c['spent_fcfa']),
            lastAt: _date(c['last_at'])!,
            loyal: c['loyal'] == true,
          ),
      ],
    );
  }

  Future<ShopShare> share() async {
    final j = await _rpc<Map<String, dynamic>>('my_shop_share');
    return (slug: j['slug'] as String, week: _int(j['week']), month: _int(j['month']), orders: _int(j['orders']));
  }

  Future<MovementDetail> movement(int id) async =>
      MovementDetail(await _rpc<Map<String, dynamic>>('my_shop_movement', {'p_id': id}));

  Future<void> alertReopening(String shopId) => _rpc<dynamic>('alert_shop_reopening', {'p_shop_id': shopId});

  Future<SellerHelp> help() => shopGuard(() async {
    final r = await _client.from('app_settings').select('value').eq('key', 'help.sellers').maybeSingle();
    final rows = (r?['value'] as List? ?? const []).cast<Map<String, dynamic>>();
    List<({String q, String a})> of(String kind) => [
      for (final h in rows)
        if ((h['kind'] ?? 'faq') == kind) (q: h['q'] as String, a: h['a'] as String),
    ];
    return (guides: of('guide'), faq: of('faq'));
  });
}

Duration? _noRetry(int count, Object error) => null;

final shopOptionsRepositoryProvider = Provider<ShopOptionsRepository>(
  (ref) => ShopOptionsRepository(ref.watch(supabaseClientProvider)),
);
final shopOptionsProvider = FutureProvider.autoDispose<ShopOptions>(
  (ref) => ref.watch(shopOptionsRepositoryProvider).options(),
  retry: _noRetry,
);
final shopPromotionsProvider = FutureProvider.autoDispose<List<ShopPromotion>>(
  (ref) => ref.watch(shopOptionsRepositoryProvider).promotions(),
  retry: _noRetry,
);
final shopCodesProvider = FutureProvider.autoDispose<List<ShopCode>>(
  (ref) => ref.watch(shopOptionsRepositoryProvider).codes(),
  retry: _noRetry,
);
final myShopReviewsProvider = FutureProvider.autoDispose.family<ShopReviews, String>(
  (ref, filter) => ref.watch(shopOptionsRepositoryProvider).reviews(filter),
  retry: _noRetry,
);
final myShopCustomersProvider = FutureProvider.autoDispose.family<ShopCustomers, ({String search, String sort})>(
  (ref, f) => ref.watch(shopOptionsRepositoryProvider).customers(search: f.search, sort: f.sort),
  retry: _noRetry,
);
final shopShareProvider = FutureProvider.autoDispose<ShopShare>(
  (ref) => ref.watch(shopOptionsRepositoryProvider).share(),
  retry: _noRetry,
);
final movementProvider = FutureProvider.autoDispose.family<MovementDetail, int>(
  (ref, id) => ref.watch(shopOptionsRepositoryProvider).movement(id),
  retry: _noRetry,
);
final sellerHelpProvider = FutureProvider.autoDispose<SellerHelp>(
  (ref) => ref.watch(shopOptionsRepositoryProvider).help(),
  retry: _noRetry,
);
