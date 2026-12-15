import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../cart/presentation/cart_page.dart';
import '../../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../catalog/presentation/shop/shop_providers.dart';
import '../../data/creation_store.dart';
import '../../data/creation_sync.dart';
import '../../data/creations_repository.dart';
import '../../data/imports_repository.dart';
import '../../data/zones_repository.dart';
import '../../domain/editor_fonts.dart';
import '../../domain/image_import_rules.dart';
import '../admin_zones_page.dart' show zonesRepositoryProvider;
import '../creations_providers.dart';
import '../../../../core/supabase/providers.dart' show myPermissionsProvider;
import '../../data/templates_repository.dart';
import '../templates_providers.dart';
import 'creation_session.dart';
import 'template_session.dart';
import 'crop_sheet.dart';
import 'design_canvas.dart';
import 'design_editor_controller.dart';
import 'editor_sheets.dart';
import 'image_import.dart';
import 'preview_page.dart';

/// Zones actives proposées pour une variante (lot 4.2) : le serveur ne renvoie au client que
/// les zones actives des produits publiés (RLS).
final editorZonesProvider = FutureProvider.autoDispose.family<List<PersonalizationZone>, (String, String)>(
  (ref, key) => ref.watch(zonesRepositoryProvider).activeZonesFor(key.$1, key.$2),
);

/// Ce que l'atelier ouvre : une nouvelle création (produit, variante) ou une création existante.
/// Ce que l'atelier ouvre : une nouvelle création (produit, variante, éventuellement d'après un
/// modèle), une création existante, ou un modèle conçu par l'équipe ([authorTemplateId]).
typedef EditorTarget = ({
  String? creationId,
  String? productId,
  String? variantId,
  String? productName,
  String? templateId,
  String? authorTemplateId,
});

/// Import déjà présent dans une création rouverte.
typedef LoadedAsset = ({String id, engine.AssetSize size, ui.Image? preview});

/// Tout ce qu'il faut pour ouvrir l'atelier.
class EditorSetup {
  const EditorSetup({
    required this.creation,
    required this.zones,
    this.document,
    this.assets = const [],
    this.authoring,
  });

  final LocalCreation creation;

  /// Modèle conçu par l'équipe (mode conception) ; null pour une création de client.
  final DesignTemplate? authoring;
  final List<EditorZone> zones;

  /// Document repris (null : nouvelle création).
  final engine.CreationDocument? document;
  final List<LoadedAsset> assets;
}

/// Refus d'ouverture, avec un message à afficher.
class EditorUnavailable implements Exception {
  const EditorUnavailable(this.message, {this.info = false});
  final String message;
  final bool info;
}

final editorSetupProvider = FutureProvider.autoDispose.family<EditorSetup, EditorTarget>((ref, t) async {
  if (t.authorTemplateId != null) return _authoringSetup(ref, t.authorTemplateId!);
  if (t.templateId != null) return _fromTemplateSetup(ref, t);
  final id = t.creationId;
  if (id == null) {
    final zones = await ref.watch(editorZonesProvider((t.productId!, t.variantId!)).future);
    if (zones.isEmpty) {
      throw const EditorUnavailable(
        'Ce produit n\'a pas encore de zone de personnalisation. Revenez bientôt !',
        info: true,
      );
    }
    final title = (t.productName ?? '').trim();
    return EditorSetup(
      creation: LocalCreation(
        id: newAssetId(),
        productId: t.productId!,
        variantId: t.variantId!,
        productName: title.isEmpty ? null : title,
        title: title.isEmpty ? 'Ma création' : (title.length > 80 ? title.substring(0, 80) : title),
        document: const {},
        updatedAt: DateTime.now(),
      ),
      zones: [for (final z in zones) EditorZone(zone: z)],
    );
  }

  // Création existante : d'abord le téléphone (hors ligne), sinon le serveur.
  final sync = ref.read(creationSyncProvider);
  var local = await sync.store.read(id);
  if (local == null) {
    await sync.refresh();
    local = await sync.store.read(id);
  }
  if (local == null) throw const EditorUnavailable('Création introuvable sur ce téléphone et sur votre compte.');
  if (local.withdrawn) {
    throw const EditorUnavailable(
      'Cet article a été retiré du catalogue : la création reste dans « Mes créations » mais ne peut plus être modifiée.',
      info: true,
    );
  }
  final doc = parseDocument(local.document);
  if (doc == null) {
    throw const EditorUnavailable(
      'Cette création a été faite avec une version plus récente : mettez à jour l\'application.',
    );
  }
  var current = const <PersonalizationZone>[];
  try {
    current = await ref.read(zonesRepositoryProvider).activeZonesFor(local.productId, local.variantId);
  } catch (_) {
    // Hors connexion : libellés tirés de l'instantané du document.
  }
  return EditorSetup(
    creation: local,
    document: doc,
    zones: [for (final z in doc.zones) EditorZone.forSnapshot(z, local.productId, current)],
    assets: await _loadAssets(ref, doc),
  );
});

