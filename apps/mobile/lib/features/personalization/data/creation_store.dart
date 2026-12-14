import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// État de synchronisation d'une création enregistrée sur le téléphone.
enum SyncState {
  /// Identique au serveur.
  synced,

  /// Modifications pas encore envoyées (hors connexion, envoi en attente ou échoué).
  pending,

  /// Le serveur porte une révision plus récente (autre appareil) : le client choisit.
  conflict,
}

/// Version du serveur gardée lors d'un conflit, en attendant le choix du client.
class ServerCopy {
  const ServerCopy({required this.revision, required this.title, required this.document, required this.updatedAt});

  factory ServerCopy.fromJson(Map<String, dynamic> j) => ServerCopy(
    revision: (j['revision'] as num).toInt(),
    title: j['title'] as String,
    document: Map<String, dynamic>.from(j['document'] as Map),
    updatedAt: DateTime.parse(j['updated_at'] as String),
  );

  final int revision;
  final String title;
  final Map<String, dynamic> document;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'revision': revision,
    'title': title,
    'document': document,
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };
}

/// Création telle qu'elle est gardée sur le téléphone (rapport de phase 1 §6.5) :
/// document JSON (ADR-003), révision du serveur sur laquelle il s'appuie, état.
class LocalCreation {
  const LocalCreation({
    required this.id,
    required this.productId,
    required this.variantId,
    required this.title,
    required this.document,
    required this.updatedAt,
    this.productName,
    this.baseRevision = 0,
    this.state = SyncState.pending,
    this.lastVersionNo,
    this.serverCopy,
    this.withdrawn = false,
    this.templateVersionId,
  });

  factory LocalCreation.fromJson(Map<String, dynamic> j) => LocalCreation(
    id: j['id'] as String,
    productId: j['product_id'] as String,
    variantId: j['variant_id'] as String,
    productName: j['product_name'] as String?,
    title: j['title'] as String,
    document: Map<String, dynamic>.from(j['document'] as Map),
    updatedAt: DateTime.parse(j['updated_at'] as String),
    baseRevision: (j['base_revision'] as num?)?.toInt() ?? 0,
    state: SyncState.values.byName(j['state'] as String? ?? 'pending'),
    lastVersionNo: (j['last_version_no'] as num?)?.toInt(),
    serverCopy: j['server_copy'] == null
        ? null
        : ServerCopy.fromJson(Map<String, dynamic>.from(j['server_copy'] as Map)),
    withdrawn: j['withdrawn'] as bool? ?? false,
    templateVersionId: j['template_version_id'] as String?,
  );

  final String id;
  final String productId;
  final String variantId;
  final String? productName;
  final String title;
  final Map<String, dynamic> document;
  final DateTime updatedAt;

  /// Révision du serveur sur laquelle s'appuie ce document (0 : jamais envoyé).
  final int baseRevision;
  final SyncState state;

  /// Dernière version enregistrée (« Enregistrer »), si connue.
  final int? lastVersionNo;
  final ServerCopy? serverCopy;

  /// Article (produit ou variante) supprimé du catalogue par l'équipe : la création reste
  /// consultable et supprimable, mais ne se modifie plus (décision du 14/12/2026).
  final bool withdrawn;

  /// Version du modèle dont la création est issue (null : création libre). Fixée à la
  /// création ; le serveur vérifie que ses éléments figés restent intacts.
  final String? templateVersionId;

  bool get neverSynced => baseRevision == 0;

