import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/personalization/data/creation_store.dart';
import 'package:burkibuy/features/personalization/data/creations_repository.dart';
import 'package:burkibuy/features/personalization/data/imports_repository.dart';
import 'package:burkibuy/features/personalization/presentation/creations_providers.dart';
import 'package:burkibuy/features/pricing/data/quote_repository.dart';
import 'package:burkibuy/features/pricing/presentation/quote_widgets.dart';

/// Serveur de créations en mémoire : même règle de révision que `save_creation`.
class FakeCreationsRepository implements CreationsRepository {
  final Map<String, ({int revision, LocalCreation c, int versions})> server = {};
  bool offline = false;
  int saves = 0;

  /// Créations dont l'article a été supprimé du catalogue par l'équipe.
  final Set<String> withdrawn = {};

  /// Simule une modification faite sur un autre appareil.
  void editElsewhere(String id, {required String title, required Map<String, dynamic> document}) {
    final s = server[id]!;
    server[id] = (
      revision: s.revision + 1,
      c: s.c.copyWith(title: title, document: document, updatedAt: DateTime.now().toUtc()),
      versions: s.versions,
    );
  }

  @override
  Future<SaveResult> save(LocalCreation c, {bool newVersion = false}) async {
    if (offline) throw const CreationOffline();
    saves++;
    if (withdrawn.contains(c.id)) {
      throw const CreationRejected('Cet article a été retiré du catalogue : la création ne peut plus être modifiée.');
    }
    final s = server[c.id];
    if (s != null && s.revision != c.baseRevision) {
      return Conflict(
        ServerCopy(revision: s.revision, title: s.c.title, document: s.c.document, updatedAt: s.c.updatedAt),
      );
    }
    final revision = (s?.revision ?? 0) + 1;
    final versions = (s?.versions ?? 0) + (newVersion ? 1 : 0);
    server[c.id] = (revision: revision, c: c, versions: versions);
    return Saved(revision, newVersion ? versions : null);
  }

  @override
  Future<List<ServerCreation>> list() async {
    if (offline) throw const CreationOffline();
    return [
      for (final MapEntry(:key, :value) in server.entries)
        ServerCreation(
          id: key,
          productId: value.c.productId,
          variantId: value.c.variantId,
          productName: value.c.productName,
          title: value.c.title,
          document: value.c.document,
          revision: value.revision,
          updatedAt: value.c.updatedAt,
          lastVersionNo: value.versions == 0 ? null : value.versions,
          withdrawn: withdrawn.contains(key),
        ),
    ];
  }

  @override
  Future<void> delete(String id) async {
    if (offline) throw const CreationOffline();
    server.remove(id);
  }

  @override
  Future<List<ImportedAsset>> assets(List<String> ids) async => const [];

  @override
  Future<Uint8List> previewBytes(ImportedAsset asset) => throw const CreationOffline();
}

/// Stockage du téléphone dans un dossier temporaire (supprimé à la fin du test).
CreationStore tempStore() {
  final dir = Directory.systemTemp.createTempSync('burkibuy_creations_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return CreationStore(root: () async => dir);
}

List<Override> creationOverrides(CreationStore store, FakeCreationsRepository repo) => [
  creationStoreProvider.overrideWithValue(store),
  creationsRepositoryProvider.overrideWithValue(repo),
  quoteRepositoryProvider.overrideWithValue(_NoPrices()),
];

/// Prix indisponibles dans les tests de l'atelier (le devis a ses propres tests).
class _NoPrices implements QuoteRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<Quote>.error(const CatalogFailure('Les prix ne sont pas encore disponibles.'));
}

/// Laisse aboutir les écritures de fichiers réelles lancées pendant un test de widget
/// (le temps simulé ne les fait pas avancer).
/// Arrêt anticipé dès que [until] est vrai.
Future<void> settleIo(WidgetTester tester, {int rounds = 100, bool Function()? until}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    if (until?.call() ?? false) return;
  }
}