/// Nouvelle création d'après un modèle publié (lot 4.6) : la version courante du modèle,
/// sur la variante choisie par le client. Les éléments figés le restent (moteur et serveur).
Future<EditorSetup> _fromTemplateSetup(Ref ref, EditorTarget t) async {
  final catalog = await ref.read(templateCatalogProvider.future);
  final template = catalog.byId(t.templateId!);
  final version = template?.current;
  if (template == null || version == null || template.productId != t.productId) {
    throw const EditorUnavailable('Ce modèle n\'est plus disponible.', info: true);
  }
  if (!template.customizable) {
    throw const EditorUnavailable('Ce modèle se commande tel quel : il n\'est pas personnalisable.', info: true);
  }
  final source = parseDocument(version.document);
  if (source == null) {
    throw const EditorUnavailable('Ce modèle demande une version plus récente : mettez à jour l\'application.');
  }
  final doc = engine.CreationDocument(
    productId: t.productId!,
    variantId: t.variantId!,
    zones: source.zones,
    templateVersionId: version.id,
  );
  var current = const <PersonalizationZone>[];
  try {
    current = await ref.read(zonesRepositoryProvider).activeZonesFor(t.productId!, t.variantId!);
  } catch (_) {}
  return EditorSetup(
    creation: LocalCreation(
      id: newAssetId(),
      productId: t.productId!,
      variantId: t.variantId!,
      productName: t.productName ?? template.productName,
      title: template.name,
      document: const {},
      updatedAt: DateTime.now(),
      templateVersionId: version.id,
    ),
    document: doc,
    zones: [for (final z in doc.zones) EditorZone.forSnapshot(z, t.productId!, current)],
  );
}

/// Conception d'un modèle par l'équipe : brouillon du modèle sur les zones actives communes
/// à toutes les variantes du produit (un modèle vaut pour toutes les couleurs et tailles).
Future<EditorSetup> _authoringSetup(Ref ref, String templateId) async {
  final repo = ref.read(templatesRepositoryProvider);
  final template = await repo.template(templateId);
  final all = await ref.read(zonesRepositoryProvider).zones(template.productId);
  final common = all.where((z) => z.status == ZoneStatus.active && z.variantId == null).toList();
  final draft = template.draftDocument == null ? null : parseDocument(template.draftDocument!);
  final variantId = draft?.variantId ?? await repo.firstVariantId(template.productId);
  if (variantId == null) {
    throw const EditorUnavailable('Ajoutez d\'abord une variante à ce produit dans le Catalogue.', info: true);
  }
  if (draft == null && common.isEmpty) {
    throw const EditorUnavailable(
      'Ce produit n\'a pas de zone active commune à toutes ses variantes : créez-en une dans « Zones ».',
      info: true,
    );
  }
  return EditorSetup(
    authoring: template,
    creation: LocalCreation(
      id: newAssetId(),
      productId: template.productId,
      variantId: variantId,
      title: template.name,
      document: const {},
      updatedAt: DateTime.now(),
    ),
    document: draft,
    zones: draft == null
        ? [for (final z in common) EditorZone(zone: z)]
        : [for (final z in draft.zones) EditorZone.forSnapshot(z, template.productId, common)],
  );
}

/// Copies allégées des images d'une création : téléphone, sinon serveur (puis gardées).
Future<List<LoadedAsset>> _loadAssets(Ref ref, engine.CreationDocument doc) async {
  final ids = {
    for (final z in doc.zones)
      for (final e in z.elements.whereType<engine.ImageElement>()) e.assetId,
  };
  if (ids.isEmpty) return const [];
  final store = ref.read(creationStoreProvider);
  final out = <LoadedAsset>[];
  final missing = <String>[];
  for (final id in ids) {
    final cached = await store.readPreview(id);
    if (cached == null) {
      missing.add(id);
      continue;
    }
    out.add((id: id, size: (widthPx: cached.widthPx, heightPx: cached.heightPx), preview: await _decode(cached.bytes)));
  }
  if (missing.isNotEmpty) {
    try {
      final repo = ref.read(creationsRepositoryProvider);
      for (final a in await repo.assets(missing)) {
        final bytes = await repo.previewBytes(a);
        await store.writePreview(a.id, bytes, widthPx: a.widthPx, heightPx: a.heightPx);
        out.add((id: a.id, size: (widthPx: a.widthPx, heightPx: a.heightPx), preview: await _decode(bytes)));
      }
    } catch (_) {
      // Hors connexion : emplacement neutre jusqu'au retour du réseau.
    }
  }
  return out;
}

