import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/domain/catalog_helpers.dart' show PublicationStatus;

/// Collection de modèles (« Nos collections », maquette planche 06).
class TemplateCollection {
  const TemplateCollection({
    required this.id,
    required this.name,
    this.description,
    this.position = 0,
    this.status = PublicationStatus.draft,
  });

  factory TemplateCollection.fromJson(Map<String, dynamic> j) => TemplateCollection(
    id: j['id'] as String,
    name: j['name'] as String,
    description: j['description'] as String?,
    position: (j['position'] as num?)?.toInt() ?? 0,
    status: PublicationStatus.values.byName(j['status'] as String? ?? 'published'),
  );

  final String id;
  final String name;
  final String? description;
  final int position;
  final PublicationStatus status;
}

/// Version publiée d'un modèle (immuable).
class TemplateVersion {
  const TemplateVersion({required this.id, required this.versionNo, required this.document});

  factory TemplateVersion.fromJson(Map<String, dynamic> j) => TemplateVersion(
    id: j['id'] as String,
    versionNo: (j['version_no'] as num).toInt(),
    document: Map<String, dynamic>.from(j['document'] as Map),
  );

  final String id;
  final int versionNo;
  final Map<String, dynamic> document;
}

/// Modèle prédéfini (Lot 07 §5). [customizable] : décision D12.
class DesignTemplate {
  const DesignTemplate({
    required this.id,
    required this.productId,
    required this.code,
    required this.name,
    this.collectionId,
    this.description,
    this.customizable = true,
    this.status = PublicationStatus.draft,
    this.position = 0,
    this.productName,
    this.current,
    this.draftDocument,
  });

  factory DesignTemplate.fromJson(Map<String, dynamic> j) => DesignTemplate(
    id: j['id'] as String,
    productId: j['product_id'] as String,
    code: j['code'] as String,
    name: j['name'] as String,
    collectionId: j['collection_id'] as String?,
    description: j['description'] as String?,
    customizable: j['customizable'] as bool? ?? true,
    status: PublicationStatus.values.byName(j['status'] as String? ?? 'published'),
    position: (j['position'] as num?)?.toInt() ?? 0,
    productName: (j['products'] as Map?)?['name'] as String?,
    current: j['current'] == null ? null : TemplateVersion.fromJson(Map<String, dynamic>.from(j['current'] as Map)),
    draftDocument: j['draft_document'] == null ? null : Map<String, dynamic>.from(j['draft_document'] as Map),
  );

  final String id;
  final String productId;
  final String code;
  final String name;
  final String? collectionId;
  final String? description;
  final bool customizable;
  final PublicationStatus status;
  final int position;
  final String? productName;

  /// Version publiée en cours (ce que voient les clients).
  final TemplateVersion? current;

  /// Travail en cours de l'équipe (admin uniquement).
  final Map<String, dynamic>? draftDocument;
}

/// Ce que voient les clients : collections publiées et leurs modèles.
class TemplateCatalog {
  const TemplateCatalog({required this.collections, required this.templates});

  final List<TemplateCollection> collections;
  final List<DesignTemplate> templates;

  List<DesignTemplate> of(String? collectionId) => templates.where((t) => t.collectionId == collectionId).toList();

  /// Collections non vides, dans l'ordre de l'équipe.
  List<TemplateCollection> get visibleCollections =>
      collections.where((c) => templates.any((t) => t.collectionId == c.id)).toList();

  DesignTemplate? byId(String id) => templates.where((t) => t.id == id).firstOrNull;
}

class TemplateFailure implements Exception {
  const TemplateFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Code d'un modèle d'après son nom : « Drapeau & prénom » → « drapeau-prenom ».
String templateCode(String name) {
  const accents = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'î': 'i', 'ï': 'i', //
    'ô': 'o', 'ö': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c', 'œ': 'oe', 'æ': 'ae',
  };
  final lower = name.toLowerCase().split('').map((c) => accents[c] ?? c).join();
  final slug = lower.replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  final cut = slug.length > 60 ? slug.substring(0, 60).replaceAll(RegExp(r'-+$'), '') : slug;
  return cut.length < 2 ? 'modele-$cut'.replaceAll(RegExp(r'-+$'), '') : cut;
}

class TemplatesRepository {
  TemplatesRepository(this._client);
  final SupabaseClient _client;

