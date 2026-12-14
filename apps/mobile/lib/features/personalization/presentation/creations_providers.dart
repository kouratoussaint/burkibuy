import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../core/supabase/providers.dart';
import '../data/creation_store.dart';
import '../data/creation_sync.dart';
import '../data/creations_repository.dart';

final creationStoreProvider = Provider<CreationStore>((ref) => CreationStore());

final creationsRepositoryProvider = Provider<CreationsRepository>(
  (ref) => CreationsRepository(ref.watch(supabaseClientProvider)),
);

final creationSyncProvider = Provider<CreationSync>(
  (ref) => CreationSync(ref.watch(creationStoreProvider), ref.watch(creationsRepositoryProvider)),
);

/// « Mes créations » : d'abord ce que le téléphone connaît (immédiat, hors ligne), puis
/// rapprochement avec le serveur et envoi de ce qui attend.
final myCreationsProvider = AsyncNotifierProvider<MyCreations, List<LocalCreation>>(MyCreations.new);

class MyCreations extends AsyncNotifier<List<LocalCreation>> {
  CreationSync get _sync => ref.read(creationSyncProvider);

  @override
  Future<List<LocalCreation>> build() async {
    final sync = ref.watch(creationSyncProvider);
    final local = await sync.store.list();
    Future.microtask(() async {
      try {
        final all = await sync.refresh();
        if (ref.mounted) state = AsyncData(all);
      } catch (_) {
        // Liste du téléphone conservée ; nouvel essai en tirant vers le bas.
      }
    });
    return local;
  }

  Future<void> reload() async {
    final all = await _sync.refresh();
    if (ref.mounted) state = AsyncData(all);
  }

  Future<void> _after(Future<void> Function() op) async {
    await op();
    final all = await _sync.store.list();
    if (ref.mounted) state = AsyncData(all);
  }

  Future<void> rename(String id, String title) => _after(() => _sync.rename(id, title));
  Future<void> duplicate(String id) => _after(() => _sync.duplicate(id));
  Future<void> delete(String id) => _after(() => _sync.delete(id));
  Future<void> resolve(String id, ConflictChoice choice) => _after(() => _sync.resolve(id, choice));
}

/// Copie allégée d'un import gardée sur le téléphone (vignettes) ; null si absente.
final localPreviewProvider = FutureProvider.autoDispose.family<ui.Image?, String>((ref, assetId) async {
  final cached = await ref.watch(creationStoreProvider).readPreview(assetId);
  if (cached == null) return null;
  final codec = await ui.instantiateImageCodec(cached.bytes, targetWidth: 400);
  try {
    final image = (await codec.getNextFrame()).image;
    ref.onDispose(image.dispose);
    return image;
  } finally {
    codec.dispose();
  }
});

/// Document lisible (migré vers la version courante) ou null si l'application est trop ancienne.
engine.CreationDocument? parseDocument(Map<String, dynamic> json) {
  try {
    return engine.CreationDocument.fromJson(engine.migrateDocument(json));
  } catch (_) {
    return null;
  }
}