Future<ui.Image?> _decode(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    return image;
  } catch (_) {
    return null;
  }
}

/// Atelier de création 2D (maquette planche 06 / 12 n° 9 « Mon design ») : barre du haut
/// (retour, état de l'enregistrement, annuler, rétablir, calques), canevas, outils Texte ·
/// Image · Éléments · Couleur · Calques, barre d'actions Enregistrer · Aperçu 3D.
///
/// Lot 4.5 : sauvegarde automatique sur le téléphone puis sur le serveur (reprise après
/// fermeture forcée), « Enregistrer » = version immuable numérotée. « Aperçu 3D » ouvre
/// l'aperçu 2D de repli (lot 4.7) tant que le moteur 3D n'est pas choisi (Lot 07 §6, J5).
class DesignEditorPage extends ConsumerStatefulWidget {
  const DesignEditorPage({
    super.key,
    required String this.productId,
    required String this.variantId,
    this.productName,
    this.templateId,
  }) : creationId = null,
       authorTemplateId = null;

  /// Reprise d'une création enregistrée (téléphone ou serveur).
  const DesignEditorPage.existing({super.key, required String this.creationId})
    : productId = null,
      variantId = null,
      productName = null,
      templateId = null,
      authorTemplateId = null;

  /// Conception d'un modèle par l'équipe (templates.manage).
  const DesignEditorPage.template({super.key, required String this.authorTemplateId})
    : productId = null,
      variantId = null,
      productName = null,
      templateId = null,
      creationId = null;

  static const route = '/creer/:productId';
  static const existingRoute = '/creations/:creationId';
  static String routeFor(String productId, String variantId, {String? productName, String? templateId}) => Uri(
    path: '/creer/$productId',
    queryParameters: {'variante': variantId, 'produit': ?productName, 'modele': ?templateId},
  ).toString();
  static String routeForCreation(String creationId) => '/creations/$creationId';
  static const templateRoute = '/admin/personnalisation/modeles/:templateId/atelier';
  static String routeForTemplate(String templateId) => '/admin/personnalisation/modeles/$templateId/atelier';

  final String? productId;
  final String? variantId;
  final String? productName;
  final String? creationId;
  final String? templateId;
  final String? authorTemplateId;

  EditorTarget get target => (
    creationId: creationId,
    productId: productId,
    variantId: variantId,
    productName: productName,
    templateId: templateId,
    authorTemplateId: authorTemplateId,
  );

  @override
  ConsumerState<DesignEditorPage> createState() => _DesignEditorPageState();
}

class _DesignEditorPageState extends ConsumerState<DesignEditorPage> {
  DesignEditorController? _controller;
  CreationSession? _session;
  TemplateDraftSession? _templateSession;
  late final AppLifecycleListener _lifecycle;
  late final ProviderContainer _container;
  bool _conflictShown = false;

  /// Modèle en cours de conception (mode équipe), sinon null.
  DesignTemplate? _authoring;

  /// Étape d'un import en cours (« Préparation… », « Envoi… »), affichée par-dessus l'atelier.
  String? _busy;

  @override
  void initState() {
    super.initState();
    // Arrière-plan ou fermeture : écriture immédiate sur le téléphone (fermeture forcée possible).
    void flush() {
      unawaited(_session?.flush());
      unawaited(_templateSession?.flush().catchError((_) {}));
    }

    _lifecycle = AppLifecycleListener(onInactive: flush, onHide: flush, onPause: flush);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    final session = _session;
    if (session != null) {
      final container = _container;
      unawaited(session.flush().whenComplete(() => container.invalidate(myCreationsProvider)));
      session.removeListener(_onSession);
      session.dispose();
    }
    final templateSession = _templateSession;
    if (templateSession != null) {
      templateSession.removeListener(_onSession);
      templateSession.dispose();
    }
    _controller?.dispose();
    super.dispose();
  }

  void _refused(String message) {
    if (mounted) MmToast.show(context, message, kind: MmBannerKind.warning);
  }

  void _guard(void Function() op) {
    try {
      op();
    } on engine.EditRefused catch (e) {
      _refused(e.message);
    }
  }