  static const _select =
      'id, collection_id, product_id, code, name, description, customizable, status, position, '
      'products(name), current:template_versions!templates_current_version_fk(id, version_no, document)';

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      throw TemplateFailure(switch (e.code) {
        '23505' => 'Ce nom ou ce code est déjà utilisé.',
        '42501' => e.message.contains('Permission') ? e.message : 'Action non autorisée.',
        '22023' || 'P0002' => e.message,
        _ => 'Opération impossible. Réessayez.',
      });
    } on TemplateFailure {
      rethrow;
    } catch (_) {
      throw const TemplateFailure('Connexion impossible : vérifiez votre réseau.');
    }
  }

  // --- Clients ---------------------------------------------------------------------------
  /// Collections publiées et modèles visibles (le serveur filtre : RLS).
  Future<TemplateCatalog> publicCatalog() => _guard(() async {
    final cols = await _client
        .from('template_collections')
        .select('id, name, description, position, status')
        .eq('status', 'published')
        .order('position', ascending: true)
        .order('name', ascending: true);
    final tpls = await _client
        .from('templates')
        .select(_select)
        .eq('status', 'published')
        .order('position', ascending: true)
        .order('name', ascending: true);
    return TemplateCatalog(
      collections: [for (final c in cols) TemplateCollection.fromJson(c)],
      templates: [
        for (final t in tpls)
          if (t['current'] != null) DesignTemplate.fromJson(t),
      ],
    );
  });

  // --- Équipe (templates.manage / templates.publish) -------------------------------------
  Future<List<TemplateCollection>> allCollections() => _guard(() async {
    final rows = await _client
        .from('template_collections')
        .select('id, name, description, position, status')
        .order('position', ascending: true)
        .order('name', ascending: true);
    return [for (final r in rows) TemplateCollection.fromJson(r)];
  });

  Future<void> saveCollection({
    String? id,
    required String name,
    String? description,
    required PublicationStatus status,
    int position = 0,
  }) => _guard(() async {
    final row = {
      'name': name.trim(),
      'description': (description?.trim().isEmpty ?? true) ? null : description!.trim(),
      'status': status.name,
      'position': position,
    };
    if (id == null) {
      await _client.from('template_collections').insert(row);
    } else {
      await _client.from('template_collections').update(row).eq('id', id);
    }
  });

  Future<void> deleteCollection(String id) =>
      _guard(() async => _client.from('template_collections').delete().eq('id', id));

  Future<List<DesignTemplate>> allTemplates() => _guard(() async {
    final rows = await _client
        .from('templates')
        .select('$_select, draft_document')
        .order('position', ascending: true)
        .order('name', ascending: true);
    return [for (final r in rows) DesignTemplate.fromJson(r)];
  });

  Future<DesignTemplate> template(String id) => _guard(() async {
    final row = await _client.from('templates').select('$_select, draft_document').eq('id', id).single();
    return DesignTemplate.fromJson(row);
  });

  Future<String> createTemplate({
    required String productId,
    required String name,
    String? collectionId,
    String? description,
    bool customizable = true,
  }) => _guard(() async {
    final row = await _client
        .from('templates')
        .insert({
          'product_id': productId,
          'name': name.trim(),
          'code': templateCode(name),
          'collection_id': collectionId,
          'description': (description?.trim().isEmpty ?? true) ? null : description!.trim(),
          'customizable': customizable,
        })
        .select('id')
        .single();
    return row['id'] as String;
  });

  Future<void> updateTemplate(
    String id, {
    required String name,
    String? collectionId,
    String? description,
    required bool customizable,
  }) => _guard(() async {
    await _client
        .from('templates')
        .update({
          'name': name.trim(),
          'collection_id': collectionId,
          'description': (description?.trim().isEmpty ?? true) ? null : description!.trim(),
          'customizable': customizable,
        })
        .eq('id', id);
  });

  /// Variante de référence du document d'un modèle (le client choisit la sienne ensuite).
  Future<String?> firstVariantId(String productId) => _guard(() async {
    final rows = await _client
        .from('product_variants')
        .select('id')
        .eq('product_id', productId)
        .isFilter('archived_at', null)
        .order('position', ascending: true)
        .limit(1);
    return rows.isEmpty ? null : rows.first['id'] as String;
  });

  Future<void> saveDraft(String id, Map<String, dynamic> document) =>
      _guard(() async => _client.from('templates').update({'draft_document': document}).eq('id', id));

  /// Nouvelle version immuable à partir du brouillon ; renvoie son numéro.
  Future<int> publish(String id) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('publish_template', params: {'p_template_id': id});
    return (r['version_no'] as num).toInt();
  });

  Future<void> setStatus(String id, PublicationStatus status) =>
      _guard(() async => _client.from('templates').update({'status': status.name}).eq('id', id));

  /// Seuls les modèles jamais publiés se suppriment (sinon : archiver).
  Future<bool> delete(String id) => _guard(() async {
    final rows = await _client.from('templates').delete().eq('id', id).select('id');
    return rows.isNotEmpty;
  });
}
