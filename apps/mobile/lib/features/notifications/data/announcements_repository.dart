import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Lot C5 : annonces aux clients (catégorie Promotions), limite par semaine.
const announcementAudiences = {
  'all': 'Tous les clients',
  'loyal': 'Clients fidèles',
  'favorites': 'Clients qui ont mis un article en favori',
  'sellers': 'Vendeurs',
};

/// Page ouverte par l'annonce (lot 3).
const announcementTargets = {
  'home': 'L’accueil',
  'promo': 'La page Promo',
  'new': 'Les nouveautés',
  'shops': 'Les boutiques',
  'product': 'Un article',
};

typedef AnnouncementPreview = ({int recipients, int weeklyMax, int sentThisWeek});

/// [sentAt] : date d'envoi, ou date prévue si elle est programmée.
typedef AnnouncementItem = ({
  String id,
  String title,
  String audience,
  String? product,
  bool scheduled,
  int received,
  int read,
  DateTime sentAt,
});

class AnnouncementsRepository {
  AnnouncementsRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    }
  }

  Future<AnnouncementPreview> preview(String audience, String? productId) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'announcement_preview',
      params: {'p_audience': audience, 'p_product_id': productId},
    );
    return (
      recipients: (r['recipients'] as num).toInt(),
      weeklyMax: (r['weekly_max'] as num).toInt(),
      sentThisWeek: (r['sent_this_week'] as num).toInt(),
    );
  });

  /// [at] : envoi programmé ; vide : tout de suite.
  Future<int> send({
    required String title,
    required String message,
    required String audience,
    String? productId,
    String target = 'home',
    DateTime? at,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'send_announcement',
      params: {
        'p_title': title.trim(),
        'p_message': message.trim(),
        'p_audience': audience,
        'p_product_id': productId,
        'p_target': target,
        'p_at': at?.toUtc().toIso8601String(),
      },
    );
    return (r['recipients'] as num).toInt();
  });

  Future<void> cancel(String id) => _guard(() => _client.rpc<void>('cancel_announcement', params: {'p_id': id}));

  Future<List<AnnouncementItem>> list() => _guard(() async {
    final r = await _client.rpc<List<dynamic>>('list_announcements');
    return [
      for (final a in r.cast<Map<String, dynamic>>())
        (
          id: a['id'] as String,
          title: a['title'] as String,
          audience: a['audience'] as String,
          product: a['product'] as String?,
          scheduled: a['scheduled'] == true,
          received: (a['received'] as num? ?? 0).toInt(),
          read: (a['read'] as num? ?? 0).toInt(),
          sentAt: DateTime.parse(a['sent_at'] as String).toLocal(),
        ),
    ];
  });
}

final announcementsRepositoryProvider = Provider<AnnouncementsRepository>(
  (ref) => AnnouncementsRepository(ref.watch(supabaseClientProvider)),
);
final announcementsProvider = FutureProvider.autoDispose<List<AnnouncementItem>>(
  (ref) => ref.watch(announcementsRepositoryProvider).list(),
);
final announcementPreviewProvider = FutureProvider.autoDispose
    .family<AnnouncementPreview, ({String audience, String? productId})>(
      (ref, a) => ref.watch(announcementsRepositoryProvider).preview(a.audience, a.productId),
    );