  void _start(EditorSetup setup) {
    final doc = setup.document;
    final controller = doc == null
        ? DesignEditorController(
            productId: setup.creation.productId,
            variantId: setup.creation.variantId,
            zones: setup.zones,
          )
        : DesignEditorController.fromDocument(doc, zones: setup.zones);
    for (final a in setup.assets) {
      controller.registerAsset(a.id, a.size, preview: a.preview);
    }
    _controller = controller;
    final authoring = setup.authoring;
    if (authoring != null) {
      _authoring = authoring;
      _templateSession = TemplateDraftSession(
        repository: ref.read(templatesRepositoryProvider),
        controller: controller,
        templateId: authoring.id,
      )..addListener(_onSession);
      return;
    }
    _session = CreationSession(sync: ref.read(creationSyncProvider), controller: controller, initial: setup.creation)
      ..addListener(_onSession);
    // Une création rouverte avec des modifications en attente est renvoyée tout de suite.
    if (setup.creation.state == SyncState.pending && doc != null) unawaited(_session!.flush());
    if (setup.creation.state == SyncState.conflict) WidgetsBinding.instance.addPostFrameCallback((_) => _onSession());
  }

  void _onSession() {
    if (!mounted) return;
    setState(() {});
    if (_session?.status == SessionStatus.conflict && !_conflictShown) {
      _conflictShown = true;
      unawaited(_resolveConflict());
    }
  }

  /// Création modifiée sur un autre appareil : les deux versions sont gardées et le client
  /// choisit (rapport de phase 1 §6.5).
  Future<void> _resolveConflict() async {
    final session = _session!;
    final choice = await showConflictDialog(context, session.creation);
    if (choice == null || !mounted) {
      _conflictShown = false;
      return;
    }
    await session.flush(push: false);
    final sync = ref.read(creationSyncProvider);
    final LocalCreation result;
    try {
      result = await sync.resolve(session.id, choice);
    } catch (_) {
      _conflictShown = false;
      return;
    }
    if (!mounted) return;
    ref.invalidate(myCreationsProvider);
    if (choice == ConflictChoice.keepMine) {
      _conflictShown = false;
      MmToast.show(context, 'Votre version a été gardée.', kind: MmBannerKind.success);
      return;
    }
    // Reprise sur le bon document : l'autre version, ou la copie de la vôtre.
    session.removeListener(_onSession);
    context.pushReplacement(DesignEditorPage.routeForCreation(result.id));
  }

