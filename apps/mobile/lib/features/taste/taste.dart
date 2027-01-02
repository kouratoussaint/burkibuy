import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/domain/shop_models.dart';
import '../catalog/presentation/shop/shop_providers.dart' show shopRepositoryProvider;

/// Articles selon les goûts (demandé le 02/01/2027) : le serveur garde des points par catégorie, marque et niveau de
/// prix pour un compte connecté, et calcule l'ordre des articles pour l'application et le site.

/// Goûts montrés à la personne : fonction ouverte par BurkiBuy, choix de la personne, catégories du moment.
typedef Tastes = ({bool open, bool on, List<String> names});

class TasteRepository {
  const TasteRepository(this._client);

  final SupabaseClient _client;

  /// Articles, du premier au dernier ; vide : l'ordre habituel reste. [seen] : vus sur ce téléphone, jamais gardés.
  Future<List<String>> feed(List<String> seen) async => [
    for (final id in await _client.rpc<List<dynamic>>('my_feed', params: {'p_seen': seen})) id as String,
  ];

  Future<void> log({String? productId, String? categoryId}) =>
      _client.rpc<dynamic>('log_interest', params: {'p_product': productId, 'p_category': categoryId});

  Future<Tastes> mine() async {
    final j = await _client.rpc<Map<String, dynamic>>('my_tastes');
    return (
      open: j['open'] == true,
      on: j['on'] == true,
      names: [for (final n in j['names'] as List? ?? const []) n as String],
    );
  }

  Future<void> clear() => _client.rpc<dynamic>('clear_my_tastes');
  Future<void> turn({required bool on}) => _client.rpc<dynamic>('set_my_tastes', params: {'p_on': on});
}

final tasteRepositoryProvider = Provider((ref) => TasteRepository(ref.watch(supabaseClientProvider)));

final myTastesProvider = FutureProvider.autoDispose<Tastes>((ref) async {
  if (ref.watch(currentUserIdProvider) == null || ref.watch(isGuestProvider)) {
    return (open: false, on: false, names: const <String>[]);
  }
  return ref.watch(tasteRepositoryProvider).mine();
}, retry: (_, _) => null);

/// Ordre des articles de la personne. Gardé sur le téléphone pour s'afficher tout de suite, même hors connexion.
/// Il ne change jamais pendant le défilement : seulement au lancement, au changement de compte, en tirant l'accueil
/// vers le bas ou en revenant sur un onglet après avoir regardé des articles.
class FeedNotifier extends Notifier<List<String>> {
  static const _key = 'shop.feed.v1';
  final _pending = <Future<void>>{};
  bool _dirty = false;

  @override
  List<String> build() {
    final who = ref.watch(currentUserIdProvider) ?? 'visiteur';
    Future.microtask(() => _start(who));
    return const [];
  }

  String get _who => ref.read(currentUserIdProvider) ?? 'visiteur';

  Future<void> _start(String who) async {
    try {
      final kept = (await SharedPreferences.getInstance()).getStringList(_key);
      if (ref.mounted && kept != null && kept.isNotEmpty && kept.first == who && who == _who) state = kept.sublist(1);
    } catch (_) {}
    await refresh();
  }

  Future<void> refresh() async {
    _dirty = false;
    try {
      await Future.wait(_pending.toList());
      if (!ref.mounted) return;
      final who = _who;
      final seen = await ref.read(shopRepositoryProvider).recentlyViewed();
      final ids = await ref.read(tasteRepositoryProvider).feed(seen);
      if (!ref.mounted || who != _who) return;
      state = ids;
      await (await SharedPreferences.getInstance()).setStringList(_key, [who, ...ids]);
    } catch (_) {
      // Hors connexion : le dernier ordre connu reste.
    }
  }

  /// Article ou catégorie ouverts ; une erreur est sans conséquence.
  void log({String? productId, String? categoryId}) {
    _dirty = true;
    if (ref.read(currentUserIdProvider) == null || ref.read(isGuestProvider)) return;
    late final Future<void> f;
    f = Future(() => ref.read(tasteRepositoryProvider).log(productId: productId, categoryId: categoryId))
        .catchError((_) {})
        .whenComplete(() => _pending.remove(f));
    _pending.add(f);
  }

  /// Onglet rouvert : nouvel ordre s'il y a eu des gestes depuis.
  void refreshIfNeeded() {
    if (_dirty) unawaited(refresh());
  }
}

final feedProvider = NotifierProvider<FeedNotifier, List<String>>(FeedNotifier.new);

/// [products] dans l'ordre de [feed] ; ceux qui n'y sont pas suivent, dans leur ordre d'origine.
List<ShopProduct> orderByFeed(List<ShopProduct> products, List<String> feed) {
  if (feed.isEmpty) return products;
  final byId = {for (final p in products) p.id: p};
  return [for (final id in feed) ?byId.remove(id), ...byId.values];
}
