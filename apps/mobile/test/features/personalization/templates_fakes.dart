import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/personalization/data/templates_repository.dart';

const tplProduct = 'p-ts';
const tplZone = '40000000-0000-4000-8000-000000000001';

/// Document de modèle : drapeau figé et prénom modifiable (zone poitrine 280 × 360 mm).
Map<String, dynamic> templateDoc({String variantId = 'v1', String name = 'Prénom'}) => engine.CreationDocument(
  productId: tplProduct,
  variantId: variantId,
  zones: [
    engine.ZoneDesign(
      zoneId: tplZone,
      zoneCode: 'poitrine',
      widthMm: 280,
      heightMm: 360,
      safeMarginMm: 10,
      elements: [
        const engine.ShapeElement(
          id: 'flag',
          box: engine.Box(x: 0.5, y: 0.3, w: 0.5, h: 0.2),
          fill: '#EF4444',
          editable: false,
        ),
        engine.TextElement(
          id: 'name',
          box: const engine.Box(x: 0.5, y: 0.6, w: 0.5, h: 0.1),
          text: name,
          fontFamily: 'Poppins',
          fontSizeMm: 30,
        ),
      ],
    ),
  ],
).toJson();

DesignTemplate fakeTemplate({
  String id = 't1',
  String name = 'Drapeau et prénom',
  bool customizable = true,
  String? collectionId = 'col1',
  PublicationStatus status = PublicationStatus.published,
  bool published = true,
  Map<String, dynamic>? draft,
}) => DesignTemplate(
  id: id,
  productId: tplProduct,
  code: templateCode(name),
  name: name,
  collectionId: collectionId,
  customizable: customizable,
  status: status,
  productName: 'T-shirt unisexe',
  current: published ? TemplateVersion(id: 'tv-$id', versionNo: 1, document: templateDoc()) : null,
  draftDocument: draft,
);

/// Serveur des modèles en mémoire.
class FakeTemplatesRepository implements TemplatesRepository {
  FakeTemplatesRepository({List<TemplateCollection>? collections, List<DesignTemplate>? templates})
    : collections =
          collections ??
          [const TemplateCollection(id: 'col1', name: 'Africa Style', status: PublicationStatus.published)],
      templates = templates ?? [fakeTemplate()];

  final List<TemplateCollection> collections;
  final List<DesignTemplate> templates;
  final Map<String, Map<String, dynamic>> drafts = {};
  final List<String> published = [];
  int _n = 0;

  @override
  Future<TemplateCatalog> publicCatalog() async => TemplateCatalog(
    collections: collections.where((c) => c.status == PublicationStatus.published).toList(),
    templates: templates.where((t) => t.status == PublicationStatus.published && t.current != null).toList(),
  );

  @override
  Future<List<TemplateCollection>> allCollections() async => collections;

  @override
  Future<void> saveCollection({
    String? id,
    required String name,
    String? description,
    required PublicationStatus status,
    int position = 0,
  }) async {
    final c = TemplateCollection(id: id ?? 'col${++_n}', name: name, description: description, status: status);
    collections
      ..removeWhere((x) => x.id == c.id)
      ..add(c);
  }

  @override
  Future<void> deleteCollection(String id) async => collections.removeWhere((c) => c.id == id);

  @override
  Future<List<DesignTemplate>> allTemplates() async => templates;

  @override
  Future<DesignTemplate> template(String id) async {
    final t = templates.firstWhere((t) => t.id == id);
    return DesignTemplate(
      id: t.id,
      productId: t.productId,
      code: t.code,
      name: t.name,
      collectionId: t.collectionId,
      customizable: t.customizable,
      status: t.status,
      productName: t.productName,
      current: t.current,
      draftDocument: drafts[id] ?? t.draftDocument,
    );
  }

  @override
  Future<String> createTemplate({
    required String productId,
    required String name,
    String? collectionId,
    String? description,
    bool customizable = true,
  }) async {
    final id = 'new${++_n}';
    templates.add(
      DesignTemplate(
        id: id,
        productId: productId,
        code: templateCode(name),
        name: name,
        collectionId: collectionId,
        customizable: customizable,
      ),
    );
    return id;
  }

  @override
  Future<void> updateTemplate(
    String id, {
    required String name,
    String? collectionId,
    String? description,
    required bool customizable,
  }) async {}

  @override
  Future<String?> firstVariantId(String productId) async => 'v1';

  @override
  Future<void> saveDraft(String id, Map<String, dynamic> document) async => drafts[id] = document;

  @override
  Future<int> publish(String id) async {
    published.add(id);
    return published.where((p) => p == id).length;
  }

  @override
  Future<void> setStatus(String id, PublicationStatus status) async {}

  @override
  Future<bool> delete(String id) async {
    final before = templates.length;
    templates.removeWhere((t) => t.id == id && t.current == null);
    return templates.length < before;
  }
}