  Future<void> _saveVersion() async {
    final session = _session;
    if (session == null) return;
    try {
      final n = await session.saveVersion();
      if (mounted) MmToast.show(context, 'Version $n enregistrée.', kind: MmBannerKind.success);
    } on CreationOffline {
      if (mounted) {
        MmToast.show(
          context,
          'Pas de connexion : votre création est gardée sur ce téléphone. '
          'Touchez « Enregistrer » une fois connecté pour créer la version.',
          kind: MmBannerKind.warning,
          duration: const Duration(seconds: 5),
        );
      }
    } on CreationRejected catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } on StateError {
      _conflictShown = false;
      _onSession();
    }
  }

  /// « Ajouter au panier » (aperçu, lot 6.3) : enregistre une version puis l'ajoute avec la
  /// variante de la création ; le serveur valide et chiffre la ligne.
  Future<void> _addToCart(int quantity) async {
    final session = _session;
    final controller = _controller;
    if (session == null || controller == null) return;
    final doc = controller.editor.document;
    try {
      await session.saveVersion();
      await ref
          .read(cartRepositoryProvider)
          .addCreation(
            productId: doc.productId,
            creationId: session.id,
            lines: [(variantId: doc.variantId, quantity: quantity)],
          );
      ref.invalidate(cartProvider);
      if (!mounted) return;
      MmToast.show(context, 'Ajouté au panier.', kind: MmBannerKind.success);
      unawaited(context.push(CartPage.route));
    } on CreationOffline {
      if (mounted) {
        MmToast.show(context, 'Pas de connexion : réessayez une fois connecté.', kind: MmBannerKind.warning);
      }
    } on CreationRejected catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } on StateError {
      _conflictShown = false;
      _onSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(editorSetupProvider(widget.target));
    if (_controller == null && setup.hasValue) _start(setup.requireValue);
    final controller = _controller;
    final EditorSession? session = _session ?? _templateSession;
    if (controller == null || session == null) {
      final error = setup.error;
      return Scaffold(
        appBar: AppBar(title: const Text('Mon design')),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: setup.isLoading
              ? const Center(child: CircularProgressIndicator(color: MmColors.primary))
              : MmBanner(
                  kind: error is EditorUnavailable && error.info ? MmBannerKind.info : MmBannerKind.error,
                  message: switch (error) {
                    EditorUnavailable(:final message) => message,
                    CatalogFailure(:final message) => message,
                    _ => 'Impossible d\'ouvrir l\'atelier. Vérifiez votre connexion.',
                  },
                ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Scaffold(
        backgroundColor: MmColors.background,
        appBar: AppBar(
          title: Text(_authoring == null ? 'Mon design' : 'Modèle : ${_authoring!.name}'),
          actions: [
            _SyncIndicator(status: session.status, onConflict: _resolveConflict, authoring: _authoring != null),
            IconButton(
              tooltip: 'Annuler',
              icon: const Icon(Icons.undo),
              onPressed: controller.editor.canUndo ? controller.undo : null,
            ),
            IconButton(
              tooltip: 'Rétablir',
              icon: const Icon(Icons.redo),
              onPressed: controller.editor.canRedo ? controller.redo : null,
            ),
            IconButton(
              tooltip: 'Calques',
              icon: const Icon(Icons.layers_outlined),
              onPressed: () => showLayersSheet(context, controller, onRefused: _refused),
            ),
            const SizedBox(width: MmSpace.s1),
          ],
        ),
        body: Stack(
          children: [
            Positioned.fill(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (controller.zones.length > 1) _ZoneChips(controller: controller),
                  Expanded(
                    child: DesignCanvas(controller: controller, onRefused: _refused),
                  ),
                  _StatusLine(controller: controller),
                  if (controller.selected != null)
                    _SelectionBar(
                      controller: controller,
                      onEdit: _editSelected,
                      guard: _guard,
                      authoring: _authoring != null,
                    ),
                  _ToolBar(
                    controller: controller,
                    onText: _addText,
                    onImage: _importImage,
                    onShape: _addShape,
                    onColor: _color,
                    onLayers: () => showLayersSheet(context, controller, onRefused: _refused),
                  ),
                ],
              ),
            ),
            if (_busy != null) ...[
              const ModalBarrier(dismissible: false, color: Color(0x66111827)),
              Center(
                child: Container(
                  margin: const EdgeInsets.all(MmSpace.s8),
                  padding: const EdgeInsets.all(MmSpace.s6),
                  decoration: BoxDecoration(
                    color: MmColors.tile,
                    borderRadius: BorderRadius.circular(MmRadius.tile),
                    boxShadow: MmShadows.medium,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: MmColors.primary),
                      const SizedBox(height: MmSpace.s4),
                      Text(_busy!, key: const Key('import-busy'), textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        bottomNavigationBar: MmActionBar(
          children: [
            if (_authoring != null)
              _AuthoringActions(onSave: _saveTemplateDraft, onPublish: _publishTemplate, busy: _savingVersion)
            else
              Row(
                children: [
                  Expanded(
                    child: MmButton(
                      label: 'Enregistrer',
                      variant: MmButtonVariant.secondary,
                      onPressed: _savingVersion
                          ? null
                          : () async {
                              setState(() => _savingVersion = true);
                              await _saveVersion();
                              if (mounted) setState(() => _savingVersion = false);
                            },
                    ),
                  ),
                  const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: MmButton(label: 'Aperçu 3D', onPressed: () => _openPreview(controller)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  bool _savingVersion = false;

  /// Aperçu 2D de repli (le moteur 3D est choisi au jalon 5), sur la couleur de la variante.
  void _openPreview(DesignEditorController controller) {
    final doc = controller.editor.document;
    final variant = ref
        .read(shopCatalogProvider)
        .value
        ?.productById(doc.productId)
        ?.variants
        .where((v) => v.id == doc.variantId)
        .firstOrNull;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PreviewPage(
          controller: controller,
          supportHex: variant?.colorHex,
          supportName: variant?.colorName,
          creationId: _session?.id,
          beforeQuote: _session?.flush,
          onAddToCart: _session == null ? null : _addToCart,
        ),
      ),
    );
  }

  Future<void> _saveTemplateDraft() async {
    setState(() => _savingVersion = true);
    try {
      await _templateSession!.flush(force: true);
      if (mounted) MmToast.show(context, 'Brouillon du modèle enregistré.', kind: MmBannerKind.success);
    } on TemplateFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _savingVersion = false);
    }
  }

  Future<void> _publishTemplate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Publier le modèle ?'),
        content: const Text(
          'Une nouvelle version sera visible des clients. Les créations déjà faites gardent leur version.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Publier')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _savingVersion = true);
    try {
      final n = await _templateSession!.publish();
      ref.invalidate(templateCatalogProvider);
      ref.invalidate(adminTemplatesProvider);
      if (mounted) MmToast.show(context, 'Version $n du modèle publiée.', kind: MmBannerKind.success);
    } on TemplateFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error, duration: const Duration(seconds: 5));
    } finally {
      if (mounted) setState(() => _savingVersion = false);
    }
  }

  double get _maxFontMm {
    // Une ligne de texte au plus aussi haute que le petit côté de la zone sûre.
    final safe = _controller!.frame.safeAreaMm;
    return (safe.width < safe.height ? safe.width : safe.height).clamp(20, 300).toDouble();
  }

  Future<void> _addText() async {
    final c = _controller!;
    if (!c.currentZone.allows(engine.ElementType.text)) {
      _refused('Cette zone n\'accepte pas de texte.');
      return;
    }
    final result = await showTextSheet(
      context,
      isNew: true,
      maxSizeMm: _maxFontMm,
      initial: engine.TextElement(
        id: '',
        box: const engine.Box(x: 0.5, y: 0.5, w: 0.1, h: 0.1),
        text: '',
        fontFamily: editorFonts.first.family,
        fontWeight: 700,
        fontSizeMm: c.defaultFontSizeMm.roundToDouble(),
      ),
    );
    if (result != null) _guard(() => c.addText(result));
  }

  /// Import d'une image (M14) : règles et case des droits, choix, préparation sur le
  /// téléphone (HEIC → JPEG, réduction au-delà de 8 000 px, copie allégée), envoi, ajout.
  Future<void> _importImage() async {
    final c = _controller!;
    if (_authoring != null) {
      _refused('Les images dans les modèles arrivent au prochain lot.');
      return;
    }
    try {
      c.checkCanAddImage();
    } on engine.EditRefused catch (e) {
      _refused(e.message);
      return;
    }
    final source = await showImportSheet(context, remaining: ImportRules.maxImagesPerCreation - c.imageCount);
    if (source == null || !mounted) return;
    final importer = ref.read(imageImporterProvider);
    final Uint8List? bytes;
    try {
      bytes = await importer.pick(source);
    } catch (_) {
      if (mounted) {
        MmToast.show(context, 'Impossible d\'ouvrir la galerie ou l\'appareil photo.', kind: MmBannerKind.error);
      }
      return;
    }
    if (bytes == null || !mounted) return;
    setState(() => _busy = 'Préparation de l\'image…');
    try {
      final prepared = await importer.prepare(bytes);
      if (!mounted) return;
      setState(() => _busy = 'Envoi de l\'image…');
      final ImportedAsset asset;
      try {
        asset = await importer.upload(prepared, rightsConfirmed: true);
      } catch (_) {
        prepared.preview.dispose();
        rethrow;
      }
      // Copie allégée gardée sur le téléphone : la création s'ouvrira aussi hors ligne.
      try {
        await ref
            .read(creationStoreProvider)
            .writePreview(asset.id, prepared.previewBytes, widthPx: asset.widthPx, heightPx: asset.heightPx);
      } catch (_) {}
      if (!mounted) return;
      c.addImage(assetId: asset.id, widthPx: asset.widthPx, heightPx: asset.heightPx, preview: prepared.preview);
      final notes = [
        if (prepared.converted) 'photo HEIC convertie en JPEG',
        if (prepared.reduced) 'image réduite à 8 000 pixels',
      ];
      MmToast.show(
        context,
        notes.isEmpty ? 'Image importée.' : 'Image importée (${notes.join(', ')}).',
        kind: MmBannerKind.success,
      );
    } on ImportFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error, duration: const Duration(seconds: 5));
    } on ImportFailureServer catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error, duration: const Duration(seconds: 5));
    } on engine.EditRefused catch (e) {
      _refused(e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _addShape() async {
    final c = _controller!;
    if (!c.currentZone.allows(engine.ElementType.shape)) {
      _refused('Cette zone n\'accepte pas de forme.');
      return;
    }
    final kind = await showShapePicker(context);
    if (kind != null) _guard(() => c.addShape(kind));
  }

  Future<void> _editSelected() async {
    final c = _controller!;
    final e = c.selected;
    if (e == null) return;
    if (!e.canEdit) {
      _refused(e.editable ? 'Cet élément est verrouillé.' : 'Cet élément fait partie du modèle.');
      return;
    }
    switch (e) {
      case engine.TextElement():
        final result = await showTextSheet(context, initial: e, maxSizeMm: _maxFontMm, isNew: false);
        if (result != null) _guard(() => c.updateText((_) => result));
      case engine.ShapeElement():
        final result = await showShapeSheet(context, e);
        if (result != null) _guard(() => c.updateShape((_) => result));
      case engine.ImageElement():
        final image = c.imageOf(e.assetId);
        final original = c.assetSize(e.assetId);
        if (image == null || original == null) {
          _refused('Image pas encore chargée.');
          return;
        }
        final crop = await showCropSheet(context, image, e.crop, original: original);
        if (crop != null) _guard(() => c.setCrop(crop));
    }
  }

  Future<void> _color() async {
    final c = _controller!;
    final e = c.selected;
    final (title, current) = switch (e) {
      engine.TextElement(:final color) => ('Couleur du texte', color),
      engine.ShapeElement(:final fill) => ('Couleur de la forme', fill),
      _ => ('', null),
    };
    if (e == null) {
      _refused('Sélectionnez un texte ou une forme pour changer sa couleur.');
      return;
    }
    if (e is engine.ImageElement) {
      _refused('La couleur d\'une image ne se modifie pas.');
      return;
    }
    if (!e.canEdit) {
      _refused(e.editable ? 'Cet élément est verrouillé.' : 'Cet élément fait partie du modèle.');
      return;
    }
    final hex = await showColorSheet(context, title: title, current: current);
    if (hex != null) _guard(() => c.setColor(hex));
  }
}

class _ZoneChips extends StatelessWidget {
  const _ZoneChips({required this.controller});
  final DesignEditorController controller;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter, vertical: MmSpace.s2),
        children: [
          for (final z in controller.zones)
            Padding(
              padding: const EdgeInsets.only(right: MmSpace.s2),
              child: ChoiceChip(
                label: Text(z.label),
                selected: z.id == controller.zoneId,
                showCheckmark: false,
                selectedColor: MmColors.primary,
                labelStyle: TextStyle(
                  color: MmColors.ink,
                  fontWeight: z.id == controller.zoneId ? FontWeight.w600 : FontWeight.w400,
                ),
                onSelected: (_) => controller.selectZone(z.id),
              ),
            ),
        ],
      ),
    );
  }
}

