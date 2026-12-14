import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'creation_store.dart';
import 'imports_repository.dart';

/// Création côté serveur (liste « Mes créations »).
class ServerCreation {
  const ServerCreation({
    required this.id,
    required this.productId,
    required this.variantId,
    required this.productName,
    required this.title,
    required this.document,
    required this.revision,
    required this.updatedAt,
    this.lastVersionNo,
    this.withdrawn = false,
    this.templateVersionId,
  });

  factory ServerCreation.fromJson(Map<String, dynamic> j) {
    final versions = (j['creation_versions'] as List?) ?? const [];
    final nos = versions.map((v) => ((v as Map)['version_no'] as num).toInt());
    final document = Map<String, dynamic>.from(j['document'] as Map);
    return ServerCreation(
      id: j['id'] as String,
      // Article retiré : produit et variante relus dans le document (instantané).
      productId: j['product_id'] as String? ?? document['product_id'] as String,
      variantId: j['variant_id'] as String? ?? document['variant_id'] as String,
      withdrawn: j['product_id'] == null || j['variant_id'] == null,
      templateVersionId: j['template_version_id'] as String?,
      productName: (j['products'] as Map?)?['name'] as String?,
      title: j['title'] as String,
      document: document,
      revision: (j['revision'] as num).toInt(),
      updatedAt: DateTime.parse(j['updated_at'] as String),
      lastVersionNo: nos.isEmpty ? null : nos.reduce((a, b) => a > b ? a : b),
    );
  }

  final String id;
  final String productId;
  final String variantId;
  final String? productName;
  final String title;
  final Map<String, dynamic> document;
  final int revision;
  final DateTime updatedAt;
  final int? lastVersionNo;
  final bool withdrawn;
  final String? templateVersionId;
}

/// Réponse de `save_creation`.
sealed class SaveResult {
  const SaveResult();
}

class Saved extends SaveResult {
  const Saved(this.revision, this.versionNo);
  final int revision;
  final int? versionNo;
}

class Conflict extends SaveResult {
  const Conflict(this.server);
  final ServerCopy server;
}

/// Refus du serveur (message affichable) ; distinct d'une absence de réseau.
class CreationRejected implements Exception {
  const CreationRejected(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Pas de réseau ou serveur injoignable : le brouillon reste sur le téléphone.
class CreationOffline implements Exception {
  const CreationOffline();
}

class CreationsRepository {
  CreationsRepository(this._client);
  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (e.code == '22023' || e.code == 'P0002' || e.code == '42501') throw CreationRejected(e.message);
      throw const CreationOffline();
    } on CreationRejected {
      rethrow;
    } catch (_) {
      throw const CreationOffline();
    }
  }

  Future<SaveResult> save(LocalCreation c, {bool newVersion = false}) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'save_creation',
      params: {
        'p_id': c.id,
        'p_product_id': c.productId,
        'p_variant_id': c.variantId,
        'p_title': c.title,
        'p_document': c.document,
        'p_base_revision': c.baseRevision,
        'p_new_version': newVersion,
        'p_template_version_id': c.templateVersionId,
      },
    );
    if (r['status'] == 'conflict') return Conflict(ServerCopy.fromJson(r));
    return Saved((r['revision'] as num).toInt(), (r['version_no'] as num?)?.toInt());
  });

  Future<List<ServerCreation>> list() => _guard(() async {
    final rows = await _client
        .from('creations')
        .select(
          'id, product_id, variant_id, template_version_id, title, document, revision, updated_at, products(name), '
          'creation_versions(version_no)',
        )
        .order('updated_at', ascending: false);
    return [for (final r in rows) ServerCreation.fromJson(r)];
  });

  Future<void> delete(String id) => _guard(() async {
    await _client.from('creations').delete().eq('id', id);
  });

  /// Imports référencés par une création (ouverture sur un autre appareil).
  Future<List<ImportedAsset>> assets(List<String> ids) => _guard(() async {
    if (ids.isEmpty) return const <ImportedAsset>[];
    final rows = await _client.from('assets').select('id, width_px, height_px, mime, preview_path').inFilter('id', ids);
    return [for (final r in rows) ImportedAsset.fromJson(r)];
  });

  Future<Uint8List> previewBytes(ImportedAsset asset) =>
      _guard(() => _client.storage.from(ImportsRepository.bucket).download(asset.previewPath));
}