  LocalCreation copyWith({
    String? title,
    Map<String, dynamic>? document,
    DateTime? updatedAt,
    String? productName,
    int? baseRevision,
    SyncState? state,
    int? lastVersionNo,
    ServerCopy? Function()? serverCopy,
    bool? withdrawn,
  }) => LocalCreation(
    id: id,
    productId: productId,
    variantId: variantId,
    productName: productName ?? this.productName,
    title: title ?? this.title,
    document: document ?? this.document,
    updatedAt: updatedAt ?? this.updatedAt,
    baseRevision: baseRevision ?? this.baseRevision,
    state: state ?? this.state,
    lastVersionNo: lastVersionNo ?? this.lastVersionNo,
    serverCopy: serverCopy == null ? this.serverCopy : serverCopy(),
    withdrawn: withdrawn ?? this.withdrawn,
    templateVersionId: templateVersionId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'product_id': productId,
    'variant_id': variantId,
    'product_name': productName,
    'title': title,
    'document': document,
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'base_revision': baseRevision,
    'state': state.name,
    'last_version_no': lastVersionNo,
    'server_copy': serverCopy?.toJson(),
    'withdrawn': withdrawn,
    'template_version_id': templateVersionId,
  };
}

/// Brouillons sur le téléphone : un fichier JSON par création, écrit de façon atomique
/// (fichier temporaire puis renommage) pour survivre à une fermeture forcée en pleine
/// écriture. Copies allégées des images importées gardées à côté (ouverture hors ligne).
///
/// Choix du lot 4.5 : fichiers plutôt que SQLite/drift (ADR-006, encore « Proposé ») —
/// quelques documents par client, lus en entier ; aucune requête n'en a besoin.
class CreationStore {
  CreationStore({Future<Directory> Function()? root}) : _rootFn = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _rootFn;
  Directory? _dir;

  Future<Directory> _creations() async {
    final dir = _dir ??= Directory('${(await _rootFn()).path}/creations');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _assets() async {
    final dir = Directory('${(await _creations()).path}/apercus');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static final _safeId = RegExp(r'^[0-9a-f-]{36}$');

  File _file(Directory dir, String id) {
    if (!_safeId.hasMatch(id)) throw ArgumentError('Identifiant invalide : $id');
    return File('${dir.path}/$id.json');
  }

  Future<void> _writeAtomic(File file, List<int> bytes) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }

  Future<void> write(LocalCreation c) async =>
      _writeAtomic(_file(await _creations(), c.id), utf8.encode(jsonEncode(c.toJson())));

  Future<LocalCreation?> read(String id) async {
    final f = _file(await _creations(), id);
    if (!await f.exists()) return null;
    try {
      return LocalCreation.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null; // fichier illisible : ignoré plutôt que de bloquer la liste
    }
  }

  /// Toutes les créations du téléphone, la plus récente d'abord.
  Future<List<LocalCreation>> list() async {
    final dir = await _creations();
    final out = <LocalCreation>[];
    await for (final e in dir.list()) {
      if (e is! File || !e.path.endsWith('.json')) continue;
      try {
        out.add(LocalCreation.fromJson(jsonDecode(await e.readAsString()) as Map<String, dynamic>));
      } catch (_) {}
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  Future<void> delete(String id) async {
    final f = _file(await _creations(), id);
    if (await f.exists()) await f.delete();
  }

  /// Copie allégée d'un import et dimensions de son original, gardées pour ouvrir une
  /// création sans réseau.
  Future<void> writePreview(String assetId, Uint8List bytes, {required int widthPx, required int heightPx}) async {
    if (!_safeId.hasMatch(assetId)) return;
    final dir = await _assets();
    await _writeAtomic(File('${dir.path}/$assetId'), bytes);
    await _writeAtomic(
      File('${dir.path}/$assetId.json'),
      utf8.encode(jsonEncode({'width_px': widthPx, 'height_px': heightPx})),
    );
  }

  Future<({Uint8List bytes, int widthPx, int heightPx})?> readPreview(String assetId) async {
    if (!_safeId.hasMatch(assetId)) return null;
    final dir = await _assets();
    final f = File('${dir.path}/$assetId'), meta = File('${dir.path}/$assetId.json');
    if (!await f.exists() || !await meta.exists()) return null;
    try {
      final m = jsonDecode(await meta.readAsString()) as Map<String, dynamic>;
      return (
        bytes: await f.readAsBytes(),
        widthPx: (m['width_px'] as num).toInt(),
        heightPx: (m['height_px'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}