/// Ligne d'état sous le canevas : avertissement de l'élément sélectionné, sinon résumé des
/// éléments à vérifier, sinon dimensions de la zone imprimable.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.controller});
  final DesignEditorController controller;

  @override
  Widget build(BuildContext context) {
    final issues = controller.issues;
    final selected = controller.selected;
    final own = selected == null ? null : controller.issueOf(selected.id);
    final z = controller.zone;
    final (IconData icon, Color color, String message) = own != null
        ? (
            own.severity == engine.IssueSeverity.error ? Icons.error_outline : Icons.warning_amber_rounded,
            own.severity == engine.IssueSeverity.error ? MmColors.error : MmColors.warning,
            own.message,
          )
        : issues.isNotEmpty
        ? (
            Icons.warning_amber_rounded,
            MmColors.warning,
            '${issues.map((i) => i.elementId).toSet().length} élément(s) à vérifier : touchez un contour coloré.',
          )
        : (Icons.straighten, MmColors.inkMuted, 'Zone imprimable : ${cm(z.widthMm)} × ${cm(z.heightMm)}');
    return Semantics(
      liveRegion: own != null,
      child: Container(
        color: MmColors.tile,
        padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter, vertical: MmSpace.s2),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: MmSpace.s2),
            Expanded(
              child: Text(
                message,
                key: const Key('editor-status'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: own == null ? MmColors.inkMuted : MmColors.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Actions sur l'élément sélectionné.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.controller, required this.onEdit, required this.guard, this.authoring = false});
  final DesignEditorController controller;

  /// Conception d'un modèle : action « Figer » / « Libérer » en premier.
  final bool authoring;
  final VoidCallback onEdit;
  final void Function(void Function()) guard;

  @override
  Widget build(BuildContext context) {
    final e = controller.selected!;
    final actions = <(IconData, String, VoidCallback)>[
      if (e is engine.ImageElement) (Icons.crop, 'Recadrer', onEdit) else (Icons.edit_outlined, 'Modifier', onEdit),
      (Icons.copy_outlined, 'Dupliquer', () => guard(controller.duplicate)),
      (Icons.center_focus_strong_outlined, 'Centrer', () => guard(controller.center)),
      (Icons.flip_to_front, 'Devant', () => guard(controller.bringForward)),
      (Icons.flip_to_back, 'Derrière', () => guard(controller.sendBackward)),
      (
        e.locked ? Icons.lock_outline : Icons.lock_open_outlined,
        e.locked ? 'Déverrouiller' : 'Verrouiller',
        () => guard(controller.toggleLock),
      ),
      (Icons.delete_outline, 'Supprimer', () => guard(controller.delete)),
    ];
    if (authoring) {
      actions.insert(
        0,
        e.editable
            ? (Icons.push_pin_outlined, 'Figer pour le client', () => guard(() => controller.setEditable(false)))
            : (Icons.push_pin, 'Rendre modifiable', () => guard(() => controller.setEditable(true))),
      );
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: MmColors.tile,
        border: Border(top: BorderSide(color: MmColors.border)),
      ),
      child: SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2),
          children: [
            for (final (icon, label, onTap) in actions)
              IconButton(
                tooltip: label,
                icon: Icon(icon, color: label == 'Supprimer' ? MmColors.error : MmColors.ink),
                onPressed: onTap,
              ),
          ],
        ),
      ),
    );
  }
}

