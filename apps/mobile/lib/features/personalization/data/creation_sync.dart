import 'creation_store.dart';
import 'creations_repository.dart';
import 'imports_repository.dart' show newAssetId;

/// Choix du client quand une création a été modifiée sur un autre appareil.
enum ConflictChoice {
  /// La version de ce téléphone remplace celle du serveur.
  keepMine,

  /// La version du serveur remplace celle du téléphone.
  keepTheirs,

  /// Les deux sont gardées : celle du téléphone devient une copie.
  keepBoth,
}

/// Synchronisation des brouillons (rapport de phase 1 §6.5) : chaque modification est
/// d'abord écrite sur le téléphone, puis envoyée avec la révision sur laquelle elle
/// s'appuie. Le serveur n'écrase jamais une révision plus récente : conflit, le client
/// choisit. Sans réseau, rien n'est perdu : l'envoi reprend plus tard.
class CreationSync {
  CreationSync(this.store, this.repository, {String Function()? newId}) : _newId = newId ?? newAssetId;

  final CreationStore store;
  final CreationsRepository repository;
  final String Function() _newId;

  /// Écrit le brouillon sur le téléphone (toujours possible, même sans réseau).
  Future<LocalCreation> saveLocal(LocalCreation c) async {
    final next = c.state == SyncState.conflict ? c : c.copyWith(state: SyncState.pending);
    await store.write(next);
    return next;
  }

  /// Envoie le brouillon. Sans réseau : reste « en attente » ([CreationOffline] levée si
  /// [newVersion], pour que l'écran le dise). En conflit : rien n'est envoyé.
  Future<LocalCreation> push(String id, {bool newVersion = false}) async {
    final sent = await store.read(id);
    if (sent == null) throw StateError('Création absente du téléphone.');
    if (sent.state == SyncState.conflict || sent.withdrawn) return sent;
    if (sent.state == SyncState.synced && !newVersion) return sent;
    final SaveResult result;
    try {
      result = await repository.save(sent, newVersion: newVersion);
    } on CreationOffline {
      if (newVersion) rethrow;
      return sent;
    }
    // Le client a pu continuer à modifier pendant l'envoi : on ne perd pas ces changements.
    final now = await store.read(id) ?? sent;
    final changedMeanwhile = now.updatedAt.isAfter(sent.updatedAt);
    final next = switch (result) {
      Saved(:final revision, :final versionNo) => now.copyWith(
        baseRevision: revision,
        state: changedMeanwhile ? SyncState.pending : SyncState.synced,
        lastVersionNo: versionNo,
      ),
      Conflict(:final server) => now.copyWith(state: SyncState.conflict, serverCopy: () => server),
    };
    await store.write(next);
    return next;
  }

  /// Envoie tout ce qui attend (erreurs ignorées : nouvel essai au prochain passage).
  Future<void> pushPending() async {
    for (final c in await store.list()) {
      if (c.state != SyncState.pending) continue;
      try {
        await push(c.id);
      } on CreationRejected {
        // Refus durable (produit retiré…) : la création reste sur le téléphone.
      } on CreationOffline {
        return;
      }
    }
  }

  /// Rapproche le téléphone et le serveur, puis envoie ce qui attend. Sans réseau :
  /// la liste du téléphone.
  Future<List<LocalCreation>> refresh() async {
    try {
      final server = await repository.list();
      final ids = {for (final s in server) s.id};
      for (final s in server) {
        final local = await store.read(s.id);
        if (s.withdrawn && local != null) {
          // Article retiré : plus rien à envoyer, la création reste consultable.
          if (!local.withdrawn) {
            await store.write(local.copyWith(withdrawn: true, state: SyncState.synced, serverCopy: () => null));
          }
          continue;
        }
        if (local == null || (local.state == SyncState.synced && s.revision > local.baseRevision)) {
          await store.write(
            LocalCreation(
              id: s.id,
              productId: s.productId,
              variantId: s.variantId,
              productName: s.productName,
              title: s.title,
              document: s.document,
              updatedAt: s.updatedAt,
              baseRevision: s.revision,
              state: SyncState.synced,
              lastVersionNo: s.lastVersionNo,
              withdrawn: s.withdrawn,
              templateVersionId: s.templateVersionId,
            ),
          );
        } else if (local.productName == null && s.productName != null) {
          await store.write(local.copyWith(productName: s.productName));
        }
      }
      // Déjà synchronisée mais absente du serveur : supprimée depuis un autre appareil.
      for (final local in await store.list()) {
        if (!local.neverSynced && local.state == SyncState.synced && !ids.contains(local.id)) {
          await store.delete(local.id);
        }
      }
      await pushPending();
    } on CreationOffline {
      // Hors connexion : on affiche ce que le téléphone connaît.
    }
    return store.list();
  }

  Future<LocalCreation> resolve(String id, ConflictChoice choice) async {
    final c = await store.read(id);
    final server = c?.serverCopy;
    if (c == null || server == null) throw StateError('Aucun conflit à résoudre.');
    LocalCreation theirs() => c.copyWith(
      title: server.title,
      document: server.document,
      updatedAt: server.updatedAt,
      baseRevision: server.revision,
      state: SyncState.synced,
      serverCopy: () => null,
    );
    switch (choice) {
      case ConflictChoice.keepMine:
        await store.write(
          c.copyWith(
            baseRevision: server.revision,
            state: SyncState.pending,
            updatedAt: DateTime.now(),
            serverCopy: () => null,
          ),
        );
        return _tryPush(id);
      case ConflictChoice.keepTheirs:
        final next = theirs();
        await store.write(next);
        return next;
      case ConflictChoice.keepBoth:
        final copy = await _copyOf(c, title: _copyTitle(c.title));
        await store.write(theirs());
        return _tryPush(copy.id);
    }
  }

  /// Copie indépendante (nouvelle création, jamais envoyée).
  Future<LocalCreation> duplicate(String id) async {
    final c = await store.read(id);
    if (c == null) throw StateError('Création absente du téléphone.');
    final copy = await _copyOf(c, title: _copyTitle(c.title));
    return _tryPush(copy.id);
  }

  Future<LocalCreation> rename(String id, String title) async {
    final c = await store.read(id);
    if (c == null) throw StateError('Création absente du téléphone.');
    await saveLocal(c.copyWith(title: title.trim(), updatedAt: DateTime.now()));
    return _tryPush(id);
  }

  /// Suppression : sur le serveur d'abord si la création y est (réseau nécessaire).
  Future<void> delete(String id) async {
    final c = await store.read(id);
    if (c == null) return;
    if (!c.neverSynced) await repository.delete(id);
    await store.delete(id);
  }

  Future<LocalCreation> _copyOf(LocalCreation c, {required String title}) async {
    final copy = LocalCreation(
      id: _newId(),
      productId: c.productId,
      variantId: c.variantId,
      productName: c.productName,
      title: title,
      document: c.document,
      updatedAt: DateTime.now(),
      templateVersionId: c.templateVersionId,
    );
    await store.write(copy);
    return copy;
  }

  Future<LocalCreation> _tryPush(String id) async {
    try {
      return await push(id);
    } on CreationRejected {
      return (await store.read(id))!;
    }
  }

  static String _copyTitle(String title) {
    final t = '$title (copie)';
    return t.length <= 80 ? t : '${title.substring(0, 80 - 8)} (copie)';
  }
}