/// Outils de la maquette : Texte · Image · Éléments · Couleur · Calques.
class _ToolBar extends StatelessWidget {
  const _ToolBar({
    required this.controller,
    required this.onText,
    required this.onImage,
    required this.onShape,
    required this.onColor,
    required this.onLayers,
  });

  final DesignEditorController controller;
  final VoidCallback onText;
  final VoidCallback onImage;
  final VoidCallback onShape;
  final VoidCallback onColor;
  final VoidCallback onLayers;

  @override
  Widget build(BuildContext context) {
    final zone = controller.currentZone;
    Widget tool(IconData icon, String label, VoidCallback onTap, {bool enabled = true}) => Expanded(
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(MmRadius.lg),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: enabled ? MmColors.iconTint : MmColors.background,
                    borderRadius: BorderRadius.circular(MmRadius.lg),
                  ),
                  child: Icon(icon, size: 22, color: enabled ? MmColors.ink : MmColors.disabled),
                ),
                const SizedBox(height: MmSpace.s1),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: enabled ? MmColors.ink : MmColors.disabled),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: MmColors.tile,
        border: Border(top: BorderSide(color: MmColors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2),
        child: Row(
          children: [
            tool(Icons.title, 'Texte', onText, enabled: zone.allows(engine.ElementType.text)),
            tool(Icons.image_outlined, 'Image', onImage, enabled: zone.allows(engine.ElementType.image)),
            tool(Icons.category_outlined, 'Éléments', onShape, enabled: zone.allows(engine.ElementType.shape)),
            tool(Icons.water_drop_outlined, 'Couleur', onColor),
            tool(Icons.layers_outlined, 'Calques', onLayers),
          ],
        ),
      ),
    );
  }
}

/// État de l'enregistrement, dans la barre du haut.
class _SyncIndicator extends StatelessWidget {
  const _SyncIndicator({required this.status, required this.onConflict, this.authoring = false});
  final SessionStatus status;
  final VoidCallback onConflict;
  final bool authoring;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String label) = switch (status) {
      SessionStatus.idle => (Icons.cloud_outlined, MmColors.disabled, 'Pas encore de modification'),
      SessionStatus.saving => (Icons.cloud_upload_outlined, MmColors.inkMuted, 'Enregistrement…'),
      SessionStatus.local => (
        Icons.cloud_off_outlined,
        MmColors.warning,
        'Gardé sur ce téléphone : envoi au retour du réseau',
      ),
      SessionStatus.synced => (
        Icons.cloud_done_outlined,
        MmColors.success,
        authoring ? 'Brouillon enregistré (non publié)' : 'Enregistré',
      ),
      SessionStatus.conflict => (Icons.sync_problem, MmColors.error, 'Modifiée sur un autre appareil'),
      SessionStatus.failed => (Icons.cloud_off_outlined, MmColors.error, 'Non enregistré : vérifiez le réseau'),
    };
    return IconButton(
      key: const Key('sync-status'),
      tooltip: label,
      icon: Icon(icon, color: color),
      onPressed: status == SessionStatus.conflict ? onConflict : () => MmToast.show(context, label),
    );
  }
}

/// Choix en cas de conflit (rapport de phase 1 §6.5 : les deux versions sont gardées,
/// le client choisit).
Future<ConflictChoice?> showConflictDialog(BuildContext context, LocalCreation c) {
  final server = c.serverCopy;
  String when(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} à ${two(l.hour)}:${two(l.minute)}';
  }

  return showDialog<ConflictChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Modifiée sur un autre appareil'),
      content: Text(
        '« ${c.title} » a été modifiée ailleurs'
        '${server == null ? '' : ' le ${when(server.updatedAt)}'}. Quelle version garder ?',
      ),
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowButtonSpacing: MmSpace.s1,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ConflictChoice.keepBoth),
          child: const Text('Garder les deux'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, ConflictChoice.keepTheirs),
          child: const Text('L\'autre version'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, ConflictChoice.keepMine),
          child: const Text('Celle de ce téléphone'),
        ),
      ],
    ),
  );
}

/// Barre d'actions en conception de modèle : enregistrer le brouillon, publier une version
/// (permission « Publier une version de modèle »).
class _AuthoringActions extends ConsumerWidget {
  const _AuthoringActions({required this.onSave, required this.onPublish, required this.busy});
  final VoidCallback onSave;
  final VoidCallback onPublish;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canPublish = (ref.watch(myPermissionsProvider).value ?? const <String>{}).contains('templates.publish');
    return Row(
      children: [
        Expanded(
          child: MmButton(
            label: 'Enregistrer',
            variant: canPublish ? MmButtonVariant.secondary : MmButtonVariant.primary,
            onPressed: busy ? null : onSave,
          ),
        ),
        if (canPublish) ...[
          const SizedBox(width: MmSpace.s3),
          Expanded(
            child: MmButton(label: 'Publier', onPressed: busy ? null : onPublish),
          ),
        ],
      ],
    );
  }
}
